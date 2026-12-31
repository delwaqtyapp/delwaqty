import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_ar.dart';
import 'app_localizations_de.dart';
import 'app_localizations_en.dart';
import 'app_localizations_it.dart';
import 'app_localizations_pl.dart';
import 'app_localizations_ru.dart';
import 'app_localizations_uk.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('ar'),
    Locale('de'),
    Locale('en'),
    Locale('it'),
    Locale('pl'),
    Locale('ru'),
    Locale('uk'),
  ];

  /// No description provided for @noSavedAddressesMessage.
  ///
  /// In en, this message translates to:
  /// **'Save your home, work or any place to order faster next time.'**
  String get noSavedAddressesMessage;

  /// No description provided for @accuracyApproximate.
  ///
  /// In en, this message translates to:
  /// **'Your location is approximate. Adjust the pin on the map if needed.'**
  String get accuracyApproximate;

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'Delwaqty'**
  String get appTitle;

  /// No description provided for @home.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get home;

  /// No description provided for @hello.
  ///
  /// In en, this message translates to:
  /// **'Hello'**
  String get hello;

  /// No description provided for @helloName.
  ///
  /// In en, this message translates to:
  /// **'Hello, {name} 👋'**
  String helloName(String name);

  /// No description provided for @goodEvening.
  ///
  /// In en, this message translates to:
  /// **'Good evening'**
  String get goodEvening;

  /// No description provided for @fastestWayToOrder.
  ///
  /// In en, this message translates to:
  /// **'Fastest way to order'**
  String get fastestWayToOrder;

  /// No description provided for @places.
  ///
  /// In en, this message translates to:
  /// **'places'**
  String get places;

  /// No description provided for @freeDeliveryPromoSub.
  ///
  /// In en, this message translates to:
  /// **'On orders over 200 EGP'**
  String get freeDeliveryPromoSub;

  /// No description provided for @offersPromoSub.
  ///
  /// In en, this message translates to:
  /// **'Exclusive deals on selected stores'**
  String get offersPromoSub;

  /// No description provided for @welcome.
  ///
  /// In en, this message translates to:
  /// **'Welcome'**
  String get welcome;

  /// No description provided for @login.
  ///
  /// In en, this message translates to:
  /// **'Login'**
  String get login;

  /// No description provided for @signIn.
  ///
  /// In en, this message translates to:
  /// **'Sign In'**
  String get signIn;

  /// No description provided for @emailOrPhone.
  ///
  /// In en, this message translates to:
  /// **'Email or Phone'**
  String get emailOrPhone;

  /// No description provided for @emailOrUsername.
  ///
  /// In en, this message translates to:
  /// **'Email or username'**
  String get emailOrUsername;

  /// No description provided for @rememberMe.
  ///
  /// In en, this message translates to:
  /// **'Remember Me'**
  String get rememberMe;

  /// No description provided for @or.
  ///
  /// In en, this message translates to:
  /// **'or'**
  String get or;

  /// No description provided for @logout.
  ///
  /// In en, this message translates to:
  /// **'Logout'**
  String get logout;

  /// No description provided for @confirmLogout.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to log out?'**
  String get confirmLogout;

  /// No description provided for @register.
  ///
  /// In en, this message translates to:
  /// **'Register'**
  String get register;

  /// No description provided for @createAccount.
  ///
  /// In en, this message translates to:
  /// **'Create Account'**
  String get createAccount;

  /// No description provided for @fillDetailsToStart.
  ///
  /// In en, this message translates to:
  /// **'Fill in your details to get started'**
  String get fillDetailsToStart;

  /// No description provided for @preferencesTitle.
  ///
  /// In en, this message translates to:
  /// **'Preferences'**
  String get preferencesTitle;

  /// No description provided for @customizeExperience.
  ///
  /// In en, this message translates to:
  /// **'Customize your experience'**
  String get customizeExperience;

  /// No description provided for @receiveUpdatesOffers.
  ///
  /// In en, this message translates to:
  /// **'Receive updates and offers'**
  String get receiveUpdatesOffers;

  /// No description provided for @findNearbyServices.
  ///
  /// In en, this message translates to:
  /// **'Find nearby services'**
  String get findNearbyServices;

  /// No description provided for @reviewAndConfirm.
  ///
  /// In en, this message translates to:
  /// **'Review & Confirm'**
  String get reviewAndConfirm;

  /// No description provided for @reviewSummaryHint.
  ///
  /// In en, this message translates to:
  /// **'Make sure everything is correct before creating your account'**
  String get reviewSummaryHint;

  /// No description provided for @accountTypeLabel.
  ///
  /// In en, this message translates to:
  /// **'Account type'**
  String get accountTypeLabel;

  /// No description provided for @documentsAttached.
  ///
  /// In en, this message translates to:
  /// **'Documents attached'**
  String get documentsAttached;

  /// No description provided for @noDocumentsRequired.
  ///
  /// In en, this message translates to:
  /// **'No documents required'**
  String get noDocumentsRequired;

  /// No description provided for @email.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get email;

  /// No description provided for @location.
  ///
  /// In en, this message translates to:
  /// **'Location'**
  String get location;

  /// No description provided for @password.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get password;

  /// No description provided for @forgotPassword.
  ///
  /// In en, this message translates to:
  /// **'Forgot Password?'**
  String get forgotPassword;

  /// No description provided for @resetPassword.
  ///
  /// In en, this message translates to:
  /// **'Reset Password'**
  String get resetPassword;

  /// No description provided for @settings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settings;

  /// No description provided for @openSettings.
  ///
  /// In en, this message translates to:
  /// **'Open Settings'**
  String get openSettings;

  /// No description provided for @profile.
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get profile;

  /// No description provided for @language.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get language;

  /// No description provided for @theme.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get theme;

  /// No description provided for @darkMode.
  ///
  /// In en, this message translates to:
  /// **'Dark Mode'**
  String get darkMode;

  /// No description provided for @lightMode.
  ///
  /// In en, this message translates to:
  /// **'Light Mode'**
  String get lightMode;

  /// No description provided for @systemMode.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get systemMode;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @merchantDeliveryPolicyTitle.
  ///
  /// In en, this message translates to:
  /// **'Delivery terms'**
  String get merchantDeliveryPolicyTitle;

  /// No description provided for @merchantDeliveryPolicySaved.
  ///
  /// In en, this message translates to:
  /// **'Delivery terms updated'**
  String get merchantDeliveryPolicySaved;

  /// No description provided for @merchantDeliveryPolicyFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not update delivery terms'**
  String get merchantDeliveryPolicyFailed;

  /// Reason and next step when one open checkout group blocks a fulfillment change.
  ///
  /// In en, this message translates to:
  /// **'This store is in an open checkout group. Other stores in it: {otherStoreCount}. Wait for the group to finish before changing this store\'s fulfillment type, or contact support if it stays open.'**
  String merchantDeliveryPolicyOpenGroup(int otherStoreCount);

  /// States that other stores are involved in at least one open group; group count is not an other-store total.
  ///
  /// In en, this message translates to:
  /// **'This store is in {groupCount} open checkout groups, and other stores are involved. Wait for them to finish before changing this store\'s fulfillment type, or contact support if they remain open.'**
  String merchantDeliveryPolicyOpenGroupsWithOthers(int groupCount);

  /// Used when all blocked groups contain only this store.
  ///
  /// In en, this message translates to:
  /// **'This store is in {groupCount} open checkout groups, all containing only this store. Wait for them to finish before changing this store\'s fulfillment type, or contact support if they remain open.'**
  String merchantDeliveryPolicyOpenGroupsOwnStore(int groupCount);

  /// No description provided for @merchantDeliveryPolicyRange.
  ///
  /// In en, this message translates to:
  /// **'Enter {min} to {max}'**
  String merchantDeliveryPolicyRange(String min, String max);

  /// No description provided for @merchantDeliveryPolicyMinutes.
  ///
  /// In en, this message translates to:
  /// **'min'**
  String get merchantDeliveryPolicyMinutes;

  /// No description provided for @merchantDeliveryPolicyReasonOptional.
  ///
  /// In en, this message translates to:
  /// **'Optional'**
  String get merchantDeliveryPolicyReasonOptional;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @delete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// No description provided for @edit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get edit;

  /// No description provided for @submit.
  ///
  /// In en, this message translates to:
  /// **'Submit'**
  String get submit;

  /// No description provided for @loading.
  ///
  /// In en, this message translates to:
  /// **'Loading...'**
  String get loading;

  /// No description provided for @error.
  ///
  /// In en, this message translates to:
  /// **'Error'**
  String get error;

  /// No description provided for @success.
  ///
  /// In en, this message translates to:
  /// **'Success'**
  String get success;

  /// No description provided for @noData.
  ///
  /// In en, this message translates to:
  /// **'No data available'**
  String get noData;

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retry;

  /// No description provided for @confirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get confirm;

  /// No description provided for @yes.
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get yes;

  /// No description provided for @no.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get no;

  /// No description provided for @ok.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get ok;

  /// No description provided for @appName.
  ///
  /// In en, this message translates to:
  /// **'Delwaqty'**
  String get appName;

  /// No description provided for @share.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get share;

  /// No description provided for @appNameAr.
  ///
  /// In en, this message translates to:
  /// **'دلوقتي'**
  String get appNameAr;

  /// No description provided for @splashTagline.
  ///
  /// In en, this message translates to:
  /// **'Every need. One app.'**
  String get splashTagline;

  /// No description provided for @splashTaglineAlt.
  ///
  /// In en, this message translates to:
  /// **'كل احتياجاتك... في تطبيق واحد'**
  String get splashTaglineAlt;

  /// No description provided for @egyptStatementLead.
  ///
  /// In en, this message translates to:
  /// **'Egypt.'**
  String get egyptStatementLead;

  /// No description provided for @egyptStatementBody.
  ///
  /// In en, this message translates to:
  /// **'Always moving the world forward.'**
  String get egyptStatementBody;

  /// No description provided for @egyptStatementLeadAlt.
  ///
  /// In en, this message translates to:
  /// **'مصر'**
  String get egyptStatementLeadAlt;

  /// No description provided for @egyptStatementBodyAlt.
  ///
  /// In en, this message translates to:
  /// **'دايمًا بتقدم للعالم'**
  String get egyptStatementBodyAlt;

  /// No description provided for @madeInEgypt.
  ///
  /// In en, this message translates to:
  /// **'Made in Egypt'**
  String get madeInEgypt;

  /// No description provided for @madeInEgyptAlt.
  ///
  /// In en, this message translates to:
  /// **'صنع في مصر 🇪🇬'**
  String get madeInEgyptAlt;

  /// No description provided for @splashLoading.
  ///
  /// In en, this message translates to:
  /// **'Preparing your experience...'**
  String get splashLoading;

  /// No description provided for @onboardingNext.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get onboardingNext;

  /// No description provided for @onboardingSkip.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get onboardingSkip;

  /// No description provided for @onboardingDone.
  ///
  /// In en, this message translates to:
  /// **'Get Started'**
  String get onboardingDone;

  /// No description provided for @onboardingTitle1.
  ///
  /// In en, this message translates to:
  /// **'All your needs... in one app'**
  String get onboardingTitle1;

  /// No description provided for @onboardingDesc1.
  ///
  /// In en, this message translates to:
  /// **'Order food, book services and shop online from stores near you. Everything you need, right at your fingertips.'**
  String get onboardingDesc1;

  /// No description provided for @onboardingTitle2.
  ///
  /// In en, this message translates to:
  /// **'Order Food'**
  String get onboardingTitle2;

  /// No description provided for @onboardingDesc2.
  ///
  /// In en, this message translates to:
  /// **'Browse restaurants, explore menus, customize your meal, and get it delivered fast to your door.'**
  String get onboardingDesc2;

  /// No description provided for @onboardingTitle3.
  ///
  /// In en, this message translates to:
  /// **'Book Services'**
  String get onboardingTitle3;

  /// No description provided for @onboardingDesc3.
  ///
  /// In en, this message translates to:
  /// **'Cleaning, electrician, plumber, AC repair — book trusted professionals in seconds.'**
  String get onboardingDesc3;

  /// No description provided for @onboardingTitle4.
  ///
  /// In en, this message translates to:
  /// **'Track Your Order'**
  String get onboardingTitle4;

  /// No description provided for @onboardingDesc4.
  ///
  /// In en, this message translates to:
  /// **'Real-time tracking, live map, driver ETA, and instant notifications for every order.'**
  String get onboardingDesc4;

  /// No description provided for @onboardingTitle5.
  ///
  /// In en, this message translates to:
  /// **'Start Now'**
  String get onboardingTitle5;

  /// No description provided for @onboardingDesc5.
  ///
  /// In en, this message translates to:
  /// **'Everything revolves around Delwaqty. Your super app for everyday life.'**
  String get onboardingDesc5;

  /// No description provided for @welcomeTitle.
  ///
  /// In en, this message translates to:
  /// **'Welcome to Delwaqty'**
  String get welcomeTitle;

  /// No description provided for @welcomeSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Order. Shop. All in Delwaqty.'**
  String get welcomeSubtitle;

  /// No description provided for @welcomeLoginButton.
  ///
  /// In en, this message translates to:
  /// **'I already have an account'**
  String get welcomeLoginButton;

  /// No description provided for @welcomeRegisterButton.
  ///
  /// In en, this message translates to:
  /// **'Create a new account'**
  String get welcomeRegisterButton;

  /// No description provided for @welcomeGuestButton.
  ///
  /// In en, this message translates to:
  /// **'Continue as guest'**
  String get welcomeGuestButton;

  /// No description provided for @fullName.
  ///
  /// In en, this message translates to:
  /// **'Full Name'**
  String get fullName;

  /// No description provided for @confirmPassword.
  ///
  /// In en, this message translates to:
  /// **'Confirm Password'**
  String get confirmPassword;

  /// No description provided for @alreadyHaveAccount.
  ///
  /// In en, this message translates to:
  /// **'Already have an account?'**
  String get alreadyHaveAccount;

  /// No description provided for @dontHaveAccount.
  ///
  /// In en, this message translates to:
  /// **'Don\'t have an account?'**
  String get dontHaveAccount;

  /// No description provided for @resetEmailSent.
  ///
  /// In en, this message translates to:
  /// **'Your password has been changed. You can sign in now.'**
  String get resetEmailSent;

  /// No description provided for @resetEmailHint.
  ///
  /// In en, this message translates to:
  /// **'Enter your phone number and verify it through WhatsApp, then choose a new password.'**
  String get resetEmailHint;

  /// No description provided for @backToLogin.
  ///
  /// In en, this message translates to:
  /// **'Back to Login'**
  String get backToLogin;

  /// No description provided for @noConnection.
  ///
  /// In en, this message translates to:
  /// **'No internet connection'**
  String get noConnection;

  /// No description provided for @connectionRestored.
  ///
  /// In en, this message translates to:
  /// **'Internet connection restored'**
  String get connectionRestored;

  /// No description provided for @continueAsGuest.
  ///
  /// In en, this message translates to:
  /// **'Continue as guest'**
  String get continueAsGuest;

  /// No description provided for @getStarted.
  ///
  /// In en, this message translates to:
  /// **'Get Started'**
  String get getStarted;

  /// No description provided for @appearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get appearance;

  /// No description provided for @notifications.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get notifications;

  /// No description provided for @rewards.
  ///
  /// In en, this message translates to:
  /// **'Rewards'**
  String get rewards;

  /// No description provided for @rewardsHint.
  ///
  /// In en, this message translates to:
  /// **'Birthday and anniversary rewards'**
  String get rewardsHint;

  /// No description provided for @noRewards.
  ///
  /// In en, this message translates to:
  /// **'No rewards yet'**
  String get noRewards;

  /// No description provided for @noRewardsMessage.
  ///
  /// In en, this message translates to:
  /// **'Rewards are granted on your birthday and on your account anniversary.'**
  String get noRewardsMessage;

  /// No description provided for @rewardBirthday.
  ///
  /// In en, this message translates to:
  /// **'Birthday reward'**
  String get rewardBirthday;

  /// No description provided for @rewardAnniversary.
  ///
  /// In en, this message translates to:
  /// **'Anniversary reward'**
  String get rewardAnniversary;

  /// No description provided for @rewardPeriodBirthday.
  ///
  /// In en, this message translates to:
  /// **'Birthday gift for {year}'**
  String rewardPeriodBirthday(int year);

  /// No description provided for @rewardPeriodAnniversary.
  ///
  /// In en, this message translates to:
  /// **'With us for {years} years'**
  String rewardPeriodAnniversary(int years);

  /// No description provided for @rewardStatusGranted.
  ///
  /// In en, this message translates to:
  /// **'Granted'**
  String get rewardStatusGranted;

  /// No description provided for @rewardStatusClaimed.
  ///
  /// In en, this message translates to:
  /// **'Claimed'**
  String get rewardStatusClaimed;

  /// No description provided for @rewardStatusExpired.
  ///
  /// In en, this message translates to:
  /// **'Expired'**
  String get rewardStatusExpired;

  /// No description provided for @benefitNone.
  ///
  /// In en, this message translates to:
  /// **'Thank you gift'**
  String get benefitNone;

  /// No description provided for @benefitCoupon.
  ///
  /// In en, this message translates to:
  /// **'Coupon'**
  String get benefitCoupon;

  /// No description provided for @benefitPromoCode.
  ///
  /// In en, this message translates to:
  /// **'Promo code'**
  String get benefitPromoCode;

  /// No description provided for @benefitOffer.
  ///
  /// In en, this message translates to:
  /// **'Offer'**
  String get benefitOffer;

  /// No description provided for @benefitCodeCopy.
  ///
  /// In en, this message translates to:
  /// **'Promo code'**
  String get benefitCodeCopy;

  /// No description provided for @benefitFreeDelivery.
  ///
  /// In en, this message translates to:
  /// **'Free delivery'**
  String get benefitFreeDelivery;

  /// No description provided for @back.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get back;

  /// No description provided for @requiredField.
  ///
  /// In en, this message translates to:
  /// **'Required'**
  String get requiredField;

  /// No description provided for @search.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get search;

  /// No description provided for @searchHint.
  ///
  /// In en, this message translates to:
  /// **'Search...'**
  String get searchHint;

  /// No description provided for @searchNoResults.
  ///
  /// In en, this message translates to:
  /// **'No results found'**
  String get searchNoResults;

  /// No description provided for @searchNoResultsMessage.
  ///
  /// In en, this message translates to:
  /// **'Try a different search term or browse categories.'**
  String get searchNoResultsMessage;

  /// No description provided for @sortBy.
  ///
  /// In en, this message translates to:
  /// **'Sort by'**
  String get sortBy;

  /// No description provided for @sortByDistance.
  ///
  /// In en, this message translates to:
  /// **'Distance'**
  String get sortByDistance;

  /// No description provided for @sortByRating.
  ///
  /// In en, this message translates to:
  /// **'Rating'**
  String get sortByRating;

  /// No description provided for @sortByPrice.
  ///
  /// In en, this message translates to:
  /// **'Price'**
  String get sortByPrice;

  /// No description provided for @popular.
  ///
  /// In en, this message translates to:
  /// **'Popular'**
  String get popular;

  /// No description provided for @restaurants.
  ///
  /// In en, this message translates to:
  /// **'Restaurants'**
  String get restaurants;

  /// No description provided for @grocery.
  ///
  /// In en, this message translates to:
  /// **'Grocery'**
  String get grocery;

  /// No description provided for @supermarket.
  ///
  /// In en, this message translates to:
  /// **'Supermarket'**
  String get supermarket;

  /// No description provided for @fruits.
  ///
  /// In en, this message translates to:
  /// **'Fruits & Veggies'**
  String get fruits;

  /// No description provided for @meat.
  ///
  /// In en, this message translates to:
  /// **'Meat & Poultry'**
  String get meat;

  /// No description provided for @seafood.
  ///
  /// In en, this message translates to:
  /// **'Seafood'**
  String get seafood;

  /// No description provided for @bakery.
  ///
  /// In en, this message translates to:
  /// **'Bakery'**
  String get bakery;

  /// No description provided for @sweets.
  ///
  /// In en, this message translates to:
  /// **'Sweets & Desserts'**
  String get sweets;

  /// No description provided for @flowers.
  ///
  /// In en, this message translates to:
  /// **'Flowers & Gifts'**
  String get flowers;

  /// No description provided for @clothing.
  ///
  /// In en, this message translates to:
  /// **'Clothing'**
  String get clothing;

  /// No description provided for @shoes.
  ///
  /// In en, this message translates to:
  /// **'Shoes'**
  String get shoes;

  /// No description provided for @electronics.
  ///
  /// In en, this message translates to:
  /// **'Electronics'**
  String get electronics;

  /// No description provided for @mobile.
  ///
  /// In en, this message translates to:
  /// **'Mobile Phones'**
  String get mobile;

  /// No description provided for @furniture.
  ///
  /// In en, this message translates to:
  /// **'Furniture'**
  String get furniture;

  /// No description provided for @fashion.
  ///
  /// In en, this message translates to:
  /// **'Fashion'**
  String get fashion;

  /// No description provided for @appliances.
  ///
  /// In en, this message translates to:
  /// **'Home Appliances'**
  String get appliances;

  /// No description provided for @homeServices.
  ///
  /// In en, this message translates to:
  /// **'Home Services'**
  String get homeServices;

  /// No description provided for @cafe.
  ///
  /// In en, this message translates to:
  /// **'Cafés & Drinks'**
  String get cafe;

  /// No description provided for @petShop.
  ///
  /// In en, this message translates to:
  /// **'Pet Shops'**
  String get petShop;

  /// No description provided for @fitness.
  ///
  /// In en, this message translates to:
  /// **'Fitness & Gyms'**
  String get fitness;

  /// No description provided for @gas.
  ///
  /// In en, this message translates to:
  /// **'Gas Stations'**
  String get gas;

  /// No description provided for @carwash.
  ///
  /// In en, this message translates to:
  /// **'Car Wash'**
  String get carwash;

  /// No description provided for @delivery.
  ///
  /// In en, this message translates to:
  /// **'Delivery'**
  String get delivery;

  /// No description provided for @offers.
  ///
  /// In en, this message translates to:
  /// **'Offers'**
  String get offers;

  /// No description provided for @recommended.
  ///
  /// In en, this message translates to:
  /// **'Recommended'**
  String get recommended;

  /// No description provided for @nearby.
  ///
  /// In en, this message translates to:
  /// **'Nearby'**
  String get nearby;

  /// No description provided for @recentOrders.
  ///
  /// In en, this message translates to:
  /// **'Recent Orders'**
  String get recentOrders;

  /// No description provided for @viewAll.
  ///
  /// In en, this message translates to:
  /// **'View All'**
  String get viewAll;

  /// No description provided for @mainCategories.
  ///
  /// In en, this message translates to:
  /// **'Main Categories'**
  String get mainCategories;

  /// No description provided for @discoverNearby.
  ///
  /// In en, this message translates to:
  /// **'Discover Around You'**
  String get discoverNearby;

  /// No description provided for @homeHeadline.
  ///
  /// In en, this message translates to:
  /// **'Delwaqty .. everything you need'**
  String get homeHeadline;

  /// No description provided for @homeHeadlineSub.
  ///
  /// In en, this message translates to:
  /// **'Restaurants • stores • services .. and more'**
  String get homeHeadlineSub;

  /// No description provided for @discoverBest.
  ///
  /// In en, this message translates to:
  /// **'Discover the best'**
  String get discoverBest;

  /// No description provided for @nearbySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Best options near your location'**
  String get nearbySubtitle;

  /// No description provided for @closest.
  ///
  /// In en, this message translates to:
  /// **'Nearest'**
  String get closest;

  /// No description provided for @topRated.
  ///
  /// In en, this message translates to:
  /// **'Top Rated'**
  String get topRated;

  /// No description provided for @egyptStatementTitle.
  ///
  /// In en, this message translates to:
  /// **'Egypt'**
  String get egyptStatementTitle;

  /// No description provided for @egyptStatementTagline.
  ///
  /// In en, this message translates to:
  /// **'Always moving the world forward'**
  String get egyptStatementTagline;

  /// No description provided for @greetingSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Always with you ... all your needs in one place'**
  String get greetingSubtitle;

  /// No description provided for @addToCart.
  ///
  /// In en, this message translates to:
  /// **'Add to Cart'**
  String get addToCart;

  /// No description provided for @cart.
  ///
  /// In en, this message translates to:
  /// **'Cart'**
  String get cart;

  /// No description provided for @checkout.
  ///
  /// In en, this message translates to:
  /// **'Checkout'**
  String get checkout;

  /// No description provided for @placeOrder.
  ///
  /// In en, this message translates to:
  /// **'Place Order'**
  String get placeOrder;

  /// No description provided for @orderPlaced.
  ///
  /// In en, this message translates to:
  /// **'Order Placed!'**
  String get orderPlaced;

  /// No description provided for @orderTracking.
  ///
  /// In en, this message translates to:
  /// **'Order Tracking'**
  String get orderTracking;

  /// No description provided for @orderHistory.
  ///
  /// In en, this message translates to:
  /// **'Order History'**
  String get orderHistory;

  /// No description provided for @myOrders.
  ///
  /// In en, this message translates to:
  /// **'My Orders'**
  String get myOrders;

  /// No description provided for @deliveryAddress.
  ///
  /// In en, this message translates to:
  /// **'Delivery Address'**
  String get deliveryAddress;

  /// No description provided for @paymentMethod.
  ///
  /// In en, this message translates to:
  /// **'Payment method'**
  String get paymentMethod;

  /// No description provided for @orderSummary.
  ///
  /// In en, this message translates to:
  /// **'Order Summary'**
  String get orderSummary;

  /// No description provided for @subtotal.
  ///
  /// In en, this message translates to:
  /// **'Subtotal'**
  String get subtotal;

  /// No description provided for @deliveryFee.
  ///
  /// In en, this message translates to:
  /// **'Delivery Fee'**
  String get deliveryFee;

  /// No description provided for @tax.
  ///
  /// In en, this message translates to:
  /// **'Tax'**
  String get tax;

  /// No description provided for @total.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get total;

  /// No description provided for @estimatedTime.
  ///
  /// In en, this message translates to:
  /// **'Estimated Time'**
  String get estimatedTime;

  /// No description provided for @estimatedArrival.
  ///
  /// In en, this message translates to:
  /// **'Estimated Arrival'**
  String get estimatedArrival;

  /// No description provided for @minutes.
  ///
  /// In en, this message translates to:
  /// **'min'**
  String get minutes;

  /// No description provided for @orderStatus.
  ///
  /// In en, this message translates to:
  /// **'Order status'**
  String get orderStatus;

  /// No description provided for @deliveryStatus.
  ///
  /// In en, this message translates to:
  /// **'Delivery status'**
  String get deliveryStatus;

  /// No description provided for @driverAssignedPending.
  ///
  /// In en, this message translates to:
  /// **'Driver will be assigned soon'**
  String get driverAssignedPending;

  /// No description provided for @driverSearchRetried.
  ///
  /// In en, this message translates to:
  /// **'Searching for a driver again'**
  String get driverSearchRetried;

  /// No description provided for @dispatchStuckMessage.
  ///
  /// In en, this message translates to:
  /// **'No driver accepted yet. Make sure you have an internet connection and try again.'**
  String get dispatchStuckMessage;

  /// No description provided for @deliveryAddressNotFound.
  ///
  /// In en, this message translates to:
  /// **'Could not find this address. Please enter a more specific address.'**
  String get deliveryAddressNotFound;

  /// No description provided for @loginRequired.
  ///
  /// In en, this message translates to:
  /// **'Please log in first'**
  String get loginRequired;

  /// No description provided for @thisDevice.
  ///
  /// In en, this message translates to:
  /// **'This device'**
  String get thisDevice;

  /// No description provided for @accountDeletionInfo.
  ///
  /// In en, this message translates to:
  /// **'You have been signed out. If account deletion fails, contact us at delwaqty.app@gmail.com'**
  String get accountDeletionInfo;

  /// No description provided for @emptyCart.
  ///
  /// In en, this message translates to:
  /// **'Your cart is empty'**
  String get emptyCart;

  /// No description provided for @emptyCartMessage.
  ///
  /// In en, this message translates to:
  /// **'Add items from restaurants and shops to get started.'**
  String get emptyCartMessage;

  /// No description provided for @clearCart.
  ///
  /// In en, this message translates to:
  /// **'Clear Cart'**
  String get clearCart;

  /// No description provided for @browseMerchants.
  ///
  /// In en, this message translates to:
  /// **'Browse Merchants'**
  String get browseMerchants;

  /// No description provided for @proceedToCheckout.
  ///
  /// In en, this message translates to:
  /// **'Proceed to Checkout'**
  String get proceedToCheckout;

  /// No description provided for @noOrders.
  ///
  /// In en, this message translates to:
  /// **'No orders yet'**
  String get noOrders;

  /// No description provided for @noOrdersMessage.
  ///
  /// In en, this message translates to:
  /// **'Your order history will appear here.'**
  String get noOrdersMessage;

  /// No description provided for @categoriesTitle.
  ///
  /// In en, this message translates to:
  /// **'Categories'**
  String get categoriesTitle;

  /// No description provided for @workingHours.
  ///
  /// In en, this message translates to:
  /// **'Working Hours'**
  String get workingHours;

  /// No description provided for @deliveryTime.
  ///
  /// In en, this message translates to:
  /// **'Delivery Time'**
  String get deliveryTime;

  /// No description provided for @rating.
  ///
  /// In en, this message translates to:
  /// **'Rating'**
  String get rating;

  /// No description provided for @reviews.
  ///
  /// In en, this message translates to:
  /// **'Reviews'**
  String get reviews;

  /// No description provided for @menu.
  ///
  /// In en, this message translates to:
  /// **'Menu'**
  String get menu;

  /// No description provided for @details.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get details;

  /// No description provided for @gallery.
  ///
  /// In en, this message translates to:
  /// **'Gallery'**
  String get gallery;

  /// No description provided for @offersTab.
  ///
  /// In en, this message translates to:
  /// **'Offers'**
  String get offersTab;

  /// No description provided for @branches.
  ///
  /// In en, this message translates to:
  /// **'Branches'**
  String get branches;

  /// No description provided for @addBranch.
  ///
  /// In en, this message translates to:
  /// **'Add Branch'**
  String get addBranch;

  /// No description provided for @branchName.
  ///
  /// In en, this message translates to:
  /// **'Branch Name'**
  String get branchName;

  /// No description provided for @phone.
  ///
  /// In en, this message translates to:
  /// **'Phone'**
  String get phone;

  /// No description provided for @address.
  ///
  /// In en, this message translates to:
  /// **'Address'**
  String get address;

  /// No description provided for @selectBranch.
  ///
  /// In en, this message translates to:
  /// **'Select Branch'**
  String get selectBranch;

  /// No description provided for @applyCoupon.
  ///
  /// In en, this message translates to:
  /// **'Apply Coupon'**
  String get applyCoupon;

  /// No description provided for @couponCode.
  ///
  /// In en, this message translates to:
  /// **'Coupon Code'**
  String get couponCode;

  /// No description provided for @removeCoupon.
  ///
  /// In en, this message translates to:
  /// **'Remove Coupon'**
  String get removeCoupon;

  /// No description provided for @couponApplied.
  ///
  /// In en, this message translates to:
  /// **'Coupon applied!'**
  String get couponApplied;

  /// No description provided for @couponInvalid.
  ///
  /// In en, this message translates to:
  /// **'Invalid coupon code'**
  String get couponInvalid;

  /// No description provided for @quantity.
  ///
  /// In en, this message translates to:
  /// **'Quantity'**
  String get quantity;

  /// No description provided for @specialInstructions.
  ///
  /// In en, this message translates to:
  /// **'Special Instructions'**
  String get specialInstructions;

  /// No description provided for @specialInstructionsHint.
  ///
  /// In en, this message translates to:
  /// **'Any allergies or preferences?'**
  String get specialInstructionsHint;

  /// No description provided for @orderConfirmed.
  ///
  /// In en, this message translates to:
  /// **'Order Confirmed'**
  String get orderConfirmed;

  /// No description provided for @orderConfirmedMessage.
  ///
  /// In en, this message translates to:
  /// **'Your order has been confirmed and the merchant is preparing it.'**
  String get orderConfirmedMessage;

  /// No description provided for @preparing.
  ///
  /// In en, this message translates to:
  /// **'Preparing'**
  String get preparing;

  /// No description provided for @ready.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get ready;

  /// No description provided for @outForDelivery.
  ///
  /// In en, this message translates to:
  /// **'Out for Delivery'**
  String get outForDelivery;

  /// No description provided for @delivered.
  ///
  /// In en, this message translates to:
  /// **'Delivered'**
  String get delivered;

  /// No description provided for @cancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get cancelled;

  /// No description provided for @rateOrder.
  ///
  /// In en, this message translates to:
  /// **'Rate Order'**
  String get rateOrder;

  /// No description provided for @reorder.
  ///
  /// In en, this message translates to:
  /// **'Reorder'**
  String get reorder;

  /// No description provided for @callDriver.
  ///
  /// In en, this message translates to:
  /// **'Call Driver'**
  String get callDriver;

  /// No description provided for @chatDriver.
  ///
  /// In en, this message translates to:
  /// **'Chat with Driver'**
  String get chatDriver;

  /// No description provided for @shareLocation.
  ///
  /// In en, this message translates to:
  /// **'Share Location'**
  String get shareLocation;

  /// No description provided for @thankYou.
  ///
  /// In en, this message translates to:
  /// **'Thank You!'**
  String get thankYou;

  /// No description provided for @orderSuccessMessage.
  ///
  /// In en, this message translates to:
  /// **'Your order has been placed successfully. You can track it in real-time.'**
  String get orderSuccessMessage;

  /// No description provided for @backToHome.
  ///
  /// In en, this message translates to:
  /// **'Back to Home'**
  String get backToHome;

  /// No description provided for @trackYourOrder.
  ///
  /// In en, this message translates to:
  /// **'Track Your Order'**
  String get trackYourOrder;

  /// No description provided for @itemAddedToCart.
  ///
  /// In en, this message translates to:
  /// **'Item added to cart'**
  String get itemAddedToCart;

  /// No description provided for @viewCart.
  ///
  /// In en, this message translates to:
  /// **'View Cart'**
  String get viewCart;

  /// No description provided for @selectDeliveryAddress.
  ///
  /// In en, this message translates to:
  /// **'Delivery address'**
  String get selectDeliveryAddress;

  /// No description provided for @addNewAddress.
  ///
  /// In en, this message translates to:
  /// **'Add New Address'**
  String get addNewAddress;

  /// No description provided for @addressLabel.
  ///
  /// In en, this message translates to:
  /// **'Label (e.g. Home)'**
  String get addressLabel;

  /// No description provided for @addressLocationRequired.
  ///
  /// In en, this message translates to:
  /// **'Pick the location on the map to save this address.'**
  String get addressLocationRequired;

  /// No description provided for @addressSaved.
  ///
  /// In en, this message translates to:
  /// **'Address saved.'**
  String get addressSaved;

  /// No description provided for @savedAddresses.
  ///
  /// In en, this message translates to:
  /// **'Saved Addresses'**
  String get savedAddresses;

  /// No description provided for @myAddresses.
  ///
  /// In en, this message translates to:
  /// **'My Addresses'**
  String get myAddresses;

  /// No description provided for @addAddress.
  ///
  /// In en, this message translates to:
  /// **'Add address'**
  String get addAddress;

  /// No description provided for @addressLabelHint.
  ///
  /// In en, this message translates to:
  /// **'Name (Home, Work...)'**
  String get addressLabelHint;

  /// No description provided for @setAsDefaultAddress.
  ///
  /// In en, this message translates to:
  /// **'Set as default'**
  String get setAsDefaultAddress;

  /// No description provided for @defaultAddressBadge.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get defaultAddressBadge;

  /// No description provided for @deleteAddressConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete this saved address?'**
  String get deleteAddressConfirm;

  /// No description provided for @addressDeleted.
  ///
  /// In en, this message translates to:
  /// **'Address deleted'**
  String get addressDeleted;

  /// No description provided for @addressUpdated.
  ///
  /// In en, this message translates to:
  /// **'Address updated'**
  String get addressUpdated;

  /// No description provided for @noSavedAddresses.
  ///
  /// In en, this message translates to:
  /// **'No saved addresses yet'**
  String get noSavedAddresses;

  /// No description provided for @addressLine1.
  ///
  /// In en, this message translates to:
  /// **'Address Line 1'**
  String get addressLine1;

  /// No description provided for @addressLine2.
  ///
  /// In en, this message translates to:
  /// **'Address Line 2'**
  String get addressLine2;

  /// No description provided for @city.
  ///
  /// In en, this message translates to:
  /// **'City'**
  String get city;

  /// No description provided for @postalCode.
  ///
  /// In en, this message translates to:
  /// **'Postal Code'**
  String get postalCode;

  /// No description provided for @cashOnDelivery.
  ///
  /// In en, this message translates to:
  /// **'Cash on Delivery'**
  String get cashOnDelivery;

  /// No description provided for @cashOnDeliveryHint.
  ///
  /// In en, this message translates to:
  /// **'Collected by the courier on delivery'**
  String get cashOnDeliveryHint;

  /// No description provided for @totalIncludesDelivery.
  ///
  /// In en, this message translates to:
  /// **'Total, delivery included'**
  String get totalIncludesDelivery;

  /// No description provided for @creditCard.
  ///
  /// In en, this message translates to:
  /// **'Credit Card'**
  String get creditCard;

  /// No description provided for @digitalWallet.
  ///
  /// In en, this message translates to:
  /// **'Digital Wallet'**
  String get digitalWallet;

  /// No description provided for @selectPaymentMethod.
  ///
  /// In en, this message translates to:
  /// **'Select Payment Method'**
  String get selectPaymentMethod;

  /// No description provided for @apply.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get apply;

  /// No description provided for @orderDetails.
  ///
  /// In en, this message translates to:
  /// **'Order Details'**
  String get orderDetails;

  /// No description provided for @orderTimeline.
  ///
  /// In en, this message translates to:
  /// **'Order Timeline'**
  String get orderTimeline;

  /// No description provided for @itemCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No items} =1{1 item} other{{count} items}}'**
  String itemCount(num count);

  /// No description provided for @itemCountOther.
  ///
  /// In en, this message translates to:
  /// **'items'**
  String get itemCountOther;

  /// No description provided for @egp.
  ///
  /// In en, this message translates to:
  /// **'EGP'**
  String get egp;

  /// No description provided for @provTabCashier.
  ///
  /// In en, this message translates to:
  /// **'Cashier'**
  String get provTabCashier;

  /// No description provided for @provTabMenu.
  ///
  /// In en, this message translates to:
  /// **'Menu'**
  String get provTabMenu;

  /// No description provided for @provManageMenu.
  ///
  /// In en, this message translates to:
  /// **'Manage menu'**
  String get provManageMenu;

  /// No description provided for @provTabItems.
  ///
  /// In en, this message translates to:
  /// **'Items'**
  String get provTabItems;

  /// No description provided for @provManageItems.
  ///
  /// In en, this message translates to:
  /// **'Manage items'**
  String get provManageItems;

  /// No description provided for @provTabTableBookings.
  ///
  /// In en, this message translates to:
  /// **'Table bookings'**
  String get provTabTableBookings;

  /// No description provided for @provTabJobs.
  ///
  /// In en, this message translates to:
  /// **'Jobs'**
  String get provTabJobs;

  /// No description provided for @provServiceRequests.
  ///
  /// In en, this message translates to:
  /// **'Service requests'**
  String get provServiceRequests;

  /// No description provided for @provTabLessonRequests.
  ///
  /// In en, this message translates to:
  /// **'Lesson requests'**
  String get provTabLessonRequests;

  /// No description provided for @provTabAppointments.
  ///
  /// In en, this message translates to:
  /// **'Appointments'**
  String get provTabAppointments;

  /// No description provided for @provTabMyServices.
  ///
  /// In en, this message translates to:
  /// **'My services'**
  String get provTabMyServices;

  /// No description provided for @provTabMyLessons.
  ///
  /// In en, this message translates to:
  /// **'My lessons'**
  String get provTabMyLessons;

  /// No description provided for @provMyServicesPrices.
  ///
  /// In en, this message translates to:
  /// **'My services & prices'**
  String get provMyServicesPrices;

  /// No description provided for @provMyLessonsPrices.
  ///
  /// In en, this message translates to:
  /// **'My lessons & prices'**
  String get provMyLessonsPrices;

  /// No description provided for @provPricesAdminManaged.
  ///
  /// In en, this message translates to:
  /// **'Prices are set by the admin team. Contact support to change them.'**
  String get provPricesAdminManaged;

  /// No description provided for @provEmptyServices.
  ///
  /// In en, this message translates to:
  /// **'No services are registered on your account yet'**
  String get provEmptyServices;

  /// No description provided for @provEmptyLessons.
  ///
  /// In en, this message translates to:
  /// **'No lessons are registered on your account yet'**
  String get provEmptyLessons;

  /// No description provided for @provHourlyRate.
  ///
  /// In en, this message translates to:
  /// **'Hourly rate'**
  String get provHourlyRate;

  /// No description provided for @provFixedPrice.
  ///
  /// In en, this message translates to:
  /// **'Fixed price'**
  String get provFixedPrice;

  /// No description provided for @provPriceNotSet.
  ///
  /// In en, this message translates to:
  /// **'Price not set by admin yet'**
  String get provPriceNotSet;

  /// No description provided for @searchRestaurants.
  ///
  /// In en, this message translates to:
  /// **'Search restaurants...'**
  String get searchRestaurants;

  /// No description provided for @searchProducts.
  ///
  /// In en, this message translates to:
  /// **'Search products...'**
  String get searchProducts;

  /// No description provided for @filters.
  ///
  /// In en, this message translates to:
  /// **'Filters'**
  String get filters;

  /// No description provided for @openNow.
  ///
  /// In en, this message translates to:
  /// **'Open Now'**
  String get openNow;

  /// No description provided for @priceRange.
  ///
  /// In en, this message translates to:
  /// **'Price Range'**
  String get priceRange;

  /// No description provided for @freeDelivery.
  ///
  /// In en, this message translates to:
  /// **'Free Delivery'**
  String get freeDelivery;

  /// No description provided for @minOrder.
  ///
  /// In en, this message translates to:
  /// **'Min'**
  String get minOrder;

  /// No description provided for @addMoreToReachMinOrder.
  ///
  /// In en, this message translates to:
  /// **'Add {amount} {currency} more to reach the minimum order'**
  String addMoreToReachMinOrder(String amount, String currency);

  /// No description provided for @highestRated.
  ///
  /// In en, this message translates to:
  /// **'Highest Rated'**
  String get highestRated;

  /// No description provided for @discount.
  ///
  /// In en, this message translates to:
  /// **'Discount'**
  String get discount;

  /// No description provided for @enterCouponCode.
  ///
  /// In en, this message translates to:
  /// **'Enter coupon code'**
  String get enterCouponCode;

  /// No description provided for @resolved.
  ///
  /// In en, this message translates to:
  /// **'Resolved'**
  String get resolved;

  /// No description provided for @pending.
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get pending;

  /// No description provided for @confirmed.
  ///
  /// In en, this message translates to:
  /// **'Confirmed'**
  String get confirmed;

  /// No description provided for @pickedUp.
  ///
  /// In en, this message translates to:
  /// **'Picked Up'**
  String get pickedUp;

  /// No description provided for @inTransit.
  ///
  /// In en, this message translates to:
  /// **'In Transit'**
  String get inTransit;

  /// No description provided for @onboardingTitle6.
  ///
  /// In en, this message translates to:
  /// **'Shop Online'**
  String get onboardingTitle6;

  /// No description provided for @onboardingDesc6.
  ///
  /// In en, this message translates to:
  /// **'From groceries to electronics, fashion to furniture — shop from hundreds of stores and get fast delivery.'**
  String get onboardingDesc6;

  /// No description provided for @loginWithGoogle.
  ///
  /// In en, this message translates to:
  /// **'Continue with Google'**
  String get loginWithGoogle;

  /// No description provided for @loginWithApple.
  ///
  /// In en, this message translates to:
  /// **'Continue with Apple'**
  String get loginWithApple;

  /// No description provided for @loginWithFacebook.
  ///
  /// In en, this message translates to:
  /// **'Continue with Facebook'**
  String get loginWithFacebook;

  /// No description provided for @loginWithPhone.
  ///
  /// In en, this message translates to:
  /// **'Continue with Phone'**
  String get loginWithPhone;

  /// No description provided for @orContinueWith.
  ///
  /// In en, this message translates to:
  /// **'Or continue with'**
  String get orContinueWith;

  /// No description provided for @agreementPrefix.
  ///
  /// In en, this message translates to:
  /// **'By continuing, you agree to our '**
  String get agreementPrefix;

  /// No description provided for @termsOfService.
  ///
  /// In en, this message translates to:
  /// **'Terms of Service'**
  String get termsOfService;

  /// No description provided for @and.
  ///
  /// In en, this message translates to:
  /// **' and '**
  String get and;

  /// No description provided for @privacyPolicy.
  ///
  /// In en, this message translates to:
  /// **'Privacy Policy'**
  String get privacyPolicy;

  /// No description provided for @superAppTagline.
  ///
  /// In en, this message translates to:
  /// **'Your everyday super app'**
  String get superAppTagline;

  /// No description provided for @allServicesInOneApp.
  ///
  /// In en, this message translates to:
  /// **'All services in one app'**
  String get allServicesInOneApp;

  /// No description provided for @fastDelivery.
  ///
  /// In en, this message translates to:
  /// **'Fast Delivery'**
  String get fastDelivery;

  /// No description provided for @fastDeliveryDesc.
  ///
  /// In en, this message translates to:
  /// **'Get your orders delivered in minutes'**
  String get fastDeliveryDesc;

  /// No description provided for @trustedMerchants.
  ///
  /// In en, this message translates to:
  /// **'Trusted Merchants'**
  String get trustedMerchants;

  /// No description provided for @trustedMerchantsDesc.
  ///
  /// In en, this message translates to:
  /// **'Only verified and top-rated stores'**
  String get trustedMerchantsDesc;

  /// No description provided for @liveTracking.
  ///
  /// In en, this message translates to:
  /// **'Live Tracking'**
  String get liveTracking;

  /// No description provided for @liveTrackingDesc.
  ///
  /// In en, this message translates to:
  /// **'Track your orders in real-time'**
  String get liveTrackingDesc;

  /// No description provided for @guestMode.
  ///
  /// In en, this message translates to:
  /// **'Guest Mode'**
  String get guestMode;

  /// No description provided for @guestModeHint.
  ///
  /// In en, this message translates to:
  /// **'Sign in to access your orders, favorites, and profile.'**
  String get guestModeHint;

  /// No description provided for @noResults.
  ///
  /// In en, this message translates to:
  /// **'No results found'**
  String get noResults;

  /// No description provided for @errorLoading.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get errorLoading;

  /// No description provided for @nearbyEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'No merchants found nearby. Try expanding your search.'**
  String get nearbyEmptyHint;

  /// No description provided for @nearbyServiceEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'No service providers nearby. Try expanding your search.'**
  String get nearbyServiceEmptyHint;

  /// No description provided for @homeDistanceKm.
  ///
  /// In en, this message translates to:
  /// **'{km} km'**
  String homeDistanceKm(String km);

  /// No description provided for @homeDistanceMeters.
  ///
  /// In en, this message translates to:
  /// **'{m} m'**
  String homeDistanceMeters(String m);

  /// No description provided for @homeNearbyWidened.
  ///
  /// In en, this message translates to:
  /// **'Not many places close by, so these are the nearest.'**
  String get homeNearbyWidened;

  /// No description provided for @checkYourEmail.
  ///
  /// In en, this message translates to:
  /// **'Check Your Email'**
  String get checkYourEmail;

  /// No description provided for @emailConfirmationSent.
  ///
  /// In en, this message translates to:
  /// **'We sent a confirmation link to {email}. Please check your inbox and click the link to activate your account.'**
  String emailConfirmationSent(Object email);

  /// No description provided for @goToLogin.
  ///
  /// In en, this message translates to:
  /// **'Go to Login'**
  String get goToLogin;

  /// No description provided for @admin.
  ///
  /// In en, this message translates to:
  /// **'Admin'**
  String get admin;

  /// No description provided for @discover.
  ///
  /// In en, this message translates to:
  /// **'Discover'**
  String get discover;

  /// No description provided for @searchMerchantsProducts.
  ///
  /// In en, this message translates to:
  /// **'Search merchants, products...'**
  String get searchMerchantsProducts;

  /// No description provided for @all.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get all;

  /// No description provided for @featured.
  ///
  /// In en, this message translates to:
  /// **'Featured'**
  String get featured;

  /// No description provided for @allMerchants.
  ///
  /// In en, this message translates to:
  /// **'All Merchants'**
  String get allMerchants;

  /// No description provided for @noMerchantsFound.
  ///
  /// In en, this message translates to:
  /// **'No merchants found'**
  String get noMerchantsFound;

  /// No description provided for @open.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get open;

  /// No description provided for @closed.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get closed;

  /// No description provided for @markAllRead.
  ///
  /// In en, this message translates to:
  /// **'Mark all read'**
  String get markAllRead;

  /// No description provided for @noNotifications.
  ///
  /// In en, this message translates to:
  /// **'No notifications'**
  String get noNotifications;

  /// No description provided for @noNotificationsMessage.
  ///
  /// In en, this message translates to:
  /// **'You\'re all caught up! New notifications will appear here.'**
  String get noNotificationsMessage;

  /// No description provided for @totalUsers.
  ///
  /// In en, this message translates to:
  /// **'Total Users'**
  String get totalUsers;

  /// No description provided for @totalMerchants.
  ///
  /// In en, this message translates to:
  /// **'Merchants'**
  String get totalMerchants;

  /// No description provided for @totalOrders.
  ///
  /// In en, this message translates to:
  /// **'Total Orders'**
  String get totalOrders;

  /// No description provided for @revenue.
  ///
  /// In en, this message translates to:
  /// **'Revenue'**
  String get revenue;

  /// No description provided for @activeDrivers.
  ///
  /// In en, this message translates to:
  /// **'Active Drivers'**
  String get activeDrivers;

  /// No description provided for @recentActivity.
  ///
  /// In en, this message translates to:
  /// **'Recent Activity'**
  String get recentActivity;

  /// No description provided for @noDataAvailable.
  ///
  /// In en, this message translates to:
  /// **'No data available'**
  String get noDataAvailable;

  /// No description provided for @noRecentActivity.
  ///
  /// In en, this message translates to:
  /// **'No recent activity'**
  String get noRecentActivity;

  /// No description provided for @errorLoadingMetrics.
  ///
  /// In en, this message translates to:
  /// **'Error loading metrics'**
  String get errorLoadingMetrics;

  /// No description provided for @errorLoadingActivity.
  ///
  /// In en, this message translates to:
  /// **'Error loading activity'**
  String get errorLoadingActivity;

  /// No description provided for @userManagement.
  ///
  /// In en, this message translates to:
  /// **'User Management'**
  String get userManagement;

  /// No description provided for @searchUsers.
  ///
  /// In en, this message translates to:
  /// **'Search users...'**
  String get searchUsers;

  /// No description provided for @addUser.
  ///
  /// In en, this message translates to:
  /// **'Add Admin User'**
  String get addUser;

  /// No description provided for @noUsersFound.
  ///
  /// In en, this message translates to:
  /// **'No users found'**
  String get noUsersFound;

  /// No description provided for @activate.
  ///
  /// In en, this message translates to:
  /// **'Activate'**
  String get activate;

  /// No description provided for @suspend.
  ///
  /// In en, this message translates to:
  /// **'Suspend'**
  String get suspend;

  /// No description provided for @role.
  ///
  /// In en, this message translates to:
  /// **'Role'**
  String get role;

  /// No description provided for @create.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get create;

  /// No description provided for @orderManagement.
  ///
  /// In en, this message translates to:
  /// **'Order Management'**
  String get orderManagement;

  /// No description provided for @searchOrders.
  ///
  /// In en, this message translates to:
  /// **'Search orders...'**
  String get searchOrders;

  /// No description provided for @filterOrders.
  ///
  /// In en, this message translates to:
  /// **'Filter Orders'**
  String get filterOrders;

  /// No description provided for @noOrdersFound.
  ///
  /// In en, this message translates to:
  /// **'No orders found'**
  String get noOrdersFound;

  /// No description provided for @noOrdersFoundHint.
  ///
  /// In en, this message translates to:
  /// **'New orders will show up here'**
  String get noOrdersFoundHint;

  /// No description provided for @markInTransit.
  ///
  /// In en, this message translates to:
  /// **'Mark In Transit'**
  String get markInTransit;

  /// No description provided for @markDelivered.
  ///
  /// In en, this message translates to:
  /// **'Mark Delivered'**
  String get markDelivered;

  /// No description provided for @cancelOrder.
  ///
  /// In en, this message translates to:
  /// **'Cancel Order'**
  String get cancelOrder;

  /// No description provided for @merchantManagement.
  ///
  /// In en, this message translates to:
  /// **'Merchant Management'**
  String get merchantManagement;

  /// No description provided for @searchMerchantsAdmin.
  ///
  /// In en, this message translates to:
  /// **'Search merchants...'**
  String get searchMerchantsAdmin;

  /// No description provided for @noMerchantsAdmin.
  ///
  /// In en, this message translates to:
  /// **'No merchants found'**
  String get noMerchantsAdmin;

  /// No description provided for @filter.
  ///
  /// In en, this message translates to:
  /// **'Filter'**
  String get filter;

  /// No description provided for @verify.
  ///
  /// In en, this message translates to:
  /// **'Verify'**
  String get verify;

  /// No description provided for @setPending.
  ///
  /// In en, this message translates to:
  /// **'Set Pending'**
  String get setPending;

  /// No description provided for @platformSettings.
  ///
  /// In en, this message translates to:
  /// **'Platform Settings'**
  String get platformSettings;

  /// No description provided for @generalSettings.
  ///
  /// In en, this message translates to:
  /// **'General Settings'**
  String get generalSettings;

  /// No description provided for @supportEmail.
  ///
  /// In en, this message translates to:
  /// **'Support Email'**
  String get supportEmail;

  /// No description provided for @maxDriversPerZone.
  ///
  /// In en, this message translates to:
  /// **'Max Drivers Per Zone'**
  String get maxDriversPerZone;

  /// No description provided for @defaultDeliveryRadiusKm.
  ///
  /// In en, this message translates to:
  /// **'Default max delivery radius (km)'**
  String get defaultDeliveryRadiusKm;

  /// No description provided for @maintenanceMode.
  ///
  /// In en, this message translates to:
  /// **'Maintenance Mode'**
  String get maintenanceMode;

  /// No description provided for @maintenanceModeDesc.
  ///
  /// In en, this message translates to:
  /// **'Temporarily disable the app'**
  String get maintenanceModeDesc;

  /// No description provided for @saveSettings.
  ///
  /// In en, this message translates to:
  /// **'Save Settings'**
  String get saveSettings;

  /// No description provided for @settingsSaved.
  ///
  /// In en, this message translates to:
  /// **'Settings saved'**
  String get settingsSaved;

  /// No description provided for @settingsFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to save settings'**
  String get settingsFailed;

  /// No description provided for @account.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get account;

  /// No description provided for @privacySecurity.
  ///
  /// In en, this message translates to:
  /// **'Privacy & Security'**
  String get privacySecurity;

  /// No description provided for @helpCenter.
  ///
  /// In en, this message translates to:
  /// **'Help Center'**
  String get helpCenter;

  /// No description provided for @about.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get about;

  /// No description provided for @version.
  ///
  /// In en, this message translates to:
  /// **'Version 1.0.0'**
  String get version;

  /// No description provided for @legal.
  ///
  /// In en, this message translates to:
  /// **'Legal'**
  String get legal;

  /// No description provided for @verified.
  ///
  /// In en, this message translates to:
  /// **'Verified'**
  String get verified;

  /// No description provided for @riyadhSaudiArabia.
  ///
  /// In en, this message translates to:
  /// **'Riyadh, Saudi Arabia'**
  String get riyadhSaudiArabia;

  /// No description provided for @searchingForLocation.
  ///
  /// In en, this message translates to:
  /// **'Searching for location...'**
  String get searchingForLocation;

  /// No description provided for @locationUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Location unavailable'**
  String get locationUnavailable;

  /// No description provided for @dineIn.
  ///
  /// In en, this message translates to:
  /// **'Dine In'**
  String get dineIn;

  /// No description provided for @takeaway.
  ///
  /// In en, this message translates to:
  /// **'Takeaway'**
  String get takeaway;

  /// No description provided for @reserveATable.
  ///
  /// In en, this message translates to:
  /// **'Reserve a Table'**
  String get reserveATable;

  /// No description provided for @noBranches.
  ///
  /// In en, this message translates to:
  /// **'No branches available'**
  String get noBranches;

  /// No description provided for @primaryBranch.
  ///
  /// In en, this message translates to:
  /// **'Main'**
  String get primaryBranch;

  /// No description provided for @distanceAway.
  ///
  /// In en, this message translates to:
  /// **'away'**
  String get distanceAway;

  /// No description provided for @km.
  ///
  /// In en, this message translates to:
  /// **'km'**
  String get km;

  /// No description provided for @prepTime.
  ///
  /// In en, this message translates to:
  /// **'Prep Time'**
  String get prepTime;

  /// No description provided for @avgPrepTime.
  ///
  /// In en, this message translates to:
  /// **'Avg. {minutes} min'**
  String avgPrepTime(Object minutes);

  /// No description provided for @opensAt.
  ///
  /// In en, this message translates to:
  /// **'Opens at {time}'**
  String opensAt(Object time);

  /// No description provided for @closesAt.
  ///
  /// In en, this message translates to:
  /// **'Closes at {time}'**
  String closesAt(Object time);

  /// No description provided for @closedToday.
  ///
  /// In en, this message translates to:
  /// **'Closed today'**
  String get closedToday;

  /// No description provided for @openToday.
  ///
  /// In en, this message translates to:
  /// **'Open today'**
  String get openToday;

  /// No description provided for @selectDate.
  ///
  /// In en, this message translates to:
  /// **'Select Date'**
  String get selectDate;

  /// No description provided for @selectTime.
  ///
  /// In en, this message translates to:
  /// **'Select Time'**
  String get selectTime;

  /// No description provided for @partySize.
  ///
  /// In en, this message translates to:
  /// **'Party Size'**
  String get partySize;

  /// No description provided for @guests.
  ///
  /// In en, this message translates to:
  /// **'guests'**
  String get guests;

  /// No description provided for @availableSlots.
  ///
  /// In en, this message translates to:
  /// **'Available Slots'**
  String get availableSlots;

  /// No description provided for @noSlotsAvailable.
  ///
  /// In en, this message translates to:
  /// **'No available slots for this date'**
  String get noSlotsAvailable;

  /// No description provided for @confirmReservation.
  ///
  /// In en, this message translates to:
  /// **'Confirm Reservation'**
  String get confirmReservation;

  /// No description provided for @reservationConfirmed.
  ///
  /// In en, this message translates to:
  /// **'Reservation Confirmed!'**
  String get reservationConfirmed;

  /// No description provided for @reservationPending.
  ///
  /// In en, this message translates to:
  /// **'Reservation Pending'**
  String get reservationPending;

  /// No description provided for @reservationCancelled.
  ///
  /// In en, this message translates to:
  /// **'Reservation Cancelled'**
  String get reservationCancelled;

  /// No description provided for @cancelReservation.
  ///
  /// In en, this message translates to:
  /// **'Cancel Reservation'**
  String get cancelReservation;

  /// No description provided for @modifyReservation.
  ///
  /// In en, this message translates to:
  /// **'Modify Reservation'**
  String get modifyReservation;

  /// No description provided for @specialRequests.
  ///
  /// In en, this message translates to:
  /// **'Special Requests'**
  String get specialRequests;

  /// No description provided for @specialRequestsHint.
  ///
  /// In en, this message translates to:
  /// **'Any dietary needs or seating preferences?'**
  String get specialRequestsHint;

  /// No description provided for @duration.
  ///
  /// In en, this message translates to:
  /// **'Duration'**
  String get duration;

  /// No description provided for @minutesValue.
  ///
  /// In en, this message translates to:
  /// **'{value} min'**
  String minutesValue(Object value);

  /// No description provided for @myReservations.
  ///
  /// In en, this message translates to:
  /// **'My Reservations'**
  String get myReservations;

  /// No description provided for @noReservations.
  ///
  /// In en, this message translates to:
  /// **'No reservations yet'**
  String get noReservations;

  /// No description provided for @noReservationsMessage.
  ///
  /// In en, this message translates to:
  /// **'Book a table at your favorite restaurant.'**
  String get noReservationsMessage;

  /// No description provided for @upcomingReservations.
  ///
  /// In en, this message translates to:
  /// **'Upcoming'**
  String get upcomingReservations;

  /// No description provided for @pastReservations.
  ///
  /// In en, this message translates to:
  /// **'Past'**
  String get pastReservations;

  /// No description provided for @activeOffers.
  ///
  /// In en, this message translates to:
  /// **'Active Offers'**
  String get activeOffers;

  /// No description provided for @noOffersAvailable.
  ///
  /// In en, this message translates to:
  /// **'No offers available'**
  String get noOffersAvailable;

  /// No description provided for @validUntil.
  ///
  /// In en, this message translates to:
  /// **'Valid until {date}'**
  String validUntil(Object date);

  /// No description provided for @minOrderRequired.
  ///
  /// In en, this message translates to:
  /// **'Min. order {amount} {currency}'**
  String minOrderRequired(Object amount, Object currency);

  /// No description provided for @useOffer.
  ///
  /// In en, this message translates to:
  /// **'Use Offer'**
  String get useOffer;

  /// No description provided for @offerExpired.
  ///
  /// In en, this message translates to:
  /// **'Offer expired'**
  String get offerExpired;

  /// No description provided for @automaticOffers.
  ///
  /// In en, this message translates to:
  /// **'Auto-applied Offers'**
  String get automaticOffers;

  /// No description provided for @percentageOff.
  ///
  /// In en, this message translates to:
  /// **'{value}% off'**
  String percentageOff(Object value);

  /// No description provided for @fixedOff.
  ///
  /// In en, this message translates to:
  /// **'{amount} {currency} off'**
  String fixedOff(Object amount, Object currency);

  /// No description provided for @deliveryZones.
  ///
  /// In en, this message translates to:
  /// **'Delivery Zones'**
  String get deliveryZones;

  /// No description provided for @deliveryAvailableFeeAtCheckout.
  ///
  /// In en, this message translates to:
  /// **'Delivery is available for this store — the delivery fee and time are shown at checkout'**
  String get deliveryAvailableFeeAtCheckout;

  /// No description provided for @deliversTo.
  ///
  /// In en, this message translates to:
  /// **'Delivers to'**
  String get deliversTo;

  /// No description provided for @zoneDeliveryFee.
  ///
  /// In en, this message translates to:
  /// **'Delivery: {fee} {currency}'**
  String zoneDeliveryFee(Object currency, Object fee);

  /// No description provided for @zoneMinOrder.
  ///
  /// In en, this message translates to:
  /// **'Min. order: {amount} {currency}'**
  String zoneMinOrder(Object amount, Object currency);

  /// No description provided for @estimatedDeliveryTime.
  ///
  /// In en, this message translates to:
  /// **'~{minutes} min'**
  String estimatedDeliveryTime(Object minutes);

  /// No description provided for @chooseOptions.
  ///
  /// In en, this message translates to:
  /// **'Choose options'**
  String get chooseOptions;

  /// No description provided for @requiredOption.
  ///
  /// In en, this message translates to:
  /// **'Required'**
  String get requiredOption;

  /// No description provided for @optionalOption.
  ///
  /// In en, this message translates to:
  /// **'Optional'**
  String get optionalOption;

  /// No description provided for @selectOne.
  ///
  /// In en, this message translates to:
  /// **'Select one'**
  String get selectOne;

  /// No description provided for @selectUpTo.
  ///
  /// In en, this message translates to:
  /// **'Select up to {count}'**
  String selectUpTo(Object count);

  /// No description provided for @additionalCost.
  ///
  /// In en, this message translates to:
  /// **'+{amount} {currency}'**
  String additionalCost(Object amount, Object currency);

  /// No description provided for @searchMenu.
  ///
  /// In en, this message translates to:
  /// **'Search menu...'**
  String get searchMenu;

  /// No description provided for @noProductsInCategory.
  ///
  /// In en, this message translates to:
  /// **'No items in this category'**
  String get noProductsInCategory;

  /// No description provided for @popularItems.
  ///
  /// In en, this message translates to:
  /// **'Popular Items'**
  String get popularItems;

  /// No description provided for @mostRequested.
  ///
  /// In en, this message translates to:
  /// **'Most Requested'**
  String get mostRequested;

  /// No description provided for @allCategories.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get allCategories;

  /// No description provided for @outOfStock.
  ///
  /// In en, this message translates to:
  /// **'Out of Stock'**
  String get outOfStock;

  /// No description provided for @inStock.
  ///
  /// In en, this message translates to:
  /// **'In Stock'**
  String get inStock;

  /// No description provided for @writeReview.
  ///
  /// In en, this message translates to:
  /// **'Write a Review'**
  String get writeReview;

  /// No description provided for @ratingBreakdown.
  ///
  /// In en, this message translates to:
  /// **'Rating Breakdown'**
  String get ratingBreakdown;

  /// No description provided for @ratingBreakdownIncludesProducts.
  ///
  /// In en, this message translates to:
  /// **'Includes restaurant and product reviews ({count})'**
  String ratingBreakdownIncludesProducts(Object count);

  /// No description provided for @basedOnReviews.
  ///
  /// In en, this message translates to:
  /// **'Based on {count} reviews'**
  String basedOnReviews(Object count);

  /// No description provided for @noReviewsYet.
  ///
  /// In en, this message translates to:
  /// **'No reviews yet'**
  String get noReviewsYet;

  /// No description provided for @noComment.
  ///
  /// In en, this message translates to:
  /// **'No comment'**
  String get noComment;

  /// No description provided for @beTheFirst.
  ///
  /// In en, this message translates to:
  /// **'Be the first to review!'**
  String get beTheFirst;

  /// No description provided for @yourRating.
  ///
  /// In en, this message translates to:
  /// **'Your Rating'**
  String get yourRating;

  /// No description provided for @yourReview.
  ///
  /// In en, this message translates to:
  /// **'Your Review'**
  String get yourReview;

  /// No description provided for @submitReview.
  ///
  /// In en, this message translates to:
  /// **'Submit Review'**
  String get submitReview;

  /// No description provided for @reviewAlreadySubmitted.
  ///
  /// In en, this message translates to:
  /// **'You already reviewed this order.'**
  String get reviewAlreadySubmitted;

  /// No description provided for @reviewSubmitted.
  ///
  /// In en, this message translates to:
  /// **'Review submitted! Thank you.'**
  String get reviewSubmitted;

  /// No description provided for @reviewNeedsDeliveredOrder.
  ///
  /// In en, this message translates to:
  /// **'You can rate this store after you receive your first order from it.'**
  String get reviewNeedsDeliveredOrder;

  /// No description provided for @reviewAlreadyRatedStore.
  ///
  /// In en, this message translates to:
  /// **'You\'ve already rated this store.'**
  String get reviewAlreadyRatedStore;

  /// No description provided for @serviceReviewNeedsCompletedBooking.
  ///
  /// In en, this message translates to:
  /// **'You can rate this service after your first booking is completed.'**
  String get serviceReviewNeedsCompletedBooking;

  /// No description provided for @selectBranchFirst.
  ///
  /// In en, this message translates to:
  /// **'Please select a branch first'**
  String get selectBranchFirst;

  /// No description provided for @today.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get today;

  /// No description provided for @tomorrow.
  ///
  /// In en, this message translates to:
  /// **'Tomorrow'**
  String get tomorrow;

  /// No description provided for @fullMenu.
  ///
  /// In en, this message translates to:
  /// **'Full Menu'**
  String get fullMenu;

  /// No description provided for @viewFullMenu.
  ///
  /// In en, this message translates to:
  /// **'View Full Menu'**
  String get viewFullMenu;

  /// No description provided for @allOffers.
  ///
  /// In en, this message translates to:
  /// **'All Offers'**
  String get allOffers;

  /// No description provided for @allReviews.
  ///
  /// In en, this message translates to:
  /// **'All Reviews'**
  String get allReviews;

  /// No description provided for @contactInfo.
  ///
  /// In en, this message translates to:
  /// **'Contact Info'**
  String get contactInfo;

  /// No description provided for @directions.
  ///
  /// In en, this message translates to:
  /// **'Directions'**
  String get directions;

  /// No description provided for @shareRestaurant.
  ///
  /// In en, this message translates to:
  /// **'Share Restaurant'**
  String get shareRestaurant;

  /// No description provided for @reportRestaurant.
  ///
  /// In en, this message translates to:
  /// **'Report'**
  String get reportRestaurant;

  /// No description provided for @merchantDashboard.
  ///
  /// In en, this message translates to:
  /// **'Dashboard'**
  String get merchantDashboard;

  /// No description provided for @overview.
  ///
  /// In en, this message translates to:
  /// **'Overview'**
  String get overview;

  /// No description provided for @days.
  ///
  /// In en, this message translates to:
  /// **'days'**
  String get days;

  /// No description provided for @analytics.
  ///
  /// In en, this message translates to:
  /// **'Analytics'**
  String get analytics;

  /// No description provided for @quickActions.
  ///
  /// In en, this message translates to:
  /// **'Quick Actions'**
  String get quickActions;

  /// No description provided for @todayOrders.
  ///
  /// In en, this message translates to:
  /// **'Today\'s Orders'**
  String get todayOrders;

  /// No description provided for @viewOrders.
  ///
  /// In en, this message translates to:
  /// **'View Orders'**
  String get viewOrders;

  /// No description provided for @manageProducts.
  ///
  /// In en, this message translates to:
  /// **'Manage Products'**
  String get manageProducts;

  /// No description provided for @createOffer.
  ///
  /// In en, this message translates to:
  /// **'Create Offer'**
  String get createOffer;

  /// No description provided for @manageOffers.
  ///
  /// In en, this message translates to:
  /// **'Manage Offers'**
  String get manageOffers;

  /// No description provided for @yourOffers.
  ///
  /// In en, this message translates to:
  /// **'Your Offers'**
  String get yourOffers;

  /// No description provided for @addOffer.
  ///
  /// In en, this message translates to:
  /// **'Add Offer'**
  String get addOffer;

  /// No description provided for @editOffer.
  ///
  /// In en, this message translates to:
  /// **'Edit Offer'**
  String get editOffer;

  /// No description provided for @deleteOffer.
  ///
  /// In en, this message translates to:
  /// **'Delete Offer'**
  String get deleteOffer;

  /// No description provided for @offerTitle.
  ///
  /// In en, this message translates to:
  /// **'Offer Title'**
  String get offerTitle;

  /// No description provided for @enterOfferTitle.
  ///
  /// In en, this message translates to:
  /// **'Enter offer title'**
  String get enterOfferTitle;

  /// No description provided for @offerDescription.
  ///
  /// In en, this message translates to:
  /// **'Description (optional)'**
  String get offerDescription;

  /// No description provided for @enterOfferDescription.
  ///
  /// In en, this message translates to:
  /// **'Enter offer description'**
  String get enterOfferDescription;

  /// No description provided for @discountType.
  ///
  /// In en, this message translates to:
  /// **'Discount Type'**
  String get discountType;

  /// No description provided for @percentage.
  ///
  /// In en, this message translates to:
  /// **'Percentage'**
  String get percentage;

  /// No description provided for @fixedAmount.
  ///
  /// In en, this message translates to:
  /// **'Fixed Amount'**
  String get fixedAmount;

  /// No description provided for @discountValue.
  ///
  /// In en, this message translates to:
  /// **'Discount Value'**
  String get discountValue;

  /// No description provided for @enterDiscountValue.
  ///
  /// In en, this message translates to:
  /// **'Enter discount value'**
  String get enterDiscountValue;

  /// No description provided for @minimumOrder.
  ///
  /// In en, this message translates to:
  /// **'Min. order'**
  String get minimumOrder;

  /// No description provided for @enterMinimumOrder.
  ///
  /// In en, this message translates to:
  /// **'Enter minimum order amount'**
  String get enterMinimumOrder;

  /// No description provided for @maximumDiscount.
  ///
  /// In en, this message translates to:
  /// **'Maximum Discount (optional)'**
  String get maximumDiscount;

  /// No description provided for @enterMaximumDiscount.
  ///
  /// In en, this message translates to:
  /// **'Enter maximum discount'**
  String get enterMaximumDiscount;

  /// No description provided for @startDate.
  ///
  /// In en, this message translates to:
  /// **'Start Date'**
  String get startDate;

  /// No description provided for @endDate.
  ///
  /// In en, this message translates to:
  /// **'End Date'**
  String get endDate;

  /// No description provided for @activateOffer.
  ///
  /// In en, this message translates to:
  /// **'Activate Offer'**
  String get activateOffer;

  /// No description provided for @deactivateOffer.
  ///
  /// In en, this message translates to:
  /// **'Deactivate Offer'**
  String get deactivateOffer;

  /// No description provided for @confirmDeleteOffer.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete this offer?'**
  String get confirmDeleteOffer;

  /// No description provided for @offerCreated.
  ///
  /// In en, this message translates to:
  /// **'Offer created successfully'**
  String get offerCreated;

  /// No description provided for @offerUpdated.
  ///
  /// In en, this message translates to:
  /// **'Offer updated successfully'**
  String get offerUpdated;

  /// No description provided for @offerDeleted.
  ///
  /// In en, this message translates to:
  /// **'Offer deleted successfully'**
  String get offerDeleted;

  /// No description provided for @noOffersYet.
  ///
  /// In en, this message translates to:
  /// **'No offers yet'**
  String get noOffersYet;

  /// No description provided for @noOffersMessage.
  ///
  /// In en, this message translates to:
  /// **'Create your first offer to attract customers'**
  String get noOffersMessage;

  /// No description provided for @searchOffers.
  ///
  /// In en, this message translates to:
  /// **'Search offers...'**
  String get searchOffers;

  /// No description provided for @orders.
  ///
  /// In en, this message translates to:
  /// **'Orders'**
  String get orders;

  /// No description provided for @accepted.
  ///
  /// In en, this message translates to:
  /// **'Accepted'**
  String get accepted;

  /// No description provided for @customer.
  ///
  /// In en, this message translates to:
  /// **'Customer'**
  String get customer;

  /// No description provided for @accept.
  ///
  /// In en, this message translates to:
  /// **'Accept'**
  String get accept;

  /// No description provided for @reject.
  ///
  /// In en, this message translates to:
  /// **'Reject'**
  String get reject;

  /// No description provided for @startPreparing.
  ///
  /// In en, this message translates to:
  /// **'Start preparing'**
  String get startPreparing;

  /// No description provided for @markReady.
  ///
  /// In en, this message translates to:
  /// **'Mark Ready'**
  String get markReady;

  /// No description provided for @editProduct.
  ///
  /// In en, this message translates to:
  /// **'Edit Product'**
  String get editProduct;

  /// No description provided for @addProduct.
  ///
  /// In en, this message translates to:
  /// **'Add Product'**
  String get addProduct;

  /// No description provided for @productPrice.
  ///
  /// In en, this message translates to:
  /// **'Price'**
  String get productPrice;

  /// No description provided for @comparePrice.
  ///
  /// In en, this message translates to:
  /// **'Old price (compare-at)'**
  String get comparePrice;

  /// No description provided for @productDescription.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get productDescription;

  /// No description provided for @productCategory.
  ///
  /// In en, this message translates to:
  /// **'Category'**
  String get productCategory;

  /// No description provided for @productStock.
  ///
  /// In en, this message translates to:
  /// **'Stock quantity'**
  String get productStock;

  /// No description provided for @productAvailable.
  ///
  /// In en, this message translates to:
  /// **'Available to customers'**
  String get productAvailable;

  /// No description provided for @productImageUrl.
  ///
  /// In en, this message translates to:
  /// **'Image URL (optional)'**
  String get productImageUrl;

  /// No description provided for @saveProduct.
  ///
  /// In en, this message translates to:
  /// **'Save Product'**
  String get saveProduct;

  /// No description provided for @productSaved.
  ///
  /// In en, this message translates to:
  /// **'Product saved'**
  String get productSaved;

  /// No description provided for @productSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Save failed, try again'**
  String get productSaveFailed;

  /// No description provided for @saveChanges.
  ///
  /// In en, this message translates to:
  /// **'Save Changes'**
  String get saveChanges;

  /// No description provided for @invalidImageUrl.
  ///
  /// In en, this message translates to:
  /// **'Invalid image URL'**
  String get invalidImageUrl;

  /// No description provided for @addProductImage.
  ///
  /// In en, this message translates to:
  /// **'Add product image'**
  String get addProductImage;

  /// No description provided for @productName.
  ///
  /// In en, this message translates to:
  /// **'Product Name'**
  String get productName;

  /// No description provided for @enterProductName.
  ///
  /// In en, this message translates to:
  /// **'Enter product name'**
  String get enterProductName;

  /// No description provided for @fieldRequired.
  ///
  /// In en, this message translates to:
  /// **'This field is required'**
  String get fieldRequired;

  /// No description provided for @description.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get description;

  /// No description provided for @enterDescription.
  ///
  /// In en, this message translates to:
  /// **'Enter description'**
  String get enterDescription;

  /// No description provided for @price.
  ///
  /// In en, this message translates to:
  /// **'Price'**
  String get price;

  /// No description provided for @invalidPrice.
  ///
  /// In en, this message translates to:
  /// **'Please enter a valid price'**
  String get invalidPrice;

  /// No description provided for @category.
  ///
  /// In en, this message translates to:
  /// **'Category'**
  String get category;

  /// No description provided for @enterCategory.
  ///
  /// In en, this message translates to:
  /// **'Enter category'**
  String get enterCategory;

  /// No description provided for @imageUrl.
  ///
  /// In en, this message translates to:
  /// **'Image URL'**
  String get imageUrl;

  /// No description provided for @available.
  ///
  /// In en, this message translates to:
  /// **'Available'**
  String get available;

  /// No description provided for @unavailable.
  ///
  /// In en, this message translates to:
  /// **'Unavailable'**
  String get unavailable;

  /// No description provided for @productAvailableHint.
  ///
  /// In en, this message translates to:
  /// **'Toggle product availability'**
  String get productAvailableHint;

  /// No description provided for @featuredProductHint.
  ///
  /// In en, this message translates to:
  /// **'Show this product on the home page'**
  String get featuredProductHint;

  /// No description provided for @productUpdated.
  ///
  /// In en, this message translates to:
  /// **'Product updated successfully'**
  String get productUpdated;

  /// No description provided for @productCreated.
  ///
  /// In en, this message translates to:
  /// **'Product created successfully'**
  String get productCreated;

  /// No description provided for @noProductsFound.
  ///
  /// In en, this message translates to:
  /// **'No products found'**
  String get noProductsFound;

  /// No description provided for @noResultsFound.
  ///
  /// In en, this message translates to:
  /// **'No results found'**
  String get noResultsFound;

  /// No description provided for @deleteProduct.
  ///
  /// In en, this message translates to:
  /// **'Delete Product'**
  String get deleteProduct;

  /// No description provided for @areYouSureYouWantToDelete.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete'**
  String get areYouSureYouWantToDelete;

  /// No description provided for @areYouSureYouWantToLogout.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to log out?'**
  String get areYouSureYouWantToLogout;

  /// No description provided for @productDeleted.
  ///
  /// In en, this message translates to:
  /// **'Product deleted'**
  String get productDeleted;

  /// No description provided for @reservationDetails.
  ///
  /// In en, this message translates to:
  /// **'Reservation Details'**
  String get reservationDetails;

  /// No description provided for @partyOf.
  ///
  /// In en, this message translates to:
  /// **'Party of {count}'**
  String partyOf(Object count);

  /// No description provided for @atTime.
  ///
  /// In en, this message translates to:
  /// **'at {time}'**
  String atTime(Object time);

  /// No description provided for @onDate.
  ///
  /// In en, this message translates to:
  /// **'on {date}'**
  String onDate(Object date);

  /// No description provided for @table.
  ///
  /// In en, this message translates to:
  /// **'Table {number}'**
  String table(Object number);

  /// No description provided for @seatInfo.
  ///
  /// In en, this message translates to:
  /// **'Seating info'**
  String get seatInfo;

  /// No description provided for @noItems.
  ///
  /// In en, this message translates to:
  /// **'No items'**
  String get noItems;

  /// No description provided for @addItem.
  ///
  /// In en, this message translates to:
  /// **'Add item'**
  String get addItem;

  /// No description provided for @removeItem.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get removeItem;

  /// No description provided for @maxQuantity.
  ///
  /// In en, this message translates to:
  /// **'Max {quantity}'**
  String maxQuantity(Object quantity);

  /// No description provided for @minQuantity.
  ///
  /// In en, this message translates to:
  /// **'Min {quantity}'**
  String minQuantity(Object quantity);

  /// No description provided for @monday.
  ///
  /// In en, this message translates to:
  /// **'Monday'**
  String get monday;

  /// No description provided for @tuesday.
  ///
  /// In en, this message translates to:
  /// **'Tuesday'**
  String get tuesday;

  /// No description provided for @wednesday.
  ///
  /// In en, this message translates to:
  /// **'Wednesday'**
  String get wednesday;

  /// No description provided for @thursday.
  ///
  /// In en, this message translates to:
  /// **'Thursday'**
  String get thursday;

  /// No description provided for @friday.
  ///
  /// In en, this message translates to:
  /// **'Friday'**
  String get friday;

  /// No description provided for @saturday.
  ///
  /// In en, this message translates to:
  /// **'Saturday'**
  String get saturday;

  /// No description provided for @sunday.
  ///
  /// In en, this message translates to:
  /// **'Sunday'**
  String get sunday;

  /// No description provided for @tryDifferentDate.
  ///
  /// In en, this message translates to:
  /// **'Try a different date or party size.'**
  String get tryDifferentDate;

  /// No description provided for @perGuest.
  ///
  /// In en, this message translates to:
  /// **'per guest'**
  String get perGuest;

  /// No description provided for @myFavorites.
  ///
  /// In en, this message translates to:
  /// **'My Favorites'**
  String get myFavorites;

  /// No description provided for @favoriteMerchants.
  ///
  /// In en, this message translates to:
  /// **'Merchants'**
  String get favoriteMerchants;

  /// No description provided for @favoriteProviders.
  ///
  /// In en, this message translates to:
  /// **'Merchants (services)'**
  String get favoriteProviders;

  /// No description provided for @favoriteProducts.
  ///
  /// In en, this message translates to:
  /// **'Products'**
  String get favoriteProducts;

  /// No description provided for @noFavorites.
  ///
  /// In en, this message translates to:
  /// **'No favorites yet'**
  String get noFavorites;

  /// No description provided for @noFavoritesMessage.
  ///
  /// In en, this message translates to:
  /// **'Tap the heart icon on any merchant or product to save it here.'**
  String get noFavoritesMessage;

  /// No description provided for @noFavoriteProvidersMessage.
  ///
  /// In en, this message translates to:
  /// **'Tap the heart on any merchant to save it here.'**
  String get noFavoriteProvidersMessage;

  /// No description provided for @noFavoriteMerchantsMessage.
  ///
  /// In en, this message translates to:
  /// **'Tap the heart on any store to save it here.'**
  String get noFavoriteMerchantsMessage;

  /// No description provided for @noFavoriteProductsMessage.
  ///
  /// In en, this message translates to:
  /// **'Tap the heart on any product to save it here.'**
  String get noFavoriteProductsMessage;

  /// No description provided for @addedToFavorites.
  ///
  /// In en, this message translates to:
  /// **'Added to favorites'**
  String get addedToFavorites;

  /// No description provided for @removedFromFavorites.
  ///
  /// In en, this message translates to:
  /// **'Removed from favorites'**
  String get removedFromFavorites;

  /// No description provided for @favoritesTab.
  ///
  /// In en, this message translates to:
  /// **'Favorites'**
  String get favoritesTab;

  /// No description provided for @noGalleryImages.
  ///
  /// In en, this message translates to:
  /// **'No gallery images available yet.'**
  String get noGalleryImages;

  /// No description provided for @addOns.
  ///
  /// In en, this message translates to:
  /// **'Add-ons'**
  String get addOns;

  /// No description provided for @orderCompletedTitle.
  ///
  /// In en, this message translates to:
  /// **'Order Placed!'**
  String get orderCompletedTitle;

  /// No description provided for @orderCompletedMessage.
  ///
  /// In en, this message translates to:
  /// **'Your order has been placed successfully. You can track it in real-time.'**
  String get orderCompletedMessage;

  /// No description provided for @estimatedArrivalTime.
  ///
  /// In en, this message translates to:
  /// **'Estimated arrival: {minutes} min'**
  String estimatedArrivalTime(Object minutes);

  /// No description provided for @glassCardLabel.
  ///
  /// In en, this message translates to:
  /// **'Glass Card'**
  String get glassCardLabel;

  /// No description provided for @skeletonLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading...'**
  String get skeletonLoading;

  /// No description provided for @menuCategories.
  ///
  /// In en, this message translates to:
  /// **'Categories'**
  String get menuCategories;

  /// No description provided for @popularFirst.
  ///
  /// In en, this message translates to:
  /// **'Popular First'**
  String get popularFirst;

  /// No description provided for @priceLowToHigh.
  ///
  /// In en, this message translates to:
  /// **'Price: Low to High'**
  String get priceLowToHigh;

  /// No description provided for @priceHighToLow.
  ///
  /// In en, this message translates to:
  /// **'Price: High to Low'**
  String get priceHighToLow;

  /// No description provided for @filterByCategory.
  ///
  /// In en, this message translates to:
  /// **'Filter by category'**
  String get filterByCategory;

  /// No description provided for @itemAddedToCartSuccess.
  ///
  /// In en, this message translates to:
  /// **'{name} added to cart'**
  String itemAddedToCartSuccess(Object name);

  /// No description provided for @viewFullMenuHint.
  ///
  /// In en, this message translates to:
  /// **'Browse the complete menu'**
  String get viewFullMenuHint;

  /// No description provided for @restaurantGallery.
  ///
  /// In en, this message translates to:
  /// **'Restaurant Gallery'**
  String get restaurantGallery;

  /// No description provided for @shareThisRestaurant.
  ///
  /// In en, this message translates to:
  /// **'Share this restaurant with friends'**
  String get shareThisRestaurant;

  /// No description provided for @reportIssue.
  ///
  /// In en, this message translates to:
  /// **'Report an Issue'**
  String get reportIssue;

  /// No description provided for @callRestaurant.
  ///
  /// In en, this message translates to:
  /// **'Call Restaurant'**
  String get callRestaurant;

  /// No description provided for @wallet.
  ///
  /// In en, this message translates to:
  /// **'Wallet'**
  String get wallet;

  /// No description provided for @availableBalance.
  ///
  /// In en, this message translates to:
  /// **'Available Balance'**
  String get availableBalance;

  /// No description provided for @topUp.
  ///
  /// In en, this message translates to:
  /// **'Top Up'**
  String get topUp;

  /// No description provided for @transactions.
  ///
  /// In en, this message translates to:
  /// **'Transactions'**
  String get transactions;

  /// No description provided for @recentTransactions.
  ///
  /// In en, this message translates to:
  /// **'Recent transactions'**
  String get recentTransactions;

  /// No description provided for @noTransactions.
  ///
  /// In en, this message translates to:
  /// **'No transactions yet'**
  String get noTransactions;

  /// No description provided for @topUpToGetStarted.
  ///
  /// In en, this message translates to:
  /// **'Top up your wallet to get started'**
  String get topUpToGetStarted;

  /// No description provided for @walletNoActivity.
  ///
  /// In en, this message translates to:
  /// **'Your wallet has no activity yet.'**
  String get walletNoActivity;

  /// No description provided for @selectAmount.
  ///
  /// In en, this message translates to:
  /// **'Select Amount'**
  String get selectAmount;

  /// No description provided for @bankTransfer.
  ///
  /// In en, this message translates to:
  /// **'Bank Transfer'**
  String get bankTransfer;

  /// No description provided for @confirmTopUp.
  ///
  /// In en, this message translates to:
  /// **'Confirm Top Up'**
  String get confirmTopUp;

  /// No description provided for @loginToViewWallet.
  ///
  /// In en, this message translates to:
  /// **'Please log in to view your wallet'**
  String get loginToViewWallet;

  /// Shown when a signed-out customer opens Favorites.
  ///
  /// In en, this message translates to:
  /// **'Please log in to view your favorites'**
  String get loginToViewFavorites;

  /// Shown when a signed-out customer opens My Reservations.
  ///
  /// In en, this message translates to:
  /// **'Please log in to view your reservations'**
  String get loginToViewReservations;

  /// Shown when a signed-out customer opens service bookings.
  ///
  /// In en, this message translates to:
  /// **'Please log in to view your service bookings'**
  String get loginToViewServiceBookings;

  /// Shown when a signed-out customer opens My Orders.
  ///
  /// In en, this message translates to:
  /// **'Please log in to view your orders'**
  String get loginToViewOrders;

  /// Shown when a signed-out customer opens saved addresses.
  ///
  /// In en, this message translates to:
  /// **'Please log in to view your saved addresses'**
  String get loginToViewAddresses;

  /// No description provided for @driverDashboard.
  ///
  /// In en, this message translates to:
  /// **'Dashboard'**
  String get driverDashboard;

  /// No description provided for @deliveryAccess.
  ///
  /// In en, this message translates to:
  /// **'Your Access'**
  String get deliveryAccess;

  /// No description provided for @deliveryAccessSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Delivery operational profile'**
  String get deliveryAccessSubtitle;

  /// No description provided for @accessManagedInAdmin.
  ///
  /// In en, this message translates to:
  /// **'Role and permission administration is managed in Delwaqty Admin.'**
  String get accessManagedInAdmin;

  /// No description provided for @ownerFullControl.
  ///
  /// In en, this message translates to:
  /// **'Owner - full Delivery operational control.'**
  String get ownerFullControl;

  /// No description provided for @accessRole.
  ///
  /// In en, this message translates to:
  /// **'Current role'**
  String get accessRole;

  /// No description provided for @accessStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get accessStatus;

  /// No description provided for @accessUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Access details are unavailable right now.'**
  String get accessUnavailable;

  /// No description provided for @online.
  ///
  /// In en, this message translates to:
  /// **'Online'**
  String get online;

  /// No description provided for @offline.
  ///
  /// In en, this message translates to:
  /// **'Offline'**
  String get offline;

  /// No description provided for @totalDeliveries.
  ///
  /// In en, this message translates to:
  /// **'Total Deliveries'**
  String get totalDeliveries;

  /// No description provided for @earnings.
  ///
  /// In en, this message translates to:
  /// **'Earnings'**
  String get earnings;

  /// No description provided for @vehicleInfo.
  ///
  /// In en, this message translates to:
  /// **'Vehicle Info'**
  String get vehicleInfo;

  /// No description provided for @availableDeliveries.
  ///
  /// In en, this message translates to:
  /// **'Available Deliveries'**
  String get availableDeliveries;

  /// No description provided for @todayRevenue.
  ///
  /// In en, this message translates to:
  /// **'Today\'s Revenue'**
  String get todayRevenue;

  /// No description provided for @pendingOrders.
  ///
  /// In en, this message translates to:
  /// **'Pending Orders'**
  String get pendingOrders;

  /// No description provided for @inProgress.
  ///
  /// In en, this message translates to:
  /// **'In Progress'**
  String get inProgress;

  /// No description provided for @fieldRequiredWithName.
  ///
  /// In en, this message translates to:
  /// **'{field} is required'**
  String fieldRequiredWithName(Object field);

  /// No description provided for @emailRequired.
  ///
  /// In en, this message translates to:
  /// **'Email is required'**
  String get emailRequired;

  /// No description provided for @emailInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid email address'**
  String get emailInvalid;

  /// No description provided for @phoneRequired.
  ///
  /// In en, this message translates to:
  /// **'Phone number is required'**
  String get phoneRequired;

  /// No description provided for @phoneInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid phone number'**
  String get phoneInvalid;

  /// No description provided for @passwordRequired.
  ///
  /// In en, this message translates to:
  /// **'Password is required'**
  String get passwordRequired;

  /// No description provided for @passwordTooShort.
  ///
  /// In en, this message translates to:
  /// **'Password must be at least 8 characters'**
  String get passwordTooShort;

  /// No description provided for @fieldMustBeAtLeast.
  ///
  /// In en, this message translates to:
  /// **'{field} must be at least {min} characters'**
  String fieldMustBeAtLeast(Object field, Object min);

  /// No description provided for @fieldMustBeAtMost.
  ///
  /// In en, this message translates to:
  /// **'{field} must be at most {max} characters'**
  String fieldMustBeAtMost(Object field, Object max);

  /// No description provided for @passwordsDoNotMatch.
  ///
  /// In en, this message translates to:
  /// **'Passwords do not match'**
  String get passwordsDoNotMatch;

  /// No description provided for @security.
  ///
  /// In en, this message translates to:
  /// **'Security'**
  String get security;

  /// No description provided for @privacy.
  ///
  /// In en, this message translates to:
  /// **'Privacy'**
  String get privacy;

  /// No description provided for @changePassword.
  ///
  /// In en, this message translates to:
  /// **'Change Password'**
  String get changePassword;

  /// No description provided for @loginActivity.
  ///
  /// In en, this message translates to:
  /// **'Login Activity'**
  String get loginActivity;

  /// No description provided for @dataPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Data & Privacy'**
  String get dataPrivacy;

  /// No description provided for @locationSharing.
  ///
  /// In en, this message translates to:
  /// **'Location Sharing'**
  String get locationSharing;

  /// No description provided for @notificationPreferences.
  ///
  /// In en, this message translates to:
  /// **'Notification Preferences'**
  String get notificationPreferences;

  /// No description provided for @sharePhoneWithCaptain.
  ///
  /// In en, this message translates to:
  /// **'Share my number with the captain'**
  String get sharePhoneWithCaptain;

  /// No description provided for @sharePhoneWithCaptainSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Off by default. Turn it on to show your number to the captain and the store while an order is on the way.'**
  String get sharePhoneWithCaptainSubtitle;

  /// No description provided for @phoneShareTitle.
  ///
  /// In en, this message translates to:
  /// **'Share your number with the captain?'**
  String get phoneShareTitle;

  /// No description provided for @phoneShareBody.
  ///
  /// In en, this message translates to:
  /// **'The captain can call you if they cannot find the address. We share it for this order only.'**
  String get phoneShareBody;

  /// No description provided for @phoneShareAction.
  ///
  /// In en, this message translates to:
  /// **'Share my number'**
  String get phoneShareAction;

  /// No description provided for @phoneShareNotNow.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get phoneShareNotNow;

  /// No description provided for @phoneShareDone.
  ///
  /// In en, this message translates to:
  /// **'Your number is shared with the captain for this order.'**
  String get phoneShareDone;

  /// No description provided for @captainSharePhoneSetting.
  ///
  /// In en, this message translates to:
  /// **'Share my number with the customer'**
  String get captainSharePhoneSetting;

  /// No description provided for @captainSharePhoneSettingSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Off by default. Turn it on to show your number to the customer while you are delivering.'**
  String get captainSharePhoneSettingSubtitle;

  /// No description provided for @captainPhoneShareTitle.
  ///
  /// In en, this message translates to:
  /// **'Share your number with the customer?'**
  String get captainPhoneShareTitle;

  /// No description provided for @captainPhoneShareBody.
  ///
  /// In en, this message translates to:
  /// **'They can call you if they cannot find the pickup. We share it for this order only.'**
  String get captainPhoneShareBody;

  /// No description provided for @captainPhoneShareDone.
  ///
  /// In en, this message translates to:
  /// **'Your number is shared with the customer for this order.'**
  String get captainPhoneShareDone;

  /// No description provided for @currentLocation.
  ///
  /// In en, this message translates to:
  /// **'Current Location'**
  String get currentLocation;

  /// No description provided for @whereTo.
  ///
  /// In en, this message translates to:
  /// **'Where to?'**
  String get whereTo;

  /// No description provided for @work.
  ///
  /// In en, this message translates to:
  /// **'Work'**
  String get work;

  /// No description provided for @economy.
  ///
  /// In en, this message translates to:
  /// **'Economy'**
  String get economy;

  /// No description provided for @comfort.
  ///
  /// In en, this message translates to:
  /// **'Comfort'**
  String get comfort;

  /// No description provided for @premium.
  ///
  /// In en, this message translates to:
  /// **'Premium'**
  String get premium;

  /// No description provided for @rateDriverPrompt.
  ///
  /// In en, this message translates to:
  /// **'How was your driver?'**
  String get rateDriverPrompt;

  /// No description provided for @addFeedback.
  ///
  /// In en, this message translates to:
  /// **'Add your feedback...'**
  String get addFeedback;

  /// No description provided for @submitRating.
  ///
  /// In en, this message translates to:
  /// **'Submit Rating'**
  String get submitRating;

  /// No description provided for @pickup.
  ///
  /// In en, this message translates to:
  /// **'Pickup'**
  String get pickup;

  /// No description provided for @dropoff.
  ///
  /// In en, this message translates to:
  /// **'Dropoff'**
  String get dropoff;

  /// No description provided for @distance.
  ///
  /// In en, this message translates to:
  /// **'Distance'**
  String get distance;

  /// No description provided for @time.
  ///
  /// In en, this message translates to:
  /// **'Time'**
  String get time;

  /// No description provided for @type.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get type;

  /// No description provided for @close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// No description provided for @driverArriving.
  ///
  /// In en, this message translates to:
  /// **'Driver is arriving'**
  String get driverArriving;

  /// No description provided for @arrived.
  ///
  /// In en, this message translates to:
  /// **'Arrived'**
  String get arrived;

  /// No description provided for @driverEnRoute.
  ///
  /// In en, this message translates to:
  /// **'Driver is en route'**
  String get driverEnRoute;

  /// No description provided for @cancelReasonWrongAddress.
  ///
  /// In en, this message translates to:
  /// **'Wrong address entered'**
  String get cancelReasonWrongAddress;

  /// No description provided for @cancelReasonChangedMind.
  ///
  /// In en, this message translates to:
  /// **'Changed my mind'**
  String get cancelReasonChangedMind;

  /// No description provided for @cancelReasonDriverDelay.
  ///
  /// In en, this message translates to:
  /// **'Driver is taking too long'**
  String get cancelReasonDriverDelay;

  /// No description provided for @cancelReasonOther.
  ///
  /// In en, this message translates to:
  /// **'Other reason'**
  String get cancelReasonOther;

  /// No description provided for @cheapest.
  ///
  /// In en, this message translates to:
  /// **'Cheapest'**
  String get cheapest;

  /// No description provided for @medium.
  ///
  /// In en, this message translates to:
  /// **'Medium-sized car'**
  String get medium;

  /// No description provided for @luxury.
  ///
  /// In en, this message translates to:
  /// **'Luxury car'**
  String get luxury;

  /// No description provided for @enterDestination.
  ///
  /// In en, this message translates to:
  /// **'Enter destination address'**
  String get enterDestination;

  /// No description provided for @savedPlace.
  ///
  /// In en, this message translates to:
  /// **'Saved place'**
  String get savedPlace;

  /// No description provided for @setDestination.
  ///
  /// In en, this message translates to:
  /// **'Set Destination'**
  String get setDestination;

  /// No description provided for @destination.
  ///
  /// In en, this message translates to:
  /// **'Destination'**
  String get destination;

  /// No description provided for @matched.
  ///
  /// In en, this message translates to:
  /// **'Driver Matched'**
  String get matched;

  /// No description provided for @pleaseLogIn.
  ///
  /// In en, this message translates to:
  /// **'Please log in'**
  String get pleaseLogIn;

  /// No description provided for @errorWithMessage.
  ///
  /// In en, this message translates to:
  /// **'Error: {message}'**
  String errorWithMessage(Object message);

  /// No description provided for @becomeADriver.
  ///
  /// In en, this message translates to:
  /// **'Become a Driver'**
  String get becomeADriver;

  /// No description provided for @joinFleetSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Join our fleet and start earning'**
  String get joinFleetSubtitle;

  /// No description provided for @registerNow.
  ///
  /// In en, this message translates to:
  /// **'Register Now'**
  String get registerNow;

  /// No description provided for @notSet.
  ///
  /// In en, this message translates to:
  /// **'Not set'**
  String get notSet;

  /// No description provided for @clear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get clear;

  /// No description provided for @dateOfBirth.
  ///
  /// In en, this message translates to:
  /// **'Date of birth'**
  String get dateOfBirth;

  /// No description provided for @dateOfBirthPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Your date of birth is private. It is only used to grant birthday rewards and is never shown to other users.'**
  String get dateOfBirthPrivacy;

  /// No description provided for @verificationRejectedTitle.
  ///
  /// In en, this message translates to:
  /// **'Verification rejected'**
  String get verificationRejectedTitle;

  /// No description provided for @verificationRejectedMessage.
  ///
  /// In en, this message translates to:
  /// **'Your registration documents were rejected. Please contact support for help or try registering again.'**
  String get verificationRejectedMessage;

  /// No description provided for @verificationRejectionReason.
  ///
  /// In en, this message translates to:
  /// **'Reason: {reason}'**
  String verificationRejectionReason(Object reason);

  /// No description provided for @verificationRejectReasonTitle.
  ///
  /// In en, this message translates to:
  /// **'Reason for rejection'**
  String get verificationRejectReasonTitle;

  /// No description provided for @verificationRejectReasonHint.
  ///
  /// In en, this message translates to:
  /// **'Required. This will be shown to the member.'**
  String get verificationRejectReasonHint;

  /// No description provided for @reapplyVerification.
  ///
  /// In en, this message translates to:
  /// **'Re-apply'**
  String get reapplyVerification;

  /// No description provided for @reapplyVerificationConfirmation.
  ///
  /// In en, this message translates to:
  /// **'Re-apply with new documents?'**
  String get reapplyVerificationConfirmation;

  /// No description provided for @reapplyVerificationSuccess.
  ///
  /// In en, this message translates to:
  /// **'Verification resubmitted for review'**
  String get reapplyVerificationSuccess;

  /// No description provided for @verificationReapplyFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to resubmit verification. Please try again.'**
  String get verificationReapplyFailed;

  /// No description provided for @noDeliveriesAvailable.
  ///
  /// In en, this message translates to:
  /// **'No deliveries available'**
  String get noDeliveriesAvailable;

  /// No description provided for @enterValidAmount.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid amount greater than zero'**
  String get enterValidAmount;

  /// No description provided for @topUpSuccessful.
  ///
  /// In en, this message translates to:
  /// **'Top-up successful'**
  String get topUpSuccessful;

  /// No description provided for @topUpFailed.
  ///
  /// In en, this message translates to:
  /// **'Top-up failed: {error}'**
  String topUpFailed(Object error);

  /// No description provided for @applePay.
  ///
  /// In en, this message translates to:
  /// **'Apple Pay'**
  String get applePay;

  /// No description provided for @noTrackingData.
  ///
  /// In en, this message translates to:
  /// **'No tracking data'**
  String get noTrackingData;

  /// No description provided for @trackingUpdatesHint.
  ///
  /// In en, this message translates to:
  /// **'Tracking updates will appear here.'**
  String get trackingUpdatesHint;

  /// No description provided for @user.
  ///
  /// In en, this message translates to:
  /// **'User'**
  String get user;

  /// No description provided for @justNow.
  ///
  /// In en, this message translates to:
  /// **'Just now'**
  String get justNow;

  /// No description provided for @currencySymbol.
  ///
  /// In en, this message translates to:
  /// **'EGP'**
  String get currencySymbol;

  /// No description provided for @amountWithCurrency.
  ///
  /// In en, this message translates to:
  /// **'{amount} {currency}'**
  String amountWithCurrency(Object amount, Object currency);

  /// No description provided for @goOnline.
  ///
  /// In en, this message translates to:
  /// **'Go Online'**
  String get goOnline;

  /// No description provided for @goOffline.
  ///
  /// In en, this message translates to:
  /// **'Go Offline'**
  String get goOffline;

  /// No description provided for @youAreOnline.
  ///
  /// In en, this message translates to:
  /// **'You are online'**
  String get youAreOnline;

  /// No description provided for @youAreOffline.
  ///
  /// In en, this message translates to:
  /// **'You are offline'**
  String get youAreOffline;

  /// No description provided for @arrivedAtPickup.
  ///
  /// In en, this message translates to:
  /// **'Arrived at pickup'**
  String get arrivedAtPickup;

  /// No description provided for @waitingForPassenger.
  ///
  /// In en, this message translates to:
  /// **'Waiting for customer'**
  String get waitingForPassenger;

  /// No description provided for @enterPickupOtp.
  ///
  /// In en, this message translates to:
  /// **'Enter pickup code'**
  String get enterPickupOtp;

  /// No description provided for @otpVerification.
  ///
  /// In en, this message translates to:
  /// **'Verification code'**
  String get otpVerification;

  /// No description provided for @invalidOtp.
  ///
  /// In en, this message translates to:
  /// **'Invalid code'**
  String get invalidOtp;

  /// No description provided for @todayEarnings.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get todayEarnings;

  /// No description provided for @weeklyEarnings.
  ///
  /// In en, this message translates to:
  /// **'This Week'**
  String get weeklyEarnings;

  /// No description provided for @monthlyEarnings.
  ///
  /// In en, this message translates to:
  /// **'This Month'**
  String get monthlyEarnings;

  /// No description provided for @withdraw.
  ///
  /// In en, this message translates to:
  /// **'Withdraw'**
  String get withdraw;

  /// No description provided for @withdrawRequest.
  ///
  /// In en, this message translates to:
  /// **'Withdraw Request'**
  String get withdrawRequest;

  /// No description provided for @bonuses.
  ///
  /// In en, this message translates to:
  /// **'Bonuses'**
  String get bonuses;

  /// No description provided for @driverDocuments.
  ///
  /// In en, this message translates to:
  /// **'Documents'**
  String get driverDocuments;

  /// No description provided for @drivingLicense.
  ///
  /// In en, this message translates to:
  /// **'Driving License'**
  String get drivingLicense;

  /// No description provided for @vehicleRegistration.
  ///
  /// In en, this message translates to:
  /// **'Vehicle Registration'**
  String get vehicleRegistration;

  /// No description provided for @identityDocument.
  ///
  /// In en, this message translates to:
  /// **'Identity Document'**
  String get identityDocument;

  /// No description provided for @uploadDocument.
  ///
  /// In en, this message translates to:
  /// **'Upload Document'**
  String get uploadDocument;

  /// No description provided for @verificationPending.
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get verificationPending;

  /// No description provided for @rejected.
  ///
  /// In en, this message translates to:
  /// **'Rejected'**
  String get rejected;

  /// No description provided for @deliveryHub.
  ///
  /// In en, this message translates to:
  /// **'Delivery Hub'**
  String get deliveryHub;

  /// No description provided for @vehicleManagement.
  ///
  /// In en, this message translates to:
  /// **'Vehicle Management'**
  String get vehicleManagement;

  /// No description provided for @addVehicle.
  ///
  /// In en, this message translates to:
  /// **'Add Vehicle'**
  String get addVehicle;

  /// No description provided for @vehicleModel.
  ///
  /// In en, this message translates to:
  /// **'Vehicle Model'**
  String get vehicleModel;

  /// No description provided for @vehiclePlateLabel.
  ///
  /// In en, this message translates to:
  /// **'Plate Number'**
  String get vehiclePlateLabel;

  /// No description provided for @vehicleColorLabel.
  ///
  /// In en, this message translates to:
  /// **'Color'**
  String get vehicleColorLabel;

  /// No description provided for @searchingForDriver.
  ///
  /// In en, this message translates to:
  /// **'Searching for a nearby driver...'**
  String get searchingForDriver;

  /// No description provided for @driverOnTheWay.
  ///
  /// In en, this message translates to:
  /// **'Driver is on the way'**
  String get driverOnTheWay;

  /// No description provided for @driverArrived.
  ///
  /// In en, this message translates to:
  /// **'Your driver has arrived'**
  String get driverArrived;

  /// No description provided for @distanceLabel.
  ///
  /// In en, this message translates to:
  /// **'Distance'**
  String get distanceLabel;

  /// No description provided for @minutesShort.
  ///
  /// In en, this message translates to:
  /// **'min'**
  String get minutesShort;

  /// No description provided for @kmShort.
  ///
  /// In en, this message translates to:
  /// **'km'**
  String get kmShort;

  /// No description provided for @savedPlaces.
  ///
  /// In en, this message translates to:
  /// **'Saved Places'**
  String get savedPlaces;

  /// No description provided for @addHome.
  ///
  /// In en, this message translates to:
  /// **'Add Home'**
  String get addHome;

  /// No description provided for @addWork.
  ///
  /// In en, this message translates to:
  /// **'Add Work'**
  String get addWork;

  /// No description provided for @homeAddress.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get homeAddress;

  /// No description provided for @workAddress.
  ///
  /// In en, this message translates to:
  /// **'Work'**
  String get workAddress;

  /// No description provided for @favoritePlaces.
  ///
  /// In en, this message translates to:
  /// **'Favorite Places'**
  String get favoritePlaces;

  /// No description provided for @searchDestination.
  ///
  /// In en, this message translates to:
  /// **'Where to?'**
  String get searchDestination;

  /// No description provided for @confirmPickup.
  ///
  /// In en, this message translates to:
  /// **'Confirm Pickup'**
  String get confirmPickup;

  /// No description provided for @promoCode.
  ///
  /// In en, this message translates to:
  /// **'Promo code'**
  String get promoCode;

  /// No description provided for @applyPromo.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get applyPromo;

  /// No description provided for @promoApplied.
  ///
  /// In en, this message translates to:
  /// **'Promo applied'**
  String get promoApplied;

  /// No description provided for @promoInvalid.
  ///
  /// In en, this message translates to:
  /// **'Invalid promo code'**
  String get promoInvalid;

  /// No description provided for @copyCode.
  ///
  /// In en, this message translates to:
  /// **'Copy code'**
  String get copyCode;

  /// No description provided for @codeCopied.
  ///
  /// In en, this message translates to:
  /// **'Code copied!'**
  String get codeCopied;

  /// No description provided for @dataExported.
  ///
  /// In en, this message translates to:
  /// **'Your data has been copied to the clipboard'**
  String get dataExported;

  /// No description provided for @cash.
  ///
  /// In en, this message translates to:
  /// **'Cash'**
  String get cash;

  /// No description provided for @card.
  ///
  /// In en, this message translates to:
  /// **'Card'**
  String get card;

  /// No description provided for @rateYourDriver.
  ///
  /// In en, this message translates to:
  /// **'Rate your driver'**
  String get rateYourDriver;

  /// No description provided for @complaint.
  ///
  /// In en, this message translates to:
  /// **'Complaint'**
  String get complaint;

  /// No description provided for @fileComplaint.
  ///
  /// In en, this message translates to:
  /// **'File a Complaint'**
  String get fileComplaint;

  /// No description provided for @support.
  ///
  /// In en, this message translates to:
  /// **'Support'**
  String get support;

  /// No description provided for @favoriteDrivers.
  ///
  /// In en, this message translates to:
  /// **'Favorite Drivers'**
  String get favoriteDrivers;

  /// No description provided for @daysAgo.
  ///
  /// In en, this message translates to:
  /// **'{count}d ago'**
  String daysAgo(Object count);

  /// No description provided for @hoursAgo.
  ///
  /// In en, this message translates to:
  /// **'{count}h ago'**
  String hoursAgo(Object count);

  /// No description provided for @minutesAgo.
  ///
  /// In en, this message translates to:
  /// **'{count}m ago'**
  String minutesAgo(Object count);

  /// No description provided for @weekdayMon.
  ///
  /// In en, this message translates to:
  /// **'Mon'**
  String get weekdayMon;

  /// No description provided for @weekdayTue.
  ///
  /// In en, this message translates to:
  /// **'Tue'**
  String get weekdayTue;

  /// No description provided for @weekdayWed.
  ///
  /// In en, this message translates to:
  /// **'Wed'**
  String get weekdayWed;

  /// No description provided for @weekdayThu.
  ///
  /// In en, this message translates to:
  /// **'Thu'**
  String get weekdayThu;

  /// No description provided for @weekdayFri.
  ///
  /// In en, this message translates to:
  /// **'Fri'**
  String get weekdayFri;

  /// No description provided for @weekdaySat.
  ///
  /// In en, this message translates to:
  /// **'Sat'**
  String get weekdaySat;

  /// No description provided for @weekdaySun.
  ///
  /// In en, this message translates to:
  /// **'Sun'**
  String get weekdaySun;

  /// No description provided for @comingSoon.
  ///
  /// In en, this message translates to:
  /// **'Coming soon'**
  String get comingSoon;

  /// No description provided for @builtWithLove.
  ///
  /// In en, this message translates to:
  /// **'Built with love by the Delwaqty team'**
  String get builtWithLove;

  /// No description provided for @dataCreditsTitle.
  ///
  /// In en, this message translates to:
  /// **'Data credits'**
  String get dataCreditsTitle;

  /// No description provided for @dataCreditsBody.
  ///
  /// In en, this message translates to:
  /// **'Boundaries and place names: OCHA COD-AB Egypt (CC BY-IGO)\nPlace names: GeoNames (CC BY 4.0) and OpenStreetMap contributors (ODbL)'**
  String get dataCreditsBody;

  /// No description provided for @pageNotFound.
  ///
  /// In en, this message translates to:
  /// **'Page not found'**
  String get pageNotFound;

  /// No description provided for @driverFound.
  ///
  /// In en, this message translates to:
  /// **'Driver found!'**
  String get driverFound;

  /// No description provided for @noDriversFound.
  ///
  /// In en, this message translates to:
  /// **'No drivers available nearby. Please try again shortly.'**
  String get noDriversFound;

  /// No description provided for @pickupCode.
  ///
  /// In en, this message translates to:
  /// **'Pickup code'**
  String get pickupCode;

  /// No description provided for @shareCodeWithDriver.
  ///
  /// In en, this message translates to:
  /// **'Share this code with your driver at pickup'**
  String get shareCodeWithDriver;

  /// No description provided for @luggage.
  ///
  /// In en, this message translates to:
  /// **'Luggage'**
  String get luggage;

  /// No description provided for @choosePayment.
  ///
  /// In en, this message translates to:
  /// **'Payment method'**
  String get choosePayment;

  /// No description provided for @promoRemoved.
  ///
  /// In en, this message translates to:
  /// **'Promo removed'**
  String get promoRemoved;

  /// No description provided for @confirmDestination.
  ///
  /// In en, this message translates to:
  /// **'Confirm destination'**
  String get confirmDestination;

  /// No description provided for @waitingForAcceptance.
  ///
  /// In en, this message translates to:
  /// **'Contacting nearby drivers...'**
  String get waitingForAcceptance;

  /// No description provided for @driversNearby.
  ///
  /// In en, this message translates to:
  /// **'{count} drivers nearby'**
  String driversNearby(Object count);

  /// No description provided for @yourDriver.
  ///
  /// In en, this message translates to:
  /// **'Your driver'**
  String get yourDriver;

  /// No description provided for @vehicleDetails.
  ///
  /// In en, this message translates to:
  /// **'Vehicle details'**
  String get vehicleDetails;

  /// No description provided for @arrivesInMinutes.
  ///
  /// In en, this message translates to:
  /// **'Arrives in {minutes} min'**
  String arrivesInMinutes(Object minutes);

  /// No description provided for @loadingMap.
  ///
  /// In en, this message translates to:
  /// **'Loading map...'**
  String get loadingMap;

  /// No description provided for @seatsAndBags.
  ///
  /// In en, this message translates to:
  /// **'{seats} seats, {bags} bags'**
  String seatsAndBags(Object bags, Object seats);

  /// No description provided for @seatsOnly.
  ///
  /// In en, this message translates to:
  /// **'{seats} seats'**
  String seatsOnly(Object seats);

  /// No description provided for @documents.
  ///
  /// In en, this message translates to:
  /// **'Documents'**
  String get documents;

  /// No description provided for @performance.
  ///
  /// In en, this message translates to:
  /// **'Performance'**
  String get performance;

  /// No description provided for @ratings.
  ///
  /// In en, this message translates to:
  /// **'Ratings'**
  String get ratings;

  /// No description provided for @navigate.
  ///
  /// In en, this message translates to:
  /// **'Navigate'**
  String get navigate;

  /// No description provided for @arrive.
  ///
  /// In en, this message translates to:
  /// **'Arrive'**
  String get arrive;

  /// No description provided for @incomingRequest.
  ///
  /// In en, this message translates to:
  /// **'Incoming ride request'**
  String get incomingRequest;

  /// No description provided for @estimatedEarnings.
  ///
  /// In en, this message translates to:
  /// **'Estimated earnings'**
  String get estimatedEarnings;

  /// No description provided for @acceptanceRate.
  ///
  /// In en, this message translates to:
  /// **'Acceptance rate'**
  String get acceptanceRate;

  /// No description provided for @pendingWithdrawals.
  ///
  /// In en, this message translates to:
  /// **'Pending withdrawals'**
  String get pendingWithdrawals;

  /// No description provided for @withdrawFunds.
  ///
  /// In en, this message translates to:
  /// **'Withdraw funds'**
  String get withdrawFunds;

  /// No description provided for @requestWithdrawal.
  ///
  /// In en, this message translates to:
  /// **'Request withdrawal'**
  String get requestWithdrawal;

  /// No description provided for @withdrawalRequested.
  ///
  /// In en, this message translates to:
  /// **'Withdrawal requested'**
  String get withdrawalRequested;

  /// No description provided for @earningsCredited.
  ///
  /// In en, this message translates to:
  /// **'Earnings credited'**
  String get earningsCredited;

  /// No description provided for @waitingForRides.
  ///
  /// In en, this message translates to:
  /// **'Waiting for delivery requests'**
  String get waitingForRides;

  /// No description provided for @goOnlineToReceive.
  ///
  /// In en, this message translates to:
  /// **'Go online to receive ride requests'**
  String get goOnlineToReceive;

  /// No description provided for @arrivingAtPickup.
  ///
  /// In en, this message translates to:
  /// **'Head to pickup'**
  String get arrivingAtPickup;

  /// No description provided for @enterOtpToStart.
  ///
  /// In en, this message translates to:
  /// **'Enter the customer\'s code to start the delivery'**
  String get enterOtpToStart;

  /// No description provided for @confirmArrival.
  ///
  /// In en, this message translates to:
  /// **'I have arrived'**
  String get confirmArrival;

  /// No description provided for @away.
  ///
  /// In en, this message translates to:
  /// **'away'**
  String get away;

  /// No description provided for @plateNumber.
  ///
  /// In en, this message translates to:
  /// **'Plate number'**
  String get plateNumber;

  /// No description provided for @vehicleMake.
  ///
  /// In en, this message translates to:
  /// **'Make'**
  String get vehicleMake;

  /// No description provided for @phoneNumber.
  ///
  /// In en, this message translates to:
  /// **'Phone number'**
  String get phoneNumber;

  /// No description provided for @seats.
  ///
  /// In en, this message translates to:
  /// **'Seats'**
  String get seats;

  /// No description provided for @withdrawalMethod.
  ///
  /// In en, this message translates to:
  /// **'Withdrawal method'**
  String get withdrawalMethod;

  /// No description provided for @minimumFareNotMet.
  ///
  /// In en, this message translates to:
  /// **'Minimum delivery amount not met'**
  String get minimumFareNotMet;

  /// No description provided for @amountExceedsBalance.
  ///
  /// In en, this message translates to:
  /// **'Amount exceeds balance'**
  String get amountExceedsBalance;

  /// No description provided for @enterAmount.
  ///
  /// In en, this message translates to:
  /// **'Enter amount'**
  String get enterAmount;

  /// No description provided for @earningsHistory.
  ///
  /// In en, this message translates to:
  /// **'Earnings history'**
  String get earningsHistory;

  /// No description provided for @trip.
  ///
  /// In en, this message translates to:
  /// **'Trip'**
  String get trip;

  /// No description provided for @bonus.
  ///
  /// In en, this message translates to:
  /// **'Bonus'**
  String get bonus;

  /// No description provided for @withdrawalType.
  ///
  /// In en, this message translates to:
  /// **'Withdrawal'**
  String get withdrawalType;

  /// No description provided for @adjustment.
  ///
  /// In en, this message translates to:
  /// **'Adjustment'**
  String get adjustment;

  /// No description provided for @driverBusy.
  ///
  /// In en, this message translates to:
  /// **'You already have an active trip'**
  String get driverBusy;

  /// No description provided for @done.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get done;

  /// No description provided for @recentSearches.
  ///
  /// In en, this message translates to:
  /// **'Recent'**
  String get recentSearches;

  /// No description provided for @favorites.
  ///
  /// In en, this message translates to:
  /// **'Favorites'**
  String get favorites;

  /// No description provided for @airport.
  ///
  /// In en, this message translates to:
  /// **'Airport'**
  String get airport;

  /// No description provided for @hospital.
  ///
  /// In en, this message translates to:
  /// **'Hospital'**
  String get hospital;

  /// No description provided for @shopping.
  ///
  /// In en, this message translates to:
  /// **'Shopping'**
  String get shopping;

  /// No description provided for @more.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get more;

  /// No description provided for @searchResults.
  ///
  /// In en, this message translates to:
  /// **'Results'**
  String get searchResults;

  /// No description provided for @searchOnMap.
  ///
  /// In en, this message translates to:
  /// **'Set on map'**
  String get searchOnMap;

  /// No description provided for @chooseOnMap.
  ///
  /// In en, this message translates to:
  /// **'Choose on map'**
  String get chooseOnMap;

  /// No description provided for @saveThisPlace.
  ///
  /// In en, this message translates to:
  /// **'Save this place'**
  String get saveThisPlace;

  /// No description provided for @clearAll.
  ///
  /// In en, this message translates to:
  /// **'Clear all'**
  String get clearAll;

  /// No description provided for @networkError.
  ///
  /// In en, this message translates to:
  /// **'Network error. Check your connection.'**
  String get networkError;

  /// No description provided for @replySent.
  ///
  /// In en, this message translates to:
  /// **'Reply sent'**
  String get replySent;

  /// No description provided for @updatedSuccessfully.
  ///
  /// In en, this message translates to:
  /// **'Updated successfully'**
  String get updatedSuccessfully;

  /// No description provided for @tryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get tryAgain;

  /// No description provided for @addFavorite.
  ///
  /// In en, this message translates to:
  /// **'Add favorite'**
  String get addFavorite;

  /// No description provided for @removeFavorite.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get removeFavorite;

  /// No description provided for @placeSaved.
  ///
  /// In en, this message translates to:
  /// **'Place saved'**
  String get placeSaved;

  /// No description provided for @locationServicesOff.
  ///
  /// In en, this message translates to:
  /// **'Location services are off'**
  String get locationServicesOff;

  /// No description provided for @rateLimitReached.
  ///
  /// In en, this message translates to:
  /// **'Too many requests, please wait a moment'**
  String get rateLimitReached;

  /// No description provided for @confirmLocation.
  ///
  /// In en, this message translates to:
  /// **'Confirm location'**
  String get confirmLocation;

  /// No description provided for @setOnMap.
  ///
  /// In en, this message translates to:
  /// **'Set on map'**
  String get setOnMap;

  /// No description provided for @searchPlaceholderCity.
  ///
  /// In en, this message translates to:
  /// **'Search for a place or address'**
  String get searchPlaceholderCity;

  /// No description provided for @onboardingCompleted.
  ///
  /// In en, this message translates to:
  /// **'Onboarding completed'**
  String get onboardingCompleted;

  /// No description provided for @onboardingTitle.
  ///
  /// In en, this message translates to:
  /// **'Delivery Registration'**
  String get onboardingTitle;

  /// No description provided for @personalInfo.
  ///
  /// In en, this message translates to:
  /// **'Personal Information'**
  String get personalInfo;

  /// No description provided for @nationalId.
  ///
  /// In en, this message translates to:
  /// **'National ID Number'**
  String get nationalId;

  /// No description provided for @profilePhoto.
  ///
  /// In en, this message translates to:
  /// **'Profile Photo'**
  String get profilePhoto;

  /// No description provided for @uploadPhoto.
  ///
  /// In en, this message translates to:
  /// **'Upload Photo'**
  String get uploadPhoto;

  /// No description provided for @uploadDrivingLicense.
  ///
  /// In en, this message translates to:
  /// **'Upload Driving License'**
  String get uploadDrivingLicense;

  /// No description provided for @uploadVehicleRegistration.
  ///
  /// In en, this message translates to:
  /// **'Upload Vehicle Registration'**
  String get uploadVehicleRegistration;

  /// No description provided for @insurance.
  ///
  /// In en, this message translates to:
  /// **'Insurance'**
  String get insurance;

  /// No description provided for @uploadInsurance.
  ///
  /// In en, this message translates to:
  /// **'Upload Insurance Document'**
  String get uploadInsurance;

  /// No description provided for @vehicleCategory.
  ///
  /// In en, this message translates to:
  /// **'Vehicle Category'**
  String get vehicleCategory;

  /// No description provided for @vehicleTukTuk.
  ///
  /// In en, this message translates to:
  /// **'Tuk Tuk'**
  String get vehicleTukTuk;

  /// No description provided for @vehicleTricycle.
  ///
  /// In en, this message translates to:
  /// **'Tricycle'**
  String get vehicleTricycle;

  /// No description provided for @vehicleMotorcycle.
  ///
  /// In en, this message translates to:
  /// **'Motorcycle'**
  String get vehicleMotorcycle;

  /// No description provided for @vehicleScooter.
  ///
  /// In en, this message translates to:
  /// **'Scooter'**
  String get vehicleScooter;

  /// No description provided for @vehicleElectricScooter.
  ///
  /// In en, this message translates to:
  /// **'Electric Scooter'**
  String get vehicleElectricScooter;

  /// No description provided for @vehicleMiniScooter.
  ///
  /// In en, this message translates to:
  /// **'Mini Scooter'**
  String get vehicleMiniScooter;

  /// No description provided for @vehicleBicycle.
  ///
  /// In en, this message translates to:
  /// **'Bicycle'**
  String get vehicleBicycle;

  /// No description provided for @vehicleCar.
  ///
  /// In en, this message translates to:
  /// **'Car'**
  String get vehicleCar;

  /// No description provided for @vehicleVan.
  ///
  /// In en, this message translates to:
  /// **'Van'**
  String get vehicleVan;

  /// No description provided for @vehiclePickup.
  ///
  /// In en, this message translates to:
  /// **'Pickup'**
  String get vehiclePickup;

  /// No description provided for @vehicleLightTransport.
  ///
  /// In en, this message translates to:
  /// **'Light Transport'**
  String get vehicleLightTransport;

  /// No description provided for @vehicleYear.
  ///
  /// In en, this message translates to:
  /// **'Vehicle Year'**
  String get vehicleYear;

  /// No description provided for @vehicleColor.
  ///
  /// In en, this message translates to:
  /// **'Vehicle Color'**
  String get vehicleColor;

  /// No description provided for @next.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get next;

  /// No description provided for @previous.
  ///
  /// In en, this message translates to:
  /// **'Previous'**
  String get previous;

  /// No description provided for @submitRegistration.
  ///
  /// In en, this message translates to:
  /// **'Submit Registration'**
  String get submitRegistration;

  /// No description provided for @registrationSubmitted.
  ///
  /// In en, this message translates to:
  /// **'Registration submitted successfully'**
  String get registrationSubmitted;

  /// No description provided for @registrationPendingApproval.
  ///
  /// In en, this message translates to:
  /// **'Your registration is pending admin approval'**
  String get registrationPendingApproval;

  /// No description provided for @editVehicle.
  ///
  /// In en, this message translates to:
  /// **'Edit Vehicle'**
  String get editVehicle;

  /// No description provided for @vehicleActive.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get vehicleActive;

  /// No description provided for @vehicleInactive.
  ///
  /// In en, this message translates to:
  /// **'Inactive'**
  String get vehicleInactive;

  /// No description provided for @vehicleVerified.
  ///
  /// In en, this message translates to:
  /// **'Verified'**
  String get vehicleVerified;

  /// No description provided for @vehicleNotVerified.
  ///
  /// In en, this message translates to:
  /// **'Not Verified'**
  String get vehicleNotVerified;

  /// No description provided for @noVehicles.
  ///
  /// In en, this message translates to:
  /// **'No vehicles registered yet'**
  String get noVehicles;

  /// No description provided for @documentManagement.
  ///
  /// In en, this message translates to:
  /// **'Document Management'**
  String get documentManagement;

  /// No description provided for @vehiclePhoto.
  ///
  /// In en, this message translates to:
  /// **'Vehicle Photo'**
  String get vehiclePhoto;

  /// No description provided for @documentPending.
  ///
  /// In en, this message translates to:
  /// **'Pending Review'**
  String get documentPending;

  /// No description provided for @documentVerified.
  ///
  /// In en, this message translates to:
  /// **'Verified'**
  String get documentVerified;

  /// No description provided for @documentRejected.
  ///
  /// In en, this message translates to:
  /// **'Rejected'**
  String get documentRejected;

  /// No description provided for @noDocuments.
  ///
  /// In en, this message translates to:
  /// **'No documents uploaded yet'**
  String get noDocuments;

  /// No description provided for @replaceDocument.
  ///
  /// In en, this message translates to:
  /// **'Replace Document'**
  String get replaceDocument;

  /// No description provided for @expiresOn.
  ///
  /// In en, this message translates to:
  /// **'Expires on'**
  String get expiresOn;

  /// No description provided for @rejectionReason.
  ///
  /// In en, this message translates to:
  /// **'Rejection reason'**
  String get rejectionReason;

  /// No description provided for @walletBreakdown.
  ///
  /// In en, this message translates to:
  /// **'Wallet Breakdown'**
  String get walletBreakdown;

  /// No description provided for @bonusBalance.
  ///
  /// In en, this message translates to:
  /// **'Bonuses'**
  String get bonusBalance;

  /// No description provided for @incentiveBalance.
  ///
  /// In en, this message translates to:
  /// **'Incentives'**
  String get incentiveBalance;

  /// No description provided for @totalWithdrawn.
  ///
  /// In en, this message translates to:
  /// **'Total Withdrawn'**
  String get totalWithdrawn;

  /// No description provided for @cancellationRate.
  ///
  /// In en, this message translates to:
  /// **'Cancellation Rate'**
  String get cancellationRate;

  /// No description provided for @stepOf.
  ///
  /// In en, this message translates to:
  /// **'Step {current} of {total}'**
  String stepOf(Object current, Object total);

  /// No description provided for @tapToUpload.
  ///
  /// In en, this message translates to:
  /// **'Tap to upload'**
  String get tapToUpload;

  /// No description provided for @uploadComingSoon.
  ///
  /// In en, this message translates to:
  /// **'Upload functionality will be available soon'**
  String get uploadComingSoon;

  /// No description provided for @tawsila.
  ///
  /// In en, this message translates to:
  /// **'Ride'**
  String get tawsila;

  /// No description provided for @tawsilaDesc.
  ///
  /// In en, this message translates to:
  /// **'Book your ride anytime'**
  String get tawsilaDesc;

  /// No description provided for @directDelivery.
  ///
  /// In en, this message translates to:
  /// **'Direct Delivery'**
  String get directDelivery;

  /// No description provided for @whereToDeliver.
  ///
  /// In en, this message translates to:
  /// **'Where to deliver?'**
  String get whereToDeliver;

  /// No description provided for @pickupFrom.
  ///
  /// In en, this message translates to:
  /// **'Pick up from?'**
  String get pickupFrom;

  /// No description provided for @describeYourOrder.
  ///
  /// In en, this message translates to:
  /// **'Describe your order'**
  String get describeYourOrder;

  /// No description provided for @requestDelivery.
  ///
  /// In en, this message translates to:
  /// **'Request Delivery'**
  String get requestDelivery;

  /// No description provided for @superAdmin.
  ///
  /// In en, this message translates to:
  /// **'SuperAdmin'**
  String get superAdmin;

  /// No description provided for @deliverTo.
  ///
  /// In en, this message translates to:
  /// **'Deliver to'**
  String get deliverTo;

  /// No description provided for @setMyLocation.
  ///
  /// In en, this message translates to:
  /// **'Set my location'**
  String get setMyLocation;

  /// No description provided for @placeDescription.
  ///
  /// In en, this message translates to:
  /// **'Describe the location or landmark'**
  String get placeDescription;

  /// No description provided for @placeDescriptionHint.
  ///
  /// In en, this message translates to:
  /// **'Example: Next to the supermarket, building 5, apartment 3'**
  String get placeDescriptionHint;

  /// No description provided for @customerPhone.
  ///
  /// In en, this message translates to:
  /// **'Phone number'**
  String get customerPhone;

  /// No description provided for @customerPhoneHint.
  ///
  /// In en, this message translates to:
  /// **'Your phone number for the driver'**
  String get customerPhoneHint;

  /// No description provided for @saveNumber.
  ///
  /// In en, this message translates to:
  /// **'Save number'**
  String get saveNumber;

  /// No description provided for @numberSaved.
  ///
  /// In en, this message translates to:
  /// **'Phone number saved'**
  String get numberSaved;

  /// No description provided for @shoppingList.
  ///
  /// In en, this message translates to:
  /// **'Shopping List'**
  String get shoppingList;

  /// No description provided for @itemName.
  ///
  /// In en, this message translates to:
  /// **'Item name'**
  String get itemName;

  /// No description provided for @itemPrice.
  ///
  /// In en, this message translates to:
  /// **'Estimated price'**
  String get itemPrice;

  /// No description provided for @itemQuantity.
  ///
  /// In en, this message translates to:
  /// **'Quantity'**
  String get itemQuantity;

  /// No description provided for @approvePurchase.
  ///
  /// In en, this message translates to:
  /// **'Approve Purchase'**
  String get approvePurchase;

  /// No description provided for @rejectPurchase.
  ///
  /// In en, this message translates to:
  /// **'Reject'**
  String get rejectPurchase;

  /// No description provided for @totalCost.
  ///
  /// In en, this message translates to:
  /// **'Total Cost'**
  String get totalCost;

  /// No description provided for @serviceFee.
  ///
  /// In en, this message translates to:
  /// **'Service Fee'**
  String get serviceFee;

  /// No description provided for @grandTotal.
  ///
  /// In en, this message translates to:
  /// **'Grand Total'**
  String get grandTotal;

  /// No description provided for @invoice.
  ///
  /// In en, this message translates to:
  /// **'Invoice'**
  String get invoice;

  /// No description provided for @invoiceDetails.
  ///
  /// In en, this message translates to:
  /// **'Invoice Details'**
  String get invoiceDetails;

  /// No description provided for @previousOrders.
  ///
  /// In en, this message translates to:
  /// **'My Previous Orders'**
  String get previousOrders;

  /// No description provided for @noPreviousOrders.
  ///
  /// In en, this message translates to:
  /// **'No previous orders yet'**
  String get noPreviousOrders;

  /// No description provided for @priceListReceived.
  ///
  /// In en, this message translates to:
  /// **'Price list received'**
  String get priceListReceived;

  /// No description provided for @priceListDescription.
  ///
  /// In en, this message translates to:
  /// **'Please review the costs and approve'**
  String get priceListDescription;

  /// No description provided for @orderItems.
  ///
  /// In en, this message translates to:
  /// **'Order Items'**
  String get orderItems;

  /// No description provided for @priceBreakdown.
  ///
  /// In en, this message translates to:
  /// **'Price Breakdown'**
  String get priceBreakdown;

  /// No description provided for @deliveryCostLabel.
  ///
  /// In en, this message translates to:
  /// **'Delivery'**
  String get deliveryCostLabel;

  /// No description provided for @serviceFeeLabel.
  ///
  /// In en, this message translates to:
  /// **'Service'**
  String get serviceFeeLabel;

  /// No description provided for @errorLoadingData.
  ///
  /// In en, this message translates to:
  /// **'Error loading data'**
  String get errorLoadingData;

  /// No description provided for @family.
  ///
  /// In en, this message translates to:
  /// **'Family'**
  String get family;

  /// No description provided for @friend.
  ///
  /// In en, this message translates to:
  /// **'Friend'**
  String get friend;

  /// No description provided for @colleague.
  ///
  /// In en, this message translates to:
  /// **'Colleague'**
  String get colleague;

  /// No description provided for @other.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get other;

  /// No description provided for @call.
  ///
  /// In en, this message translates to:
  /// **'Call'**
  String get call;

  /// No description provided for @pushNotification.
  ///
  /// In en, this message translates to:
  /// **'Push'**
  String get pushNotification;

  /// No description provided for @both.
  ///
  /// In en, this message translates to:
  /// **'Both'**
  String get both;

  /// No description provided for @deleteContact.
  ///
  /// In en, this message translates to:
  /// **'Delete Contact'**
  String get deleteContact;

  /// No description provided for @deleteContactConfirmation.
  ///
  /// In en, this message translates to:
  /// **'Delete {name} from your trusted contacts?'**
  String deleteContactConfirmation(Object name);

  /// No description provided for @editContact.
  ///
  /// In en, this message translates to:
  /// **'Edit Contact'**
  String get editContact;

  /// No description provided for @name.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get name;

  /// No description provided for @emailOptional.
  ///
  /// In en, this message translates to:
  /// **'Email (optional)'**
  String get emailOptional;

  /// No description provided for @relationship.
  ///
  /// In en, this message translates to:
  /// **'Relationship'**
  String get relationship;

  /// No description provided for @notificationMethod.
  ///
  /// In en, this message translates to:
  /// **'Notification method'**
  String get notificationMethod;

  /// No description provided for @notificationsDisabled.
  ///
  /// In en, this message translates to:
  /// **'Disabled'**
  String get notificationsDisabled;

  /// No description provided for @editLabel.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get editLabel;

  /// No description provided for @saveLabel.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get saveLabel;

  /// No description provided for @deleteLabel.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get deleteLabel;

  /// No description provided for @unitKg.
  ///
  /// In en, this message translates to:
  /// **'Kg'**
  String get unitKg;

  /// No description provided for @unitPiece.
  ///
  /// In en, this message translates to:
  /// **'Piece'**
  String get unitPiece;

  /// No description provided for @unitNone.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get unitNone;

  /// No description provided for @pieceUnitBox.
  ///
  /// In en, this message translates to:
  /// **'Box'**
  String get pieceUnitBox;

  /// No description provided for @pieceUnitCarton.
  ///
  /// In en, this message translates to:
  /// **'Carton'**
  String get pieceUnitCarton;

  /// No description provided for @pieceUnitLiter.
  ///
  /// In en, this message translates to:
  /// **'Liter'**
  String get pieceUnitLiter;

  /// No description provided for @selectUnit.
  ///
  /// In en, this message translates to:
  /// **'Unit'**
  String get selectUnit;

  /// No description provided for @weightNone.
  ///
  /// In en, this message translates to:
  /// **'No fraction'**
  String get weightNone;

  /// No description provided for @weightQuarter.
  ///
  /// In en, this message translates to:
  /// **'Quarter kg'**
  String get weightQuarter;

  /// No description provided for @weightHalf.
  ///
  /// In en, this message translates to:
  /// **'Half kg'**
  String get weightHalf;

  /// No description provided for @weightThird.
  ///
  /// In en, this message translates to:
  /// **'Third kg'**
  String get weightThird;

  /// No description provided for @weightThreeQuarters.
  ///
  /// In en, this message translates to:
  /// **'Three-quarters kg'**
  String get weightThreeQuarters;

  /// No description provided for @weightEighth.
  ///
  /// In en, this message translates to:
  /// **'Eighth kg'**
  String get weightEighth;

  /// No description provided for @weightFifth.
  ///
  /// In en, this message translates to:
  /// **'Fifth kg'**
  String get weightFifth;

  /// No description provided for @weightBundle.
  ///
  /// In en, this message translates to:
  /// **'Bundle'**
  String get weightBundle;

  /// No description provided for @gettingLocation.
  ///
  /// In en, this message translates to:
  /// **'Getting location...'**
  String get gettingLocation;

  /// No description provided for @locationError.
  ///
  /// In en, this message translates to:
  /// **'Could not get your location'**
  String get locationError;

  /// No description provided for @accuracyInsufficient.
  ///
  /// In en, this message translates to:
  /// **'Current accuracy is insufficient (1 m required). Move near a window or go to an open area and try again.'**
  String get accuracyInsufficient;

  /// No description provided for @improvingAccuracy.
  ///
  /// In en, this message translates to:
  /// **'Improving location accuracy...'**
  String get improvingAccuracy;

  /// No description provided for @retryLocation.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retryLocation;

  /// No description provided for @retryNow.
  ///
  /// In en, this message translates to:
  /// **'Retry now'**
  String get retryNow;

  /// No description provided for @trackingNotFound.
  ///
  /// In en, this message translates to:
  /// **'Delivery not found. It may have been cancelled or hidden.'**
  String get trackingNotFound;

  /// No description provided for @trackingLoadTimeout.
  ///
  /// In en, this message translates to:
  /// **'Still loading the delivery. Check your connection and try again.'**
  String get trackingLoadTimeout;

  /// No description provided for @yesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get yesterday;

  /// No description provided for @arabicLanguageName.
  ///
  /// In en, this message translates to:
  /// **'العربية'**
  String get arabicLanguageName;

  /// No description provided for @englishLanguageName.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get englishLanguageName;

  /// No description provided for @arabicAbbreviation.
  ///
  /// In en, this message translates to:
  /// **'عربي'**
  String get arabicAbbreviation;

  /// No description provided for @englishAbbreviation.
  ///
  /// In en, this message translates to:
  /// **'EN'**
  String get englishAbbreviation;

  /// No description provided for @aboutDescription.
  ///
  /// In en, this message translates to:
  /// **'Delwaqty is your all-in-one services and delivery platform. We connect you with the best restaurants and stores in your area for fast and reliable service.'**
  String get aboutDescription;

  /// No description provided for @supportEmailAddress.
  ///
  /// In en, this message translates to:
  /// **'support@delwaqty.com'**
  String get supportEmailAddress;

  /// No description provided for @driverManagement.
  ///
  /// In en, this message translates to:
  /// **'Delivery Management'**
  String get driverManagement;

  /// No description provided for @active.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get active;

  /// No description provided for @accountDeactivated.
  ///
  /// In en, this message translates to:
  /// **'Deactivated'**
  String get accountDeactivated;

  /// No description provided for @searchDrivers.
  ///
  /// In en, this message translates to:
  /// **'Search by name or phone...'**
  String get searchDrivers;

  /// No description provided for @noAdminDriversFound.
  ///
  /// In en, this message translates to:
  /// **'No drivers found'**
  String get noAdminDriversFound;

  /// No description provided for @noDriversMatch.
  ///
  /// In en, this message translates to:
  /// **'No drivers match your search criteria.'**
  String get noDriversMatch;

  /// No description provided for @suspended.
  ///
  /// In en, this message translates to:
  /// **'Suspended'**
  String get suspended;

  /// No description provided for @tripsLabel.
  ///
  /// In en, this message translates to:
  /// **'trips'**
  String get tripsLabel;

  /// No description provided for @plateLabel.
  ///
  /// In en, this message translates to:
  /// **'Plate:'**
  String get plateLabel;

  /// No description provided for @searching.
  ///
  /// In en, this message translates to:
  /// **'Searching'**
  String get searching;

  /// No description provided for @completed.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get completed;

  /// No description provided for @seated.
  ///
  /// In en, this message translates to:
  /// **'Seated'**
  String get seated;

  /// No description provided for @assigned.
  ///
  /// In en, this message translates to:
  /// **'Assigned'**
  String get assigned;

  /// No description provided for @deliveryManagement.
  ///
  /// In en, this message translates to:
  /// **'Delivery Management'**
  String get deliveryManagement;

  /// No description provided for @food.
  ///
  /// In en, this message translates to:
  /// **'Food'**
  String get food;

  /// No description provided for @parcel.
  ///
  /// In en, this message translates to:
  /// **'Parcel'**
  String get parcel;

  /// No description provided for @package.
  ///
  /// In en, this message translates to:
  /// **'Package'**
  String get package;

  /// No description provided for @noDeliveriesFound.
  ///
  /// In en, this message translates to:
  /// **'No deliveries found'**
  String get noDeliveriesFound;

  /// No description provided for @noDeliveriesCreated.
  ///
  /// In en, this message translates to:
  /// **'No deliveries have been created yet.'**
  String get noDeliveriesCreated;

  /// No description provided for @noDeliveriesSelectedType.
  ///
  /// In en, this message translates to:
  /// **'No deliveries with the selected service type.'**
  String get noDeliveriesSelectedType;

  /// No description provided for @deliveryNumber.
  ///
  /// In en, this message translates to:
  /// **'Delivery #'**
  String get deliveryNumber;

  /// No description provided for @from.
  ///
  /// In en, this message translates to:
  /// **'From'**
  String get from;

  /// No description provided for @to.
  ///
  /// In en, this message translates to:
  /// **'To'**
  String get to;

  /// No description provided for @updateStatus.
  ///
  /// In en, this message translates to:
  /// **'Update Status'**
  String get updateStatus;

  /// No description provided for @markPickedUp.
  ///
  /// In en, this message translates to:
  /// **'Mark Picked Up'**
  String get markPickedUp;

  /// No description provided for @revenueOverview.
  ///
  /// In en, this message translates to:
  /// **'Revenue Overview'**
  String get revenueOverview;

  /// No description provided for @revenueChart.
  ///
  /// In en, this message translates to:
  /// **'Revenue Chart'**
  String get revenueChart;

  /// No description provided for @orderTrends.
  ///
  /// In en, this message translates to:
  /// **'Order Trends'**
  String get orderTrends;

  /// No description provided for @zeroOrdersToday.
  ///
  /// In en, this message translates to:
  /// **'0 orders today'**
  String get zeroOrdersToday;

  /// No description provided for @peakHours.
  ///
  /// In en, this message translates to:
  /// **'Peak Hours'**
  String get peakHours;

  /// No description provided for @topMerchants.
  ///
  /// In en, this message translates to:
  /// **'Top Merchants'**
  String get topMerchants;

  /// No description provided for @noDataYet.
  ///
  /// In en, this message translates to:
  /// **'No data yet'**
  String get noDataYet;

  /// No description provided for @merchantPerformancePlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Merchant performance data will appear here.'**
  String get merchantPerformancePlaceholder;

  /// No description provided for @driverPerformance.
  ///
  /// In en, this message translates to:
  /// **'Delivery Performance'**
  String get driverPerformance;

  /// No description provided for @driverPerformancePlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Delivery performance metrics will appear here.'**
  String get driverPerformancePlaceholder;

  /// No description provided for @typeSupermarket.
  ///
  /// In en, this message translates to:
  /// **'Supermarket'**
  String get typeSupermarket;

  /// No description provided for @typeFruits.
  ///
  /// In en, this message translates to:
  /// **'Fruits & Veggies'**
  String get typeFruits;

  /// No description provided for @typeMeat.
  ///
  /// In en, this message translates to:
  /// **'Meat & Poultry'**
  String get typeMeat;

  /// No description provided for @typeSeafood.
  ///
  /// In en, this message translates to:
  /// **'Seafood'**
  String get typeSeafood;

  /// No description provided for @typeSweets.
  ///
  /// In en, this message translates to:
  /// **'Sweets'**
  String get typeSweets;

  /// No description provided for @typeClothing.
  ///
  /// In en, this message translates to:
  /// **'Clothing'**
  String get typeClothing;

  /// No description provided for @typeShoes.
  ///
  /// In en, this message translates to:
  /// **'Shoes'**
  String get typeShoes;

  /// No description provided for @typeMobile.
  ///
  /// In en, this message translates to:
  /// **'Mobile'**
  String get typeMobile;

  /// No description provided for @typeAppliances.
  ///
  /// In en, this message translates to:
  /// **'Appliances'**
  String get typeAppliances;

  /// No description provided for @typeCafe.
  ///
  /// In en, this message translates to:
  /// **'Café'**
  String get typeCafe;

  /// No description provided for @typePetShop.
  ///
  /// In en, this message translates to:
  /// **'Pet Shop'**
  String get typePetShop;

  /// No description provided for @typeFitness.
  ///
  /// In en, this message translates to:
  /// **'Fitness'**
  String get typeFitness;

  /// No description provided for @typeGas.
  ///
  /// In en, this message translates to:
  /// **'Gas'**
  String get typeGas;

  /// No description provided for @typeCarwash.
  ///
  /// In en, this message translates to:
  /// **'Car Wash'**
  String get typeCarwash;

  /// No description provided for @typePerfumes.
  ///
  /// In en, this message translates to:
  /// **'Perfumes'**
  String get typePerfumes;

  /// No description provided for @typeAdvertising.
  ///
  /// In en, this message translates to:
  /// **'Advertising & Promotion'**
  String get typeAdvertising;

  /// No description provided for @typeSpices.
  ///
  /// In en, this message translates to:
  /// **'Spices'**
  String get typeSpices;

  /// No description provided for @typeDairy.
  ///
  /// In en, this message translates to:
  /// **'Dairy'**
  String get typeDairy;

  /// No description provided for @typeAccessories.
  ///
  /// In en, this message translates to:
  /// **'Women\'s Accessories'**
  String get typeAccessories;

  /// No description provided for @typeButcher.
  ///
  /// In en, this message translates to:
  /// **'Butcher'**
  String get typeButcher;

  /// No description provided for @typeVegetables.
  ///
  /// In en, this message translates to:
  /// **'Vegetables & Fruits'**
  String get typeVegetables;

  /// No description provided for @tosLastUpdated.
  ///
  /// In en, this message translates to:
  /// **'Last updated: January 1, 2025'**
  String get tosLastUpdated;

  /// No description provided for @tosSection1Title.
  ///
  /// In en, this message translates to:
  /// **'1. Acceptance of Terms'**
  String get tosSection1Title;

  /// No description provided for @tosSection1Body.
  ///
  /// In en, this message translates to:
  /// **'By accessing or using the Delwaqty application and services, you agree to be bound by these Terms of Service. If you do not agree to these terms, please do not use our services. We reserve the right to modify these terms at any time, and continued use of the service constitutes acceptance of any changes.'**
  String get tosSection1Body;

  /// No description provided for @tosSection2Title.
  ///
  /// In en, this message translates to:
  /// **'2. Service Description'**
  String get tosSection2Title;

  /// No description provided for @tosSection2Body.
  ///
  /// In en, this message translates to:
  /// **'Delwaqty provides an on-demand platform connecting users with local restaurants, stores, and delivery providers for food delivery, order delivery, and delivery services. We act as an intermediary between customers and service providers and do not directly provide delivery services ourselves.'**
  String get tosSection2Body;

  /// No description provided for @tosSection3Title.
  ///
  /// In en, this message translates to:
  /// **'3. User Accounts'**
  String get tosSection3Title;

  /// No description provided for @tosSection3Body.
  ///
  /// In en, this message translates to:
  /// **'You must create an account to use Delwaqty services. You are responsible for maintaining the confidentiality of your account credentials and for all activities that occur under your account. You agree to provide accurate and complete information during registration and to keep your account information up to date. You must be at least 18 years old to create an account.'**
  String get tosSection3Body;

  /// No description provided for @tosSection4Title.
  ///
  /// In en, this message translates to:
  /// **'4. Orders & Payments'**
  String get tosSection4Title;

  /// No description provided for @tosSection4Body.
  ///
  /// In en, this message translates to:
  /// **'When you place an order through Delwaqty, you agree to pay the total amount shown at checkout, including the item price, delivery fee, service fee, and any applicable taxes. Payments are made in cash to the delivery courier on delivery. Prices may vary based on location, demand, and promotional offers. Refunds are subject to our refund policy.'**
  String get tosSection4Body;

  /// No description provided for @tosSection5Title.
  ///
  /// In en, this message translates to:
  /// **'5. Delivery & Services'**
  String get tosSection5Title;

  /// No description provided for @tosSection5Body.
  ///
  /// In en, this message translates to:
  /// **'Delivery and service requests are provided by independent drivers and merchants. Delwaqty facilitates the connection but is not responsible for the quality, safety, or legality of the services provided. Estimated delivery and arrival times are approximate and not guaranteed. Users must provide accurate pickup and drop-off locations.'**
  String get tosSection5Body;

  /// No description provided for @tosSection6Title.
  ///
  /// In en, this message translates to:
  /// **'6. Privacy'**
  String get tosSection6Title;

  /// No description provided for @tosSection6Body.
  ///
  /// In en, this message translates to:
  /// **'Your use of Delwaqty is also governed by our Privacy Policy. By using our services, you consent to the collection and use of your personal information as described in the Privacy Policy. We collect data necessary to provide and improve our services, including location data for delivery services.'**
  String get tosSection6Body;

  /// No description provided for @tosSection7Title.
  ///
  /// In en, this message translates to:
  /// **'7. Limitation of Liability'**
  String get tosSection7Title;

  /// No description provided for @tosSection7Body.
  ///
  /// In en, this message translates to:
  /// **'To the maximum extent permitted by law, Delwaqty shall not be liable for any indirect, incidental, special, or consequential damages arising out of or in connection with your use of our services. Our total liability shall not exceed the amount you paid for the specific service giving rise to the claim. We are not liable for delays, cancellations, or quality issues caused by third-party providers.'**
  String get tosSection7Body;

  /// No description provided for @ppLastUpdated.
  ///
  /// In en, this message translates to:
  /// **'Last updated: January 1, 2025'**
  String get ppLastUpdated;

  /// No description provided for @ppSection1Title.
  ///
  /// In en, this message translates to:
  /// **'1. Information We Collect'**
  String get ppSection1Title;

  /// No description provided for @ppSection1Body.
  ///
  /// In en, this message translates to:
  /// **'We collect information you provide directly, including your name, email address, phone number, payment information, and delivery addresses. We also collect device information such as your device type, operating system, and unique device identifiers. When you use our services, we automatically collect location data and usage information such as order history and preferences.'**
  String get ppSection1Body;

  /// No description provided for @ppSection2Title.
  ///
  /// In en, this message translates to:
  /// **'2. How We Use Your Information'**
  String get ppSection2Title;

  /// No description provided for @ppSection2Body.
  ///
  /// In en, this message translates to:
  /// **'We use your information to provide, maintain, and improve our services, process transactions, send order updates and notifications, personalize your experience, detect and prevent fraud, and communicate with you about promotions and updates. We may also use aggregated and anonymized data for analytics and service improvement.'**
  String get ppSection2Body;

  /// No description provided for @ppSection3Title.
  ///
  /// In en, this message translates to:
  /// **'3. Location Data'**
  String get ppSection3Title;

  /// No description provided for @ppSection3Body.
  ///
  /// In en, this message translates to:
  /// **'Delwaqty collects and uses your location data to provide delivery services. We access your location in the foreground when you request a service and may collect approximate location in the background for service optimization. You can control location access through your device settings, but disabling location may limit the functionality of our services.'**
  String get ppSection3Body;

  /// No description provided for @ppSection4Title.
  ///
  /// In en, this message translates to:
  /// **'4. Data Sharing'**
  String get ppSection4Title;

  /// No description provided for @ppSection4Body.
  ///
  /// In en, this message translates to:
  /// **'We share your information with drivers and merchants only as necessary to fulfill your orders (e.g., your name and delivery address for delivery). We may share data with payment processors, cloud service providers, and analytics services. We do not sell your personal information to third parties for their marketing purposes.'**
  String get ppSection4Body;

  /// No description provided for @ppSection5Title.
  ///
  /// In en, this message translates to:
  /// **'5. Data Security'**
  String get ppSection5Title;

  /// No description provided for @ppSection5Body.
  ///
  /// In en, this message translates to:
  /// **'We implement industry-standard security measures to protect your personal information, including encryption in transit and at rest, secure servers, and regular security audits. While we strive to protect your data, no method of electronic transmission or storage is 100% secure, and we cannot guarantee absolute security.'**
  String get ppSection5Body;

  /// No description provided for @ppSection6Title.
  ///
  /// In en, this message translates to:
  /// **'6. Your Rights'**
  String get ppSection6Title;

  /// No description provided for @ppSection6Body.
  ///
  /// In en, this message translates to:
  /// **'You have the right to access, correct, or delete your personal information at any time through the app settings. You can also request a copy of your data, opt out of marketing communications, and control your privacy preferences. To exercise these rights, contact us at support@delwaqty.com.'**
  String get ppSection6Body;

  /// No description provided for @ppSection7Title.
  ///
  /// In en, this message translates to:
  /// **'7. Children\'s Privacy'**
  String get ppSection7Title;

  /// No description provided for @ppSection7Body.
  ///
  /// In en, this message translates to:
  /// **'Delwaqty services are not intended for individuals under the age of 18. We do not knowingly collect personal information from children. If we become aware that a child has provided us with personal information, we will take steps to delete such information promptly.'**
  String get ppSection7Body;

  /// No description provided for @ppSection8Title.
  ///
  /// In en, this message translates to:
  /// **'8. Changes to Policy'**
  String get ppSection8Title;

  /// No description provided for @ppSection8Body.
  ///
  /// In en, this message translates to:
  /// **'We may update this Privacy Policy from time to time to reflect changes in our practices or legal requirements. We will notify you of any material changes by posting the updated policy in the app and via email or push notification. Your continued use of the service after changes constitutes acceptance of the updated policy.'**
  String get ppSection8Body;

  /// No description provided for @helpSection.
  ///
  /// In en, this message translates to:
  /// **'Frequently Asked Questions'**
  String get helpSection;

  /// No description provided for @faqQuestion1.
  ///
  /// In en, this message translates to:
  /// **'How to place an order?'**
  String get faqQuestion1;

  /// No description provided for @faqAnswer1.
  ///
  /// In en, this message translates to:
  /// **'Simply browse restaurants or stores near you, add items to your cart, confirm your delivery address, and tap Place Order. You pay in cash to the courier on delivery.'**
  String get faqAnswer1;

  /// No description provided for @faqQuestion2.
  ///
  /// In en, this message translates to:
  /// **'How to track my order?'**
  String get faqQuestion2;

  /// No description provided for @faqAnswer2.
  ///
  /// In en, this message translates to:
  /// **'Once your order is confirmed, you can track it in real-time from the Orders tab. You will see the driver location, estimated arrival time, and status updates at each step of the delivery.'**
  String get faqAnswer2;

  /// No description provided for @faqQuestion3.
  ///
  /// In en, this message translates to:
  /// **'How to become a delivery provider?'**
  String get faqQuestion3;

  /// No description provided for @faqAnswer3.
  ///
  /// In en, this message translates to:
  /// **'Tap on the Delivery Provider option in the app and complete the registration form. You will need to provide your ID, vehicle information, and driving license. After verification, you can start accepting delivery requests.'**
  String get faqAnswer3;

  /// No description provided for @faqQuestion4.
  ///
  /// In en, this message translates to:
  /// **'How to add money to wallet?'**
  String get faqQuestion4;

  /// No description provided for @faqAnswer4.
  ///
  /// In en, this message translates to:
  /// **'Go to the Wallet section from the sidebar menu and tap Top Up. Choose your preferred payment method and enter the amount. Your balance will be updated instantly after successful payment.'**
  String get faqAnswer4;

  /// No description provided for @faqQuestion5.
  ///
  /// In en, this message translates to:
  /// **'How to contact support?'**
  String get faqQuestion5;

  /// No description provided for @faqAnswer5.
  ///
  /// In en, this message translates to:
  /// **'You can reach our support team by emailing support@delwaqty.com or through the Contact Us section in the app. Our team is available 24/7 to assist you with any issues or questions.'**
  String get faqAnswer5;

  /// No description provided for @faqQuestion6.
  ///
  /// In en, this message translates to:
  /// **'How to report a problem?'**
  String get faqQuestion6;

  /// No description provided for @faqAnswer6.
  ///
  /// In en, this message translates to:
  /// **'Go to your order history, select the relevant order, and tap Report Problem. Choose the issue category, add a description, and our team will review and respond as quickly as possible.'**
  String get faqAnswer6;

  /// No description provided for @unknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get unknown;

  /// No description provided for @sms.
  ///
  /// In en, this message translates to:
  /// **'SMS'**
  String get sms;

  /// No description provided for @dispatching.
  ///
  /// In en, this message translates to:
  /// **'Dispatching'**
  String get dispatching;

  /// No description provided for @delivering.
  ///
  /// In en, this message translates to:
  /// **'Delivering'**
  String get delivering;

  /// No description provided for @kmUnit.
  ///
  /// In en, this message translates to:
  /// **'km'**
  String get kmUnit;

  /// No description provided for @kgUnit.
  ///
  /// In en, this message translates to:
  /// **'kg'**
  String get kgUnit;

  /// No description provided for @mockOrderConfirmed.
  ///
  /// In en, this message translates to:
  /// **'Order Confirmed'**
  String get mockOrderConfirmed;

  /// No description provided for @mockOrderConfirmedBody.
  ///
  /// In en, this message translates to:
  /// **'Your order from Al Baik has been confirmed and is being prepared.'**
  String get mockOrderConfirmedBody;

  /// No description provided for @mockDeliveryOnWay.
  ///
  /// In en, this message translates to:
  /// **'Delivery on the Way'**
  String get mockDeliveryOnWay;

  /// No description provided for @mockDeliveryOnWayBody.
  ///
  /// In en, this message translates to:
  /// **'Your order from Panda Grocery is on the way. ETA: 15 min.'**
  String get mockDeliveryOnWayBody;

  /// No description provided for @mockNewOffer.
  ///
  /// In en, this message translates to:
  /// **'New Offer Available'**
  String get mockNewOffer;

  /// No description provided for @mockNewOfferBody.
  ///
  /// In en, this message translates to:
  /// **'Get 20% off your next order from selected restaurants!'**
  String get mockNewOfferBody;

  /// No description provided for @mockServiceReminder.
  ///
  /// In en, this message translates to:
  /// **'Service Reminder'**
  String get mockServiceReminder;

  /// No description provided for @mockServiceReminderBody.
  ///
  /// In en, this message translates to:
  /// **'Your AC maintenance appointment is tomorrow at 10 AM.'**
  String get mockServiceReminderBody;

  /// No description provided for @mockWelcomeTitle.
  ///
  /// In en, this message translates to:
  /// **'Welcome to Delwaqty'**
  String get mockWelcomeTitle;

  /// No description provided for @mockWelcomeBody.
  ///
  /// In en, this message translates to:
  /// **'Explore restaurants, shops, and services all in one app.'**
  String get mockWelcomeBody;

  /// No description provided for @driver.
  ///
  /// In en, this message translates to:
  /// **'Driver'**
  String get driver;

  /// No description provided for @merchant.
  ///
  /// In en, this message translates to:
  /// **'Merchant'**
  String get merchant;

  /// No description provided for @merchantStaff.
  ///
  /// In en, this message translates to:
  /// **'Merchant staff'**
  String get merchantStaff;

  /// No description provided for @owner.
  ///
  /// In en, this message translates to:
  /// **'Owner'**
  String get owner;

  /// No description provided for @rolePortals.
  ///
  /// In en, this message translates to:
  /// **'Role Portals'**
  String get rolePortals;

  /// No description provided for @adminPanel.
  ///
  /// In en, this message translates to:
  /// **'Admin Panel'**
  String get adminPanel;

  /// No description provided for @restaurant.
  ///
  /// In en, this message translates to:
  /// **'Restaurant'**
  String get restaurant;

  /// No description provided for @market.
  ///
  /// In en, this message translates to:
  /// **'Market'**
  String get market;

  /// No description provided for @onboarding.
  ///
  /// In en, this message translates to:
  /// **'Onboarding'**
  String get onboarding;

  /// No description provided for @splash.
  ///
  /// In en, this message translates to:
  /// **'Splash'**
  String get splash;

  /// No description provided for @auth.
  ///
  /// In en, this message translates to:
  /// **'Auth'**
  String get auth;

  /// No description provided for @roleOwner.
  ///
  /// In en, this message translates to:
  /// **'Owner'**
  String get roleOwner;

  /// No description provided for @roleAdmin.
  ///
  /// In en, this message translates to:
  /// **'Admin'**
  String get roleAdmin;

  /// No description provided for @typeRestaurant.
  ///
  /// In en, this message translates to:
  /// **'Restaurant'**
  String get typeRestaurant;

  /// No description provided for @typeGrocery.
  ///
  /// In en, this message translates to:
  /// **'Grocery'**
  String get typeGrocery;

  /// No description provided for @typeFlowers.
  ///
  /// In en, this message translates to:
  /// **'Flowers'**
  String get typeFlowers;

  /// No description provided for @typeBakery.
  ///
  /// In en, this message translates to:
  /// **'Bakery'**
  String get typeBakery;

  /// No description provided for @typeElectronics.
  ///
  /// In en, this message translates to:
  /// **'Electronics'**
  String get typeElectronics;

  /// No description provided for @typeFurniture.
  ///
  /// In en, this message translates to:
  /// **'Furniture'**
  String get typeFurniture;

  /// No description provided for @typeMarket.
  ///
  /// In en, this message translates to:
  /// **'Market'**
  String get typeMarket;

  /// No description provided for @typeFashion.
  ///
  /// In en, this message translates to:
  /// **'Fashion'**
  String get typeFashion;

  /// No description provided for @typeHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get typeHome;

  /// No description provided for @typeOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get typeOther;

  /// No description provided for @passwordUpdated.
  ///
  /// In en, this message translates to:
  /// **'Password updated successfully'**
  String get passwordUpdated;

  /// No description provided for @changePasswordDescription.
  ///
  /// In en, this message translates to:
  /// **'Update your account password'**
  String get changePasswordDescription;

  /// No description provided for @newPassword.
  ///
  /// In en, this message translates to:
  /// **'New Password'**
  String get newPassword;

  /// No description provided for @updatePassword.
  ///
  /// In en, this message translates to:
  /// **'Update Password'**
  String get updatePassword;

  /// No description provided for @enableTwoFactor.
  ///
  /// In en, this message translates to:
  /// **'Enable Two-Factor Authentication'**
  String get enableTwoFactor;

  /// No description provided for @twoFactorDescription.
  ///
  /// In en, this message translates to:
  /// **'Add an extra layer of security to your account'**
  String get twoFactorDescription;

  /// No description provided for @twoFactorEnabled.
  ///
  /// In en, this message translates to:
  /// **'Two-factor authentication enabled'**
  String get twoFactorEnabled;

  /// No description provided for @twoFactorDisabled.
  ///
  /// In en, this message translates to:
  /// **'Two-factor authentication disabled'**
  String get twoFactorDisabled;

  /// No description provided for @backupCodes.
  ///
  /// In en, this message translates to:
  /// **'Backup Codes'**
  String get backupCodes;

  /// No description provided for @backupCodesInfo.
  ///
  /// In en, this message translates to:
  /// **'Generate backup codes for account recovery'**
  String get backupCodesInfo;

  /// No description provided for @authenticatorApp.
  ///
  /// In en, this message translates to:
  /// **'Authenticator App'**
  String get authenticatorApp;

  /// No description provided for @authenticatorSetup.
  ///
  /// In en, this message translates to:
  /// **'Set up an authenticator app'**
  String get authenticatorSetup;

  /// No description provided for @currentTime.
  ///
  /// In en, this message translates to:
  /// **'Now'**
  String get currentTime;

  /// No description provided for @currentSession.
  ///
  /// In en, this message translates to:
  /// **'Current'**
  String get currentSession;

  /// No description provided for @exportMyData.
  ///
  /// In en, this message translates to:
  /// **'Export My Data'**
  String get exportMyData;

  /// No description provided for @exportDataDescription.
  ///
  /// In en, this message translates to:
  /// **'Download a copy of your personal data'**
  String get exportDataDescription;

  /// No description provided for @exportRequestSubmitted.
  ///
  /// In en, this message translates to:
  /// **'Data export request submitted'**
  String get exportRequestSubmitted;

  /// No description provided for @deleteAccount.
  ///
  /// In en, this message translates to:
  /// **'Delete Account'**
  String get deleteAccount;

  /// No description provided for @deleteAccountDescription.
  ///
  /// In en, this message translates to:
  /// **'Permanently delete your account and data'**
  String get deleteAccountDescription;

  /// No description provided for @deleteAccountConfirm.
  ///
  /// In en, this message translates to:
  /// **'This action cannot be undone. All your data will be permanently deleted.'**
  String get deleteAccountConfirm;

  /// No description provided for @accountDeleted.
  ///
  /// In en, this message translates to:
  /// **'Permanently deleted'**
  String get accountDeleted;

  /// No description provided for @dataSharing.
  ///
  /// In en, this message translates to:
  /// **'Data Sharing'**
  String get dataSharing;

  /// No description provided for @dataSharingDescription.
  ///
  /// In en, this message translates to:
  /// **'Control how your data is shared'**
  String get dataSharingDescription;

  /// No description provided for @dataSharingInfo.
  ///
  /// In en, this message translates to:
  /// **'Your data is only shared with merchants as needed'**
  String get dataSharingInfo;

  /// No description provided for @shareWithDriver.
  ///
  /// In en, this message translates to:
  /// **'Share with Driver'**
  String get shareWithDriver;

  /// No description provided for @shareWithDriverDescription.
  ///
  /// In en, this message translates to:
  /// **'Allow drivers to see your location during trips'**
  String get shareWithDriverDescription;

  /// No description provided for @shareWithMerchant.
  ///
  /// In en, this message translates to:
  /// **'Share with Merchant'**
  String get shareWithMerchant;

  /// No description provided for @shareWithMerchantDescription.
  ///
  /// In en, this message translates to:
  /// **'Allow merchants to see your location for delivery'**
  String get shareWithMerchantDescription;

  /// No description provided for @backgroundLocation.
  ///
  /// In en, this message translates to:
  /// **'Background Location'**
  String get backgroundLocation;

  /// No description provided for @backgroundLocationDescription.
  ///
  /// In en, this message translates to:
  /// **'Allow location access when app is in background'**
  String get backgroundLocationDescription;

  /// No description provided for @backgroundLocationEnabled.
  ///
  /// In en, this message translates to:
  /// **'Background location enabled for better service'**
  String get backgroundLocationEnabled;

  /// No description provided for @locationPrivacyNote.
  ///
  /// In en, this message translates to:
  /// **'Your location data is encrypted and only used to provide delivery and ride services.'**
  String get locationPrivacyNote;

  /// No description provided for @deliveryUpdates.
  ///
  /// In en, this message translates to:
  /// **'Delivery Updates'**
  String get deliveryUpdates;

  /// No description provided for @deliveryUpdatesDescription.
  ///
  /// In en, this message translates to:
  /// **'Get notified about delivery status changes'**
  String get deliveryUpdatesDescription;

  /// No description provided for @chatMessages.
  ///
  /// In en, this message translates to:
  /// **'Chat Messages'**
  String get chatMessages;

  /// No description provided for @chatMessagesDescription.
  ///
  /// In en, this message translates to:
  /// **'Get notified when you receive a message'**
  String get chatMessagesDescription;

  /// No description provided for @promotions.
  ///
  /// In en, this message translates to:
  /// **'Promotions'**
  String get promotions;

  /// No description provided for @promotionsDescription.
  ///
  /// In en, this message translates to:
  /// **'Receive promotional offers and discounts'**
  String get promotionsDescription;

  /// No description provided for @securityAlerts.
  ///
  /// In en, this message translates to:
  /// **'Security Alerts'**
  String get securityAlerts;

  /// No description provided for @securityAlertsDescription.
  ///
  /// In en, this message translates to:
  /// **'Get notified about suspicious activity'**
  String get securityAlertsDescription;

  /// No description provided for @somethingWentWrong.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get somethingWentWrong;

  /// No description provided for @locationPermissionRequired.
  ///
  /// In en, this message translates to:
  /// **'Location permission is required'**
  String get locationPermissionRequired;

  /// No description provided for @securityCenter.
  ///
  /// In en, this message translates to:
  /// **'Security Center'**
  String get securityCenter;

  /// No description provided for @trustedDevices.
  ///
  /// In en, this message translates to:
  /// **'Trusted Devices'**
  String get trustedDevices;

  /// No description provided for @mainSection.
  ///
  /// In en, this message translates to:
  /// **'Main'**
  String get mainSection;

  /// No description provided for @servicesSection.
  ///
  /// In en, this message translates to:
  /// **'Services'**
  String get servicesSection;

  /// No description provided for @servicesDirectorySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Services that make your day easier'**
  String get servicesDirectorySubtitle;

  /// No description provided for @servicesDirectorySearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search for a service...'**
  String get servicesDirectorySearchHint;

  /// No description provided for @servicesOpenNow.
  ///
  /// In en, this message translates to:
  /// **'Open now'**
  String get servicesOpenNow;

  /// No description provided for @servicesClosedNow.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get servicesClosedNow;

  /// No description provided for @servicesDirections.
  ///
  /// In en, this message translates to:
  /// **'Directions'**
  String get servicesDirections;

  /// No description provided for @servicesCall.
  ///
  /// In en, this message translates to:
  /// **'Call'**
  String get servicesCall;

  /// No description provided for @servicesCallWithNumber.
  ///
  /// In en, this message translates to:
  /// **'Call · {number}'**
  String servicesCallWithNumber(String number);

  /// No description provided for @servicesPharmacyPhoneNote.
  ///
  /// In en, this message translates to:
  /// **'Prices and ordering are with the pharmacy by phone'**
  String get servicesPharmacyPhoneNote;

  /// No description provided for @servicesMapNote.
  ///
  /// In en, this message translates to:
  /// **'The map is on the pharmacy card only. Everything else is a pin and an address - lighter on a weak phone.'**
  String get servicesMapNote;

  /// No description provided for @allServices.
  ///
  /// In en, this message translates to:
  /// **'All Services'**
  String get allServices;

  /// No description provided for @providerServices.
  ///
  /// In en, this message translates to:
  /// **'Services you provide'**
  String get providerServices;

  /// No description provided for @providerServicesHint.
  ///
  /// In en, this message translates to:
  /// **'Select one or more — your services will be shown to customers'**
  String get providerServicesHint;

  /// No description provided for @bookingServices.
  ///
  /// In en, this message translates to:
  /// **'Booking Services'**
  String get bookingServices;

  /// No description provided for @supportSection.
  ///
  /// In en, this message translates to:
  /// **'Support'**
  String get supportSection;

  /// No description provided for @complaints.
  ///
  /// In en, this message translates to:
  /// **'Complaints'**
  String get complaints;

  /// No description provided for @complaintsManagement.
  ///
  /// In en, this message translates to:
  /// **'Complaints Management'**
  String get complaintsManagement;

  /// No description provided for @noComplaints.
  ///
  /// In en, this message translates to:
  /// **'No complaints yet'**
  String get noComplaints;

  /// No description provided for @noComplaintsDescription.
  ///
  /// In en, this message translates to:
  /// **'Complaints will appear here once submitted.'**
  String get noComplaintsDescription;

  /// No description provided for @submitComplaint.
  ///
  /// In en, this message translates to:
  /// **'Submit a Complaint'**
  String get submitComplaint;

  /// No description provided for @myComplaints.
  ///
  /// In en, this message translates to:
  /// **'My Complaints'**
  String get myComplaints;

  /// No description provided for @suggestions.
  ///
  /// In en, this message translates to:
  /// **'Suggestions'**
  String get suggestions;

  /// No description provided for @suggestionsProfileSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Share your ideas to improve the platform'**
  String get suggestionsProfileSubtitle;

  /// No description provided for @newSuggestion.
  ///
  /// In en, this message translates to:
  /// **'New Suggestion'**
  String get newSuggestion;

  /// No description provided for @mySuggestions.
  ///
  /// In en, this message translates to:
  /// **'My Suggestions'**
  String get mySuggestions;

  /// No description provided for @noSuggestions.
  ///
  /// In en, this message translates to:
  /// **'No suggestions yet'**
  String get noSuggestions;

  /// No description provided for @noSuggestionsDescription.
  ///
  /// In en, this message translates to:
  /// **'Your suggestions will appear here once sent.'**
  String get noSuggestionsDescription;

  /// No description provided for @suggestionSubject.
  ///
  /// In en, this message translates to:
  /// **'Subject'**
  String get suggestionSubject;

  /// No description provided for @suggestionDescription.
  ///
  /// In en, this message translates to:
  /// **'Write your suggestion'**
  String get suggestionDescription;

  /// No description provided for @suggestionCategory.
  ///
  /// In en, this message translates to:
  /// **'Category'**
  String get suggestionCategory;

  /// No description provided for @suggestionCategoryGeneral.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get suggestionCategoryGeneral;

  /// No description provided for @suggestionCategoryApp.
  ///
  /// In en, this message translates to:
  /// **'The App'**
  String get suggestionCategoryApp;

  /// No description provided for @suggestionCategoryFeature.
  ///
  /// In en, this message translates to:
  /// **'New Feature'**
  String get suggestionCategoryFeature;

  /// No description provided for @suggestionCategoryPayment.
  ///
  /// In en, this message translates to:
  /// **'Payment'**
  String get suggestionCategoryPayment;

  /// No description provided for @suggestionCategoryOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get suggestionCategoryOther;

  /// No description provided for @suggestionSubmit.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get suggestionSubmit;

  /// No description provided for @suggestionSent.
  ///
  /// In en, this message translates to:
  /// **'Your suggestion reached us, thank you'**
  String get suggestionSent;

  /// No description provided for @suggestionStatusPending.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get suggestionStatusPending;

  /// No description provided for @suggestionStatusReviewing.
  ///
  /// In en, this message translates to:
  /// **'Under review'**
  String get suggestionStatusReviewing;

  /// No description provided for @suggestionStatusAccepted.
  ///
  /// In en, this message translates to:
  /// **'Accepted'**
  String get suggestionStatusAccepted;

  /// No description provided for @suggestionStatusRejected.
  ///
  /// In en, this message translates to:
  /// **'Rejected'**
  String get suggestionStatusRejected;

  /// No description provided for @suggestionStatusImplemented.
  ///
  /// In en, this message translates to:
  /// **'Implemented'**
  String get suggestionStatusImplemented;

  /// No description provided for @suggestionResolutionNote.
  ///
  /// In en, this message translates to:
  /// **'Resolution note'**
  String get suggestionResolutionNote;

  /// No description provided for @suggestionFromApp.
  ///
  /// In en, this message translates to:
  /// **'From app'**
  String get suggestionFromApp;

  /// No description provided for @suggestionAppCustomer.
  ///
  /// In en, this message translates to:
  /// **'Customer'**
  String get suggestionAppCustomer;

  /// No description provided for @suggestionAppDriver.
  ///
  /// In en, this message translates to:
  /// **'Captain'**
  String get suggestionAppDriver;

  /// No description provided for @suggestionAppProvider.
  ///
  /// In en, this message translates to:
  /// **'Merchant'**
  String get suggestionAppProvider;

  /// No description provided for @suggestionAppAdmin.
  ///
  /// In en, this message translates to:
  /// **'Admin'**
  String get suggestionAppAdmin;

  /// No description provided for @suggestionLinkedUrl.
  ///
  /// In en, this message translates to:
  /// **'Linked issue or task (https link)'**
  String get suggestionLinkedUrl;

  /// No description provided for @suggestionOpenLink.
  ///
  /// In en, this message translates to:
  /// **'Open link'**
  String get suggestionOpenLink;

  /// No description provided for @suggestionLinkInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid https link or leave it empty'**
  String get suggestionLinkInvalid;

  /// No description provided for @suggestionLinkTooLong.
  ///
  /// In en, this message translates to:
  /// **'Link must be 500 characters or fewer'**
  String get suggestionLinkTooLong;

  /// No description provided for @suggestionSaveUnconfirmed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t confirm the save - it may have gone through. Check the list and try again.'**
  String get suggestionSaveUnconfirmed;

  /// No description provided for @adminSuggestionsTitle.
  ///
  /// In en, this message translates to:
  /// **'User Suggestions'**
  String get adminSuggestionsTitle;

  /// No description provided for @complaintType.
  ///
  /// In en, this message translates to:
  /// **'Complaint Type'**
  String get complaintType;

  /// No description provided for @complaintSubmitted.
  ///
  /// In en, this message translates to:
  /// **'Complaint submitted successfully'**
  String get complaintSubmitted;

  /// No description provided for @subject.
  ///
  /// In en, this message translates to:
  /// **'Subject'**
  String get subject;

  /// No description provided for @priority.
  ///
  /// In en, this message translates to:
  /// **'Priority'**
  String get priority;

  /// No description provided for @addAdminNote.
  ///
  /// In en, this message translates to:
  /// **'Add Admin Note'**
  String get addAdminNote;

  /// No description provided for @addNote.
  ///
  /// In en, this message translates to:
  /// **'Add Note'**
  String get addNote;

  /// No description provided for @escalationQueueTitle.
  ///
  /// In en, this message translates to:
  /// **'Escalation Queue'**
  String get escalationQueueTitle;

  /// No description provided for @escalationPending.
  ///
  /// In en, this message translates to:
  /// **'No escalations pending'**
  String get escalationPending;

  /// No description provided for @noEscalationsDescription.
  ///
  /// In en, this message translates to:
  /// **'Escalations will appear here once raised.'**
  String get noEscalationsDescription;

  /// No description provided for @tamperAlertsTitle.
  ///
  /// In en, this message translates to:
  /// **'Tamper Alerts'**
  String get tamperAlertsTitle;

  /// No description provided for @clientPricedSection.
  ///
  /// In en, this message translates to:
  /// **'Cashier-priced lines (last 30 days)'**
  String get clientPricedSection;

  /// No description provided for @noTamperSignals.
  ///
  /// In en, this message translates to:
  /// **'No tamper signals in the last 30 days'**
  String get noTamperSignals;

  /// No description provided for @clientPricedRatioLabel.
  ///
  /// In en, this message translates to:
  /// **'{lines} of {total} lines priced by cashier ({pct}%)'**
  String clientPricedRatioLabel(Object lines, Object pct, Object total);

  /// No description provided for @bookingQuotePending.
  ///
  /// In en, this message translates to:
  /// **'Price quoted on completion'**
  String get bookingQuotePending;

  /// No description provided for @finalPriceLabel.
  ///
  /// In en, this message translates to:
  /// **'Final price'**
  String get finalPriceLabel;

  /// No description provided for @finalPriceRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter the final price to complete this booking'**
  String get finalPriceRequired;

  /// No description provided for @bookingErrInvalidTransition.
  ///
  /// In en, this message translates to:
  /// **'This status change isn\'t allowed for this booking'**
  String get bookingErrInvalidTransition;

  /// No description provided for @bookingErrInvalidPrice.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid price greater than zero'**
  String get bookingErrInvalidPrice;

  /// No description provided for @bookingErrNotYours.
  ///
  /// In en, this message translates to:
  /// **'This booking isn\'t assigned to you'**
  String get bookingErrNotYours;

  /// No description provided for @bookingErrTerminal.
  ///
  /// In en, this message translates to:
  /// **'This booking is already closed'**
  String get bookingErrTerminal;

  /// No description provided for @myBookings.
  ///
  /// In en, this message translates to:
  /// **'My Bookings'**
  String get myBookings;

  /// No description provided for @noBookingsYet.
  ///
  /// In en, this message translates to:
  /// **'No bookings yet'**
  String get noBookingsYet;

  /// No description provided for @escalationEscalate.
  ///
  /// In en, this message translates to:
  /// **'Escalate'**
  String get escalationEscalate;

  /// No description provided for @escalationReason.
  ///
  /// In en, this message translates to:
  /// **'Escalation Reason'**
  String get escalationReason;

  /// No description provided for @escalationReasonHint.
  ///
  /// In en, this message translates to:
  /// **'Required. Explain why this complaint must be escalated.'**
  String get escalationReasonHint;

  /// No description provided for @escalationRequired.
  ///
  /// In en, this message translates to:
  /// **'A reason is required to escalate'**
  String get escalationRequired;

  /// No description provided for @escalationFailed.
  ///
  /// In en, this message translates to:
  /// **'Escalation failed'**
  String get escalationFailed;

  /// No description provided for @escalationEscalatedSuccess.
  ///
  /// In en, this message translates to:
  /// **'Complaint escalated'**
  String get escalationEscalatedSuccess;

  /// No description provided for @escalationAssignedTo.
  ///
  /// In en, this message translates to:
  /// **'Assigned to'**
  String get escalationAssignedTo;

  /// No description provided for @escalationUnassigned.
  ///
  /// In en, this message translates to:
  /// **'Unassigned'**
  String get escalationUnassigned;

  /// No description provided for @escalationScoped.
  ///
  /// In en, this message translates to:
  /// **'Regional'**
  String get escalationScoped;

  /// No description provided for @escalationGlobal.
  ///
  /// In en, this message translates to:
  /// **'Global'**
  String get escalationGlobal;

  /// No description provided for @escalationOwnerQueue.
  ///
  /// In en, this message translates to:
  /// **'Owner queue'**
  String get escalationOwnerQueue;

  /// No description provided for @sanctions.
  ///
  /// In en, this message translates to:
  /// **'Sanctions'**
  String get sanctions;

  /// No description provided for @sanctionsManagement.
  ///
  /// In en, this message translates to:
  /// **'Sanctions Management'**
  String get sanctionsManagement;

  /// No description provided for @generalPenalties.
  ///
  /// In en, this message translates to:
  /// **'General Penalties'**
  String get generalPenalties;

  /// No description provided for @generalPenaltiesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Penalties applied across the whole platform. Only the owner account can change them.'**
  String get generalPenaltiesSubtitle;

  /// No description provided for @cancelSuspensionPenalty.
  ///
  /// In en, this message translates to:
  /// **'Repeated cancellation penalty'**
  String get cancelSuspensionPenalty;

  /// No description provided for @cancelSuspensionPenaltyDescription.
  ///
  /// In en, this message translates to:
  /// **'Suspends the customer account after the third cancellation in the same month (allowance: 2).'**
  String get cancelSuspensionPenaltyDescription;

  /// No description provided for @refusalSuspensionPenalty.
  ///
  /// In en, this message translates to:
  /// **'Repeated delivery refusal penalty'**
  String get refusalSuspensionPenalty;

  /// No description provided for @refusalSuspensionPenaltyDescription.
  ///
  /// In en, this message translates to:
  /// **'Suspends the customer account after the third delivery refusal in the same month (allowance: 2 warnings).'**
  String get refusalSuspensionPenaltyDescription;

  /// No description provided for @editPenalty.
  ///
  /// In en, this message translates to:
  /// **'Edit penalty'**
  String get editPenalty;

  /// No description provided for @suspensionDaysLabel.
  ///
  /// In en, this message translates to:
  /// **'Suspension duration (days)'**
  String get suspensionDaysLabel;

  /// No description provided for @penaltyChangeReasonHint.
  ///
  /// In en, this message translates to:
  /// **'Reason for change (optional)'**
  String get penaltyChangeReasonHint;

  /// No description provided for @penaltyUpdated.
  ///
  /// In en, this message translates to:
  /// **'Penalty updated'**
  String get penaltyUpdated;

  /// No description provided for @ownerOnlyPenalties.
  ///
  /// In en, this message translates to:
  /// **'The general penalties list is available to the owner account only.'**
  String get ownerOnlyPenalties;

  /// No description provided for @invalidSuspensionDays.
  ///
  /// In en, this message translates to:
  /// **'Duration must be between 1 and 365 days'**
  String get invalidSuspensionDays;

  /// No description provided for @noSanctions.
  ///
  /// In en, this message translates to:
  /// **'No sanctions yet'**
  String get noSanctions;

  /// No description provided for @noSanctionsDescription.
  ///
  /// In en, this message translates to:
  /// **'Sanctions will appear here once issued.'**
  String get noSanctionsDescription;

  /// No description provided for @activeOnly.
  ///
  /// In en, this message translates to:
  /// **'Active only'**
  String get activeOnly;

  /// No description provided for @fineAmount.
  ///
  /// In en, this message translates to:
  /// **'Fine Amount'**
  String get fineAmount;

  /// No description provided for @inactive.
  ///
  /// In en, this message translates to:
  /// **'Inactive'**
  String get inactive;

  /// No description provided for @notes.
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get notes;

  /// No description provided for @noActiveDrivers.
  ///
  /// In en, this message translates to:
  /// **'No active drivers'**
  String get noActiveDrivers;

  /// No description provided for @noActiveDriversDescription.
  ///
  /// In en, this message translates to:
  /// **'No drivers with recent location updates.'**
  String get noActiveDriversDescription;

  /// No description provided for @mapView.
  ///
  /// In en, this message translates to:
  /// **'Map View'**
  String get mapView;

  /// No description provided for @mapApiKeyRequired.
  ///
  /// In en, this message translates to:
  /// **'Map API key required'**
  String get mapApiKeyRequired;

  /// No description provided for @activeDriversList.
  ///
  /// In en, this message translates to:
  /// **'Active Drivers'**
  String get activeDriversList;

  /// No description provided for @supportChat.
  ///
  /// In en, this message translates to:
  /// **'Support Chat'**
  String get supportChat;

  /// No description provided for @noChatRooms.
  ///
  /// In en, this message translates to:
  /// **'No chat rooms'**
  String get noChatRooms;

  /// No description provided for @noChatRoomsDescription.
  ///
  /// In en, this message translates to:
  /// **'No support chat rooms available.'**
  String get noChatRoomsDescription;

  /// No description provided for @chatRoom.
  ///
  /// In en, this message translates to:
  /// **'Chat Room'**
  String get chatRoom;

  /// No description provided for @participants.
  ///
  /// In en, this message translates to:
  /// **'participants'**
  String get participants;

  /// No description provided for @noMessages.
  ///
  /// In en, this message translates to:
  /// **'No messages yet'**
  String get noMessages;

  /// No description provided for @typeMessage.
  ///
  /// In en, this message translates to:
  /// **'Type a message...'**
  String get typeMessage;

  /// No description provided for @closeChat.
  ///
  /// In en, this message translates to:
  /// **'Close Chat'**
  String get closeChat;

  /// No description provided for @closeChatConfirm.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to close this chat? The conversation history will be deleted after 7 days.'**
  String get closeChatConfirm;

  /// No description provided for @closeChatConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Close chat'**
  String get closeChatConfirmTitle;

  /// No description provided for @chatClosed.
  ///
  /// In en, this message translates to:
  /// **'This chat has been closed by the support team.'**
  String get chatClosed;

  /// No description provided for @chatClosedLabel.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get chatClosedLabel;

  /// No description provided for @sendingMedia.
  ///
  /// In en, this message translates to:
  /// **'Sending media...'**
  String get sendingMedia;

  /// No description provided for @sendImage.
  ///
  /// In en, this message translates to:
  /// **'Send Image'**
  String get sendImage;

  /// No description provided for @sendVideo.
  ///
  /// In en, this message translates to:
  /// **'Send Video'**
  String get sendVideo;

  /// No description provided for @sendVoiceMessage.
  ///
  /// In en, this message translates to:
  /// **'Send Voice Message'**
  String get sendVoiceMessage;

  /// No description provided for @voiceRecording.
  ///
  /// In en, this message translates to:
  /// **'Recording... release to send'**
  String get voiceRecording;

  /// No description provided for @attachment.
  ///
  /// In en, this message translates to:
  /// **'Attachment'**
  String get attachment;

  /// No description provided for @voiceMessage.
  ///
  /// In en, this message translates to:
  /// **'Voice message'**
  String get voiceMessage;

  /// No description provided for @welcomeCustomerMessage.
  ///
  /// In en, this message translates to:
  /// **'Welcome to Delwaqty support! I am {name} from the support team and I will assist you in resolving your issue.'**
  String welcomeCustomerMessage(Object name);

  /// No description provided for @welcomeSection.
  ///
  /// In en, this message translates to:
  /// **'Support department'**
  String get welcomeSection;

  /// No description provided for @tapToPlay.
  ///
  /// In en, this message translates to:
  /// **'Tap to play'**
  String get tapToPlay;

  /// No description provided for @tapToRecord.
  ///
  /// In en, this message translates to:
  /// **'Hold to record'**
  String get tapToRecord;

  /// No description provided for @releaseToCancel.
  ///
  /// In en, this message translates to:
  /// **'Release to cancel'**
  String get releaseToCancel;

  /// No description provided for @voiceCallRequest.
  ///
  /// In en, this message translates to:
  /// **'Voice call request'**
  String get voiceCallRequest;

  /// No description provided for @callAccepted.
  ///
  /// In en, this message translates to:
  /// **'Call accepted'**
  String get callAccepted;

  /// No description provided for @callDeclined.
  ///
  /// In en, this message translates to:
  /// **'Call declined'**
  String get callDeclined;

  /// No description provided for @acceptCall.
  ///
  /// In en, this message translates to:
  /// **'Accept'**
  String get acceptCall;

  /// No description provided for @declineCall.
  ///
  /// In en, this message translates to:
  /// **'Decline'**
  String get declineCall;

  /// No description provided for @endCall.
  ///
  /// In en, this message translates to:
  /// **'End call'**
  String get endCall;

  /// No description provided for @callingLabel.
  ///
  /// In en, this message translates to:
  /// **'Calling...'**
  String get callingLabel;

  /// No description provided for @callInProgress.
  ///
  /// In en, this message translates to:
  /// **'Call in progress'**
  String get callInProgress;

  /// No description provided for @callDeclinedLabel.
  ///
  /// In en, this message translates to:
  /// **'Call declined'**
  String get callDeclinedLabel;

  /// No description provided for @callEndedLabel.
  ///
  /// In en, this message translates to:
  /// **'Call ended'**
  String get callEndedLabel;

  /// No description provided for @deleteChat.
  ///
  /// In en, this message translates to:
  /// **'Delete Chat'**
  String get deleteChat;

  /// No description provided for @deleteChatRefused.
  ///
  /// In en, this message translates to:
  /// **'This conversation cannot be deleted: order chats are kept 30 days after closing, and deletion is limited to the owner or an admin inside their own scope. Use close instead.'**
  String get deleteChatRefused;

  /// No description provided for @deleteChatConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete chat?'**
  String get deleteChatConfirmTitle;

  /// No description provided for @deleteChatConfirm.
  ///
  /// In en, this message translates to:
  /// **'This chat and all its messages will be permanently deleted.'**
  String get deleteChatConfirm;

  /// No description provided for @someoneIsTyping.
  ///
  /// In en, this message translates to:
  /// **'Typing...'**
  String get someoneIsTyping;

  /// No description provided for @chatSystemOwner.
  ///
  /// In en, this message translates to:
  /// **'System owner'**
  String get chatSystemOwner;

  /// No description provided for @chatToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get chatToday;

  /// No description provided for @chatYesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get chatYesterday;

  /// No description provided for @chatSearchInChat.
  ///
  /// In en, this message translates to:
  /// **'Search in chat'**
  String get chatSearchInChat;

  /// No description provided for @chatMuteNotifications.
  ///
  /// In en, this message translates to:
  /// **'Mute message alerts'**
  String get chatMuteNotifications;

  /// No description provided for @chatUnmuteNotifications.
  ///
  /// In en, this message translates to:
  /// **'Unmute message alerts'**
  String get chatUnmuteNotifications;

  /// No description provided for @chatSwipeToCancel.
  ///
  /// In en, this message translates to:
  /// **'Swipe left to cancel'**
  String get chatSwipeToCancel;

  /// No description provided for @chatSwipeToCancelRtl.
  ///
  /// In en, this message translates to:
  /// **'Swipe right to cancel'**
  String get chatSwipeToCancelRtl;

  /// No description provided for @chatNoSearchResults.
  ///
  /// In en, this message translates to:
  /// **'No messages match your search'**
  String get chatNoSearchResults;

  /// No description provided for @chatMuted.
  ///
  /// In en, this message translates to:
  /// **'Muted'**
  String get chatMuted;

  /// No description provided for @chatMuteScope.
  ///
  /// In en, this message translates to:
  /// **'Silences message alerts inside the app only'**
  String get chatMuteScope;

  /// No description provided for @emoji.
  ///
  /// In en, this message translates to:
  /// **'Emoji'**
  String get emoji;

  /// No description provided for @openImage.
  ///
  /// In en, this message translates to:
  /// **'Open image'**
  String get openImage;

  /// No description provided for @downloadImage.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get downloadImage;

  /// No description provided for @imageDownloaded.
  ///
  /// In en, this message translates to:
  /// **'Saved to'**
  String get imageDownloaded;

  /// No description provided for @tapToStop.
  ///
  /// In en, this message translates to:
  /// **'Tap to stop'**
  String get tapToStop;

  /// No description provided for @customerLabel.
  ///
  /// In en, this message translates to:
  /// **'Customer'**
  String get customerLabel;

  /// No description provided for @chatPermissions.
  ///
  /// In en, this message translates to:
  /// **'Chat Permissions'**
  String get chatPermissions;

  /// No description provided for @chatPermissionsAdminSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Voice and media for all users'**
  String get chatPermissionsAdminSubtitle;

  /// No description provided for @chatGlobalPermissions.
  ///
  /// In en, this message translates to:
  /// **'Global chat features (for all users)'**
  String get chatGlobalPermissions;

  /// No description provided for @chatGlobalPermissionsHint.
  ///
  /// In en, this message translates to:
  /// **'When a feature is off, its button disappears from every support chat.'**
  String get chatGlobalPermissionsHint;

  /// No description provided for @chatVoiceEnabled.
  ///
  /// In en, this message translates to:
  /// **'Voice messages'**
  String get chatVoiceEnabled;

  /// No description provided for @chatVoiceEnabledHint.
  ///
  /// In en, this message translates to:
  /// **'Allow sending voice recordings in chat.'**
  String get chatVoiceEnabledHint;

  /// No description provided for @chatMediaEnabled.
  ///
  /// In en, this message translates to:
  /// **'Photos & videos'**
  String get chatMediaEnabled;

  /// No description provided for @chatMediaEnabledHint.
  ///
  /// In en, this message translates to:
  /// **'Allow sending images and videos in chat.'**
  String get chatMediaEnabledHint;

  /// No description provided for @chatSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get chatSaved;

  /// No description provided for @complaintNo.
  ///
  /// In en, this message translates to:
  /// **'Complaint No.'**
  String get complaintNo;

  /// No description provided for @startChat.
  ///
  /// In en, this message translates to:
  /// **'Start Chat'**
  String get startChat;

  /// No description provided for @newChat.
  ///
  /// In en, this message translates to:
  /// **'New Chat'**
  String get newChat;

  /// No description provided for @selectRecipient.
  ///
  /// In en, this message translates to:
  /// **'Select a member to chat with'**
  String get selectRecipient;

  /// No description provided for @noMembersFound.
  ///
  /// In en, this message translates to:
  /// **'No members found'**
  String get noMembersFound;

  /// No description provided for @chatOriginCustomer.
  ///
  /// In en, this message translates to:
  /// **'From customer'**
  String get chatOriginCustomer;

  /// No description provided for @chatOriginDriver.
  ///
  /// In en, this message translates to:
  /// **'From delivery'**
  String get chatOriginDriver;

  /// No description provided for @chatOriginAdmin.
  ///
  /// In en, this message translates to:
  /// **'From management'**
  String get chatOriginAdmin;

  /// No description provided for @chatOriginProvider.
  ///
  /// In en, this message translates to:
  /// **'Merchant (services)'**
  String get chatOriginProvider;

  /// No description provided for @originTag.
  ///
  /// In en, this message translates to:
  /// **'Opened by'**
  String get originTag;

  /// No description provided for @noSupportRooms.
  ///
  /// In en, this message translates to:
  /// **'No support chats'**
  String get noSupportRooms;

  /// No description provided for @startSupportChatDescription.
  ///
  /// In en, this message translates to:
  /// **'Start a conversation with the support team.'**
  String get startSupportChatDescription;

  /// No description provided for @editProfile.
  ///
  /// In en, this message translates to:
  /// **'Edit Profile'**
  String get editProfile;

  /// No description provided for @username.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get username;

  /// No description provided for @usernameInvalid.
  ///
  /// In en, this message translates to:
  /// **'Username must be 3-30 English letters, digits or underscores, not only digits'**
  String get usernameInvalid;

  /// No description provided for @usernameTaken.
  ///
  /// In en, this message translates to:
  /// **'This username is taken. Try another one.'**
  String get usernameTaken;

  /// No description provided for @changePhoto.
  ///
  /// In en, this message translates to:
  /// **'Change Photo'**
  String get changePhoto;

  /// No description provided for @chooseFromGallery.
  ///
  /// In en, this message translates to:
  /// **'Choose from Gallery'**
  String get chooseFromGallery;

  /// No description provided for @takePhoto.
  ///
  /// In en, this message translates to:
  /// **'Take Photo'**
  String get takePhoto;

  /// No description provided for @pushNotificationsTitle.
  ///
  /// In en, this message translates to:
  /// **'Push Notifications'**
  String get pushNotificationsTitle;

  /// No description provided for @connectedDevices.
  ///
  /// In en, this message translates to:
  /// **'Connected Devices'**
  String get connectedDevices;

  /// No description provided for @notificationTitle.
  ///
  /// In en, this message translates to:
  /// **'Notification Title'**
  String get notificationTitle;

  /// No description provided for @notificationBody.
  ///
  /// In en, this message translates to:
  /// **'Notification Message'**
  String get notificationBody;

  /// No description provided for @targetTopic.
  ///
  /// In en, this message translates to:
  /// **'Target Topic'**
  String get targetTopic;

  /// No description provided for @sendPushGuide.
  ///
  /// In en, this message translates to:
  /// **'Compose your message, then send it from the Firebase Console or with the copied command.'**
  String get sendPushGuide;

  /// No description provided for @copyCommand.
  ///
  /// In en, this message translates to:
  /// **'Copy FCM Command'**
  String get copyCommand;

  /// No description provided for @copiedToClipboard.
  ///
  /// In en, this message translates to:
  /// **'Command copied to clipboard'**
  String get copiedToClipboard;

  /// No description provided for @sendNotification.
  ///
  /// In en, this message translates to:
  /// **'Send Notification'**
  String get sendNotification;

  /// No description provided for @audience.
  ///
  /// In en, this message translates to:
  /// **'Target Audience'**
  String get audience;

  /// No description provided for @audienceAll.
  ///
  /// In en, this message translates to:
  /// **'All Users'**
  String get audienceAll;

  /// No description provided for @audienceCustomer.
  ///
  /// In en, this message translates to:
  /// **'Customers'**
  String get audienceCustomer;

  /// No description provided for @audienceDriver.
  ///
  /// In en, this message translates to:
  /// **'Drivers'**
  String get audienceDriver;

  /// No description provided for @audienceMerchant.
  ///
  /// In en, this message translates to:
  /// **'Merchants'**
  String get audienceMerchant;

  /// No description provided for @audienceAdmin.
  ///
  /// In en, this message translates to:
  /// **'Admins'**
  String get audienceAdmin;

  /// No description provided for @notificationType.
  ///
  /// In en, this message translates to:
  /// **'Notification Type'**
  String get notificationType;

  /// No description provided for @typeInfo.
  ///
  /// In en, this message translates to:
  /// **'Info'**
  String get typeInfo;

  /// No description provided for @typeWarning.
  ///
  /// In en, this message translates to:
  /// **'Warning'**
  String get typeWarning;

  /// No description provided for @typeSuccess.
  ///
  /// In en, this message translates to:
  /// **'Success'**
  String get typeSuccess;

  /// No description provided for @typeReminder.
  ///
  /// In en, this message translates to:
  /// **'Reminder'**
  String get typeReminder;

  /// No description provided for @deepLink.
  ///
  /// In en, this message translates to:
  /// **'Deep Link (optional)'**
  String get deepLink;

  /// No description provided for @sentToDevices.
  ///
  /// In en, this message translates to:
  /// **'Sent to {count} devices'**
  String sentToDevices(int count);

  /// No description provided for @sendFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to send notification'**
  String get sendFailed;

  /// No description provided for @loadDevicesFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load connected devices'**
  String get loadDevicesFailed;

  /// No description provided for @broadcastNote.
  ///
  /// In en, this message translates to:
  /// **'Instant in-app notification delivered in realtime to connected devices via Supabase Realtime'**
  String get broadcastNote;

  /// No description provided for @devicesOnline.
  ///
  /// In en, this message translates to:
  /// **'Online'**
  String get devicesOnline;

  /// No description provided for @devicesOffline.
  ///
  /// In en, this message translates to:
  /// **'Offline'**
  String get devicesOffline;

  /// No description provided for @devicesReceived.
  ///
  /// In en, this message translates to:
  /// **'Devices received'**
  String get devicesReceived;

  /// No description provided for @deleteAllNotifications.
  ///
  /// In en, this message translates to:
  /// **'Delete all'**
  String get deleteAllNotifications;

  /// No description provided for @deleteAllNotificationsConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete all notifications?'**
  String get deleteAllNotificationsConfirm;

  /// No description provided for @deleteNotification.
  ///
  /// In en, this message translates to:
  /// **'Delete notification'**
  String get deleteNotification;

  /// No description provided for @chat.
  ///
  /// In en, this message translates to:
  /// **'Chat'**
  String get chat;

  /// No description provided for @messagesTooltip.
  ///
  /// In en, this message translates to:
  /// **'Messages'**
  String get messagesTooltip;

  /// No description provided for @opTitle.
  ///
  /// In en, this message translates to:
  /// **'Payments'**
  String get opTitle;

  /// No description provided for @opOrderTotal.
  ///
  /// In en, this message translates to:
  /// **'Order total'**
  String get opOrderTotal;

  /// No description provided for @opDeposit.
  ///
  /// In en, this message translates to:
  /// **'Deposit requested'**
  String get opDeposit;

  /// No description provided for @opDepositNone.
  ///
  /// In en, this message translates to:
  /// **'No deposit requested'**
  String get opDepositNone;

  /// No description provided for @opPaid.
  ///
  /// In en, this message translates to:
  /// **'Paid'**
  String get opPaid;

  /// No description provided for @opPendingConfirm.
  ///
  /// In en, this message translates to:
  /// **'Waiting for confirmation'**
  String get opPendingConfirm;

  /// No description provided for @opRemaining.
  ///
  /// In en, this message translates to:
  /// **'Remaining'**
  String get opRemaining;

  /// No description provided for @opPayDeposit.
  ///
  /// In en, this message translates to:
  /// **'Pay deposit'**
  String get opPayDeposit;

  /// No description provided for @opPayRemaining.
  ///
  /// In en, this message translates to:
  /// **'Pay remaining'**
  String get opPayRemaining;

  /// No description provided for @opAmountSent.
  ///
  /// In en, this message translates to:
  /// **'Amount you sent'**
  String get opAmountSent;

  /// No description provided for @opSendTo.
  ///
  /// In en, this message translates to:
  /// **'Send the money to'**
  String get opSendTo;

  /// No description provided for @opNoMerchantAccount.
  ///
  /// In en, this message translates to:
  /// **'The merchant has not added payment details yet. Message them from Support or the order chat.'**
  String get opNoMerchantAccount;

  /// No description provided for @opSubmit.
  ///
  /// In en, this message translates to:
  /// **'I sent it'**
  String get opSubmit;

  /// No description provided for @opSubmitted.
  ///
  /// In en, this message translates to:
  /// **'Sent. The merchant will confirm it.'**
  String get opSubmitted;

  /// No description provided for @opStatusPending.
  ///
  /// In en, this message translates to:
  /// **'Waiting for the merchant'**
  String get opStatusPending;

  /// No description provided for @opStatusConfirmed.
  ///
  /// In en, this message translates to:
  /// **'Confirmed'**
  String get opStatusConfirmed;

  /// No description provided for @opStatusRejected.
  ///
  /// In en, this message translates to:
  /// **'Rejected'**
  String get opStatusRejected;

  /// No description provided for @opSetDeposit.
  ///
  /// In en, this message translates to:
  /// **'Request a deposit'**
  String get opSetDeposit;

  /// No description provided for @opPercent.
  ///
  /// In en, this message translates to:
  /// **'Percent'**
  String get opPercent;

  /// No description provided for @opFixedAmount.
  ///
  /// In en, this message translates to:
  /// **'Fixed amount'**
  String get opFixedAmount;

  /// No description provided for @opDepositSaved.
  ///
  /// In en, this message translates to:
  /// **'Deposit saved'**
  String get opDepositSaved;

  /// No description provided for @opConfirmReceived.
  ///
  /// In en, this message translates to:
  /// **'Confirm received'**
  String get opConfirmReceived;

  /// No description provided for @opReject.
  ///
  /// In en, this message translates to:
  /// **'Reject'**
  String get opReject;

  /// No description provided for @opRejectReason.
  ///
  /// In en, this message translates to:
  /// **'Reason (optional)'**
  String get opRejectReason;

  /// No description provided for @opViewProof.
  ///
  /// In en, this message translates to:
  /// **'View proof'**
  String get opViewProof;

  /// No description provided for @opMyAccounts.
  ///
  /// In en, this message translates to:
  /// **'Where customers pay you'**
  String get opMyAccounts;

  /// No description provided for @opAddAccount.
  ///
  /// In en, this message translates to:
  /// **'Add payment details'**
  String get opAddAccount;

  /// No description provided for @opNoAccounts.
  ///
  /// In en, this message translates to:
  /// **'No payment details yet. Add your InstaPay or Vodafone Cash number so customers know where to send the deposit.'**
  String get opNoAccounts;

  /// No description provided for @opPaymentsButton.
  ///
  /// In en, this message translates to:
  /// **'Payments'**
  String get opPaymentsButton;

  /// No description provided for @opAccountSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get opAccountSaved;

  /// No description provided for @opNoPayments.
  ///
  /// In en, this message translates to:
  /// **'No payments yet'**
  String get opNoPayments;

  /// No description provided for @topupNoReceiver.
  ///
  /// In en, this message translates to:
  /// **'Payment details for this method have not been added yet. Please choose another method or try again later.'**
  String get topupNoReceiver;

  /// No description provided for @topupSendToTitle.
  ///
  /// In en, this message translates to:
  /// **'Send the money to'**
  String get topupSendToTitle;

  /// No description provided for @shareMerchant.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get shareMerchant;

  /// No description provided for @deliveryFeeLabel.
  ///
  /// In en, this message translates to:
  /// **'Delivery fee'**
  String get deliveryFeeLabel;

  /// No description provided for @minimumOrderLabel.
  ///
  /// In en, this message translates to:
  /// **'Minimum order'**
  String get minimumOrderLabel;

  /// No description provided for @estimatedDelivery.
  ///
  /// In en, this message translates to:
  /// **'Estimated delivery'**
  String get estimatedDelivery;

  /// No description provided for @knowMore.
  ///
  /// In en, this message translates to:
  /// **'Know More'**
  String get knowMore;

  /// No description provided for @callNow.
  ///
  /// In en, this message translates to:
  /// **'Call Now'**
  String get callNow;

  /// No description provided for @getDirections.
  ///
  /// In en, this message translates to:
  /// **'Get Directions'**
  String get getDirections;

  /// No description provided for @similarMerchants.
  ///
  /// In en, this message translates to:
  /// **'Similar Merchants'**
  String get similarMerchants;

  /// No description provided for @noSimilarMerchants.
  ///
  /// In en, this message translates to:
  /// **'No similar merchants found'**
  String get noSimilarMerchants;

  /// No description provided for @businessInfo.
  ///
  /// In en, this message translates to:
  /// **'Business Info'**
  String get businessInfo;

  /// No description provided for @reviewPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Share your experience...'**
  String get reviewPlaceholder;

  /// No description provided for @searchInMerchant.
  ///
  /// In en, this message translates to:
  /// **'Search in {name}...'**
  String searchInMerchant(Object name);

  /// No description provided for @showingNProducts.
  ///
  /// In en, this message translates to:
  /// **'Showing {count} items'**
  String showingNProducts(Object count);

  /// No description provided for @noResultsInMerchant.
  ///
  /// In en, this message translates to:
  /// **'No results found'**
  String get noResultsInMerchant;

  /// No description provided for @discountPercent.
  ///
  /// In en, this message translates to:
  /// **'{percent}% off'**
  String discountPercent(Object percent);

  /// No description provided for @platformCredit.
  ///
  /// In en, this message translates to:
  /// **'Delwaqty gift'**
  String get platformCredit;

  /// No description provided for @platformCreditAutoApplied.
  ///
  /// In en, this message translates to:
  /// **'You have a Delwaqty gift of {amount} EGP. It is deducted automatically from this order.'**
  String platformCreditAutoApplied(Object amount);

  /// No description provided for @mostOrdered.
  ///
  /// In en, this message translates to:
  /// **'Most Ordered'**
  String get mostOrdered;

  /// No description provided for @addedToCart.
  ///
  /// In en, this message translates to:
  /// **'Added to cart'**
  String get addedToCart;

  /// No description provided for @options.
  ///
  /// In en, this message translates to:
  /// **'Options'**
  String get options;

  /// No description provided for @calories.
  ///
  /// In en, this message translates to:
  /// **'Calories'**
  String get calories;

  /// No description provided for @ingredients.
  ///
  /// In en, this message translates to:
  /// **'Ingredients'**
  String get ingredients;

  /// No description provided for @preparationTime.
  ///
  /// In en, this message translates to:
  /// **'Preparation Time'**
  String get preparationTime;

  /// No description provided for @warnings.
  ///
  /// In en, this message translates to:
  /// **'Warnings'**
  String get warnings;

  /// No description provided for @weight.
  ///
  /// In en, this message translates to:
  /// **'Weight'**
  String get weight;

  /// No description provided for @expiryDate.
  ///
  /// In en, this message translates to:
  /// **'Expiry Date'**
  String get expiryDate;

  /// No description provided for @storageInstructions.
  ///
  /// In en, this message translates to:
  /// **'Storage Instructions'**
  String get storageInstructions;

  /// No description provided for @allergens.
  ///
  /// In en, this message translates to:
  /// **'Allergens'**
  String get allergens;

  /// No description provided for @serviceDuration.
  ///
  /// In en, this message translates to:
  /// **'Service Duration'**
  String get serviceDuration;

  /// No description provided for @whatsIncluded.
  ///
  /// In en, this message translates to:
  /// **'What\'s Included'**
  String get whatsIncluded;

  /// No description provided for @biometricReason.
  ///
  /// In en, this message translates to:
  /// **'Authenticate with your fingerprint to continue'**
  String get biometricReason;

  /// No description provided for @biometricFailed.
  ///
  /// In en, this message translates to:
  /// **'Biometric authentication failed. Please try again.'**
  String get biometricFailed;

  /// No description provided for @biometricNotAvailable.
  ///
  /// In en, this message translates to:
  /// **'Biometric authentication is not available on this device'**
  String get biometricNotAvailable;

  /// No description provided for @biometricLogin.
  ///
  /// In en, this message translates to:
  /// **'Login with Fingerprint'**
  String get biometricLogin;

  /// No description provided for @biometricLoginDescription.
  ///
  /// In en, this message translates to:
  /// **'Use your fingerprint to quickly sign in'**
  String get biometricLoginDescription;

  /// No description provided for @fingerprintLogin.
  ///
  /// In en, this message translates to:
  /// **'Login with Fingerprint'**
  String get fingerprintLogin;

  /// No description provided for @fingerprintLoginDescription.
  ///
  /// In en, this message translates to:
  /// **'Use your fingerprint to quickly sign in'**
  String get fingerprintLoginDescription;

  /// No description provided for @enableFingerprint.
  ///
  /// In en, this message translates to:
  /// **'Enable Fingerprint Login'**
  String get enableFingerprint;

  /// No description provided for @fingerprintEnabled.
  ///
  /// In en, this message translates to:
  /// **'Fingerprint login enabled'**
  String get fingerprintEnabled;

  /// No description provided for @fingerprintDisabled.
  ///
  /// In en, this message translates to:
  /// **'Fingerprint login disabled'**
  String get fingerprintDisabled;

  /// No description provided for @enterPasswordForFingerprint.
  ///
  /// In en, this message translates to:
  /// **'Enter your password once to enable fingerprint login'**
  String get enterPasswordForFingerprint;

  /// No description provided for @enterEmailForFingerprint.
  ///
  /// In en, this message translates to:
  /// **'Enter your email first to use fingerprint login'**
  String get enterEmailForFingerprint;

  /// No description provided for @noBiometricAccountSaved.
  ///
  /// In en, this message translates to:
  /// **'No saved account has fingerprint login enabled. Sign in and enable it in Settings.'**
  String get noBiometricAccountSaved;

  /// No description provided for @biometricNotEnrolled.
  ///
  /// In en, this message translates to:
  /// **'No fingerprint is enrolled on this device. Add one in device Settings to use fingerprint login.'**
  String get biometricNotEnrolled;

  /// No description provided for @enableBiometricPromptTitle.
  ///
  /// In en, this message translates to:
  /// **'Enable fingerprint login?'**
  String get enableBiometricPromptTitle;

  /// No description provided for @enableBiometricPromptMessage.
  ///
  /// In en, this message translates to:
  /// **'Would you like to enable fingerprint login for next time?'**
  String get enableBiometricPromptMessage;

  /// No description provided for @enableBiometricConfirm.
  ///
  /// In en, this message translates to:
  /// **'Enable'**
  String get enableBiometricConfirm;

  /// No description provided for @enableBiometricLater.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get enableBiometricLater;

  /// No description provided for @biometricEnableFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not enable fingerprint login. Please try again.'**
  String get biometricEnableFailed;

  /// No description provided for @biometricStaleCredentials.
  ///
  /// In en, this message translates to:
  /// **'Biometric login failed. The saved login was reset for security. Please sign in with your email and password.'**
  String get biometricStaleCredentials;

  /// No description provided for @saveAccount.
  ///
  /// In en, this message translates to:
  /// **'Save account'**
  String get saveAccount;

  /// No description provided for @savedAccounts.
  ///
  /// In en, this message translates to:
  /// **'Saved accounts'**
  String get savedAccounts;

  /// No description provided for @savedAccountsHint.
  ///
  /// In en, this message translates to:
  /// **'Tap a saved account to sign in quickly'**
  String get savedAccountsHint;

  /// No description provided for @removeAccount.
  ///
  /// In en, this message translates to:
  /// **'Remove account'**
  String get removeAccount;

  /// No description provided for @removeSavedAccountConfirm.
  ///
  /// In en, this message translates to:
  /// **'Remove {email}? Fingerprint login for this account will also be disabled.'**
  String removeSavedAccountConfirm(Object email);

  /// No description provided for @accountSaved.
  ///
  /// In en, this message translates to:
  /// **'Account saved'**
  String get accountSaved;

  /// No description provided for @accountRemoved.
  ///
  /// In en, this message translates to:
  /// **'Account removed'**
  String get accountRemoved;

  /// No description provided for @selectAccountType.
  ///
  /// In en, this message translates to:
  /// **'Choose your account type'**
  String get selectAccountType;

  /// No description provided for @accountTypeDescription.
  ///
  /// In en, this message translates to:
  /// **'Select how you will use Delwaqty'**
  String get accountTypeDescription;

  /// No description provided for @userTypeCustomer.
  ///
  /// In en, this message translates to:
  /// **'Customer'**
  String get userTypeCustomer;

  /// No description provided for @userTypeCustomerDesc.
  ///
  /// In en, this message translates to:
  /// **'Order your food now'**
  String get userTypeCustomerDesc;

  /// No description provided for @userTypeMerchant.
  ///
  /// In en, this message translates to:
  /// **'Merchant'**
  String get userTypeMerchant;

  /// No description provided for @userTypeMerchantDesc.
  ///
  /// In en, this message translates to:
  /// **'Sell your products with Delwaqty'**
  String get userTypeMerchantDesc;

  /// No description provided for @userTypeDriver.
  ///
  /// In en, this message translates to:
  /// **'Delivery Driver'**
  String get userTypeDriver;

  /// No description provided for @userTypeDriverDesc.
  ///
  /// In en, this message translates to:
  /// **'Deliver orders and earn with Delwaqty'**
  String get userTypeDriverDesc;

  /// No description provided for @userTypeProvider.
  ///
  /// In en, this message translates to:
  /// **'Merchant'**
  String get userTypeProvider;

  /// No description provided for @userTypeProviderDesc.
  ///
  /// In en, this message translates to:
  /// **'Offer your services professionally'**
  String get userTypeProviderDesc;

  /// No description provided for @uploadIdCard.
  ///
  /// In en, this message translates to:
  /// **'Upload National ID'**
  String get uploadIdCard;

  /// No description provided for @uploadIdCardHint.
  ///
  /// In en, this message translates to:
  /// **'A clear photo of your national ID'**
  String get uploadIdCardHint;

  /// No description provided for @uploadTradeLicense.
  ///
  /// In en, this message translates to:
  /// **'Upload Trade License'**
  String get uploadTradeLicense;

  /// No description provided for @uploadTradeLicenseHint.
  ///
  /// In en, this message translates to:
  /// **'A clear photo of your trade license'**
  String get uploadTradeLicenseHint;

  /// No description provided for @uploadDrivingLicenseHint.
  ///
  /// In en, this message translates to:
  /// **'A clear photo of your driving license'**
  String get uploadDrivingLicenseHint;

  /// No description provided for @uploadProfilePhoto.
  ///
  /// In en, this message translates to:
  /// **'Upload Personal Photo'**
  String get uploadProfilePhoto;

  /// No description provided for @uploadProfilePhotoHint.
  ///
  /// In en, this message translates to:
  /// **'A recent personal photo'**
  String get uploadProfilePhotoHint;

  /// No description provided for @camera.
  ///
  /// In en, this message translates to:
  /// **'Camera'**
  String get camera;

  /// No description provided for @documentsRequired.
  ///
  /// In en, this message translates to:
  /// **'ID and personal photo are required for this account type'**
  String get documentsRequired;

  /// No description provided for @verificationPendingTitle.
  ///
  /// In en, this message translates to:
  /// **'Account Under Review'**
  String get verificationPendingTitle;

  /// No description provided for @verificationPendingMessage.
  ///
  /// In en, this message translates to:
  /// **'Your account is under review by the administration, please wait.'**
  String get verificationPendingMessage;

  /// No description provided for @verificationApproved.
  ///
  /// In en, this message translates to:
  /// **'Approved'**
  String get verificationApproved;

  /// No description provided for @verificationRejected.
  ///
  /// In en, this message translates to:
  /// **'Rejected'**
  String get verificationRejected;

  /// No description provided for @adminVerifications.
  ///
  /// In en, this message translates to:
  /// **'Verifications'**
  String get adminVerifications;

  /// No description provided for @verificationRequests.
  ///
  /// In en, this message translates to:
  /// **'Verification Requests'**
  String get verificationRequests;

  /// No description provided for @approve.
  ///
  /// In en, this message translates to:
  /// **'Approve'**
  String get approve;

  /// No description provided for @noVerificationRequests.
  ///
  /// In en, this message translates to:
  /// **'No pending verification requests'**
  String get noVerificationRequests;

  /// No description provided for @viewDocument.
  ///
  /// In en, this message translates to:
  /// **'View Document'**
  String get viewDocument;

  /// No description provided for @confirmApproveVerification.
  ///
  /// In en, this message translates to:
  /// **'Approve this verification request?'**
  String get confirmApproveVerification;

  /// No description provided for @confirmRejectVerification.
  ///
  /// In en, this message translates to:
  /// **'Reject this verification request?'**
  String get confirmRejectVerification;

  /// No description provided for @approvalSuccessful.
  ///
  /// In en, this message translates to:
  /// **'Account approved'**
  String get approvalSuccessful;

  /// No description provided for @rejectionSuccessful.
  ///
  /// In en, this message translates to:
  /// **'Account rejected'**
  String get rejectionSuccessful;

  /// No description provided for @verificationDecisionFailed.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get verificationDecisionFailed;

  /// No description provided for @idCard.
  ///
  /// In en, this message translates to:
  /// **'National ID'**
  String get idCard;

  /// No description provided for @emailConfirmationTitle.
  ///
  /// In en, this message translates to:
  /// **'Check your email'**
  String get emailConfirmationTitle;

  /// No description provided for @emailVerifiedTitle.
  ///
  /// In en, this message translates to:
  /// **'Your email is confirmed'**
  String get emailVerifiedTitle;

  /// No description provided for @emailVerifiedBody.
  ///
  /// In en, this message translates to:
  /// **'Thank you! Your email has been successfully confirmed and your account is now activated. You can now sign in and enjoy all Delwaqty services.'**
  String get emailVerifiedBody;

  /// No description provided for @emailVerifiedOk.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get emailVerifiedOk;

  /// No description provided for @emailNotConfirmed.
  ///
  /// In en, this message translates to:
  /// **'Your email is not confirmed yet. Check your inbox and tap the activation link we sent. Need it again?'**
  String get emailNotConfirmed;

  /// No description provided for @resendActivationEmail.
  ///
  /// In en, this message translates to:
  /// **'Resend activation email'**
  String get resendActivationEmail;

  /// No description provided for @documentsSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Complete your verification'**
  String get documentsSectionTitle;

  /// No description provided for @documentsSectionMessage.
  ///
  /// In en, this message translates to:
  /// **'Upload your documents to submit your account for review.'**
  String get documentsSectionMessage;

  /// No description provided for @submitDocuments.
  ///
  /// In en, this message translates to:
  /// **'Submit Documents'**
  String get submitDocuments;

  /// No description provided for @documentsUploaded.
  ///
  /// In en, this message translates to:
  /// **'Documents uploaded successfully'**
  String get documentsUploaded;

  /// No description provided for @documentsUploadFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to upload documents. Please try again.'**
  String get documentsUploadFailed;

  /// No description provided for @selectRegion.
  ///
  /// In en, this message translates to:
  /// **'Select your region'**
  String get selectRegion;

  /// No description provided for @regionSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search governorates, centers, villages'**
  String get regionSearchHint;

  /// No description provided for @regions.
  ///
  /// In en, this message translates to:
  /// **'Regions'**
  String get regions;

  /// No description provided for @regionSaved.
  ///
  /// In en, this message translates to:
  /// **'Region saved'**
  String get regionSaved;

  /// No description provided for @regionSelectionFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save region'**
  String get regionSelectionFailed;

  /// No description provided for @regionUnavailable.
  ///
  /// In en, this message translates to:
  /// **'That area is no longer available. Pick another one.'**
  String get regionUnavailable;

  /// No description provided for @selectPlace.
  ///
  /// In en, this message translates to:
  /// **'Select this place'**
  String get selectPlace;

  /// No description provided for @allOfEgypt.
  ///
  /// In en, this message translates to:
  /// **'All Egypt'**
  String get allOfEgypt;

  /// No description provided for @storefrontLocationRequired.
  ///
  /// In en, this message translates to:
  /// **'Set your store location on the map first, then save.'**
  String get storefrontLocationRequired;

  /// No description provided for @storefrontNoLocationBody.
  ///
  /// In en, this message translates to:
  /// **'Customers near you can\'t find your store. Set its place on the map from the Storefront page.'**
  String get storefrontNoLocationBody;

  /// No description provided for @storefrontNoLocationTitle.
  ///
  /// In en, this message translates to:
  /// **'Your store has no location yet'**
  String get storefrontNoLocationTitle;

  /// No description provided for @subRegionsEmpty.
  ///
  /// In en, this message translates to:
  /// **'There are no sub-regions under this place'**
  String get subRegionsEmpty;

  /// No description provided for @regionDistrict.
  ///
  /// In en, this message translates to:
  /// **'District'**
  String get regionDistrict;

  /// No description provided for @regionCity.
  ///
  /// In en, this message translates to:
  /// **'City'**
  String get regionCity;

  /// No description provided for @regionNewCity.
  ///
  /// In en, this message translates to:
  /// **'New city'**
  String get regionNewCity;

  /// No description provided for @regionArea.
  ///
  /// In en, this message translates to:
  /// **'Area'**
  String get regionArea;

  /// No description provided for @notificationToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get notificationToday;

  /// No description provided for @notificationYesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get notificationYesterday;

  /// No description provided for @notificationOlder.
  ///
  /// In en, this message translates to:
  /// **'Older'**
  String get notificationOlder;

  /// No description provided for @notificationPriorityHigh.
  ///
  /// In en, this message translates to:
  /// **'High'**
  String get notificationPriorityHigh;

  /// No description provided for @loadMore.
  ///
  /// In en, this message translates to:
  /// **'Load more'**
  String get loadMore;

  /// No description provided for @campaignTitle.
  ///
  /// In en, this message translates to:
  /// **'Campaign'**
  String get campaignTitle;

  /// No description provided for @campaignNotFound.
  ///
  /// In en, this message translates to:
  /// **'Campaign not found'**
  String get campaignNotFound;

  /// No description provided for @campaignStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get campaignStatus;

  /// No description provided for @campaignType.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get campaignType;

  /// No description provided for @campaignDates.
  ///
  /// In en, this message translates to:
  /// **'Dates'**
  String get campaignDates;

  /// No description provided for @campaignDescription.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get campaignDescription;

  /// No description provided for @adminCommandCenter.
  ///
  /// In en, this message translates to:
  /// **'Command Center'**
  String get adminCommandCenter;

  /// No description provided for @adminMembers.
  ///
  /// In en, this message translates to:
  /// **'Members'**
  String get adminMembers;

  /// No description provided for @adminUsersPage.
  ///
  /// In en, this message translates to:
  /// **'Users'**
  String get adminUsersPage;

  /// No description provided for @adminMerchants.
  ///
  /// In en, this message translates to:
  /// **'Merchants'**
  String get adminMerchants;

  /// No description provided for @adminDrivers.
  ///
  /// In en, this message translates to:
  /// **'Drivers'**
  String get adminDrivers;

  /// No description provided for @permOrdersView.
  ///
  /// In en, this message translates to:
  /// **'View orders'**
  String get permOrdersView;

  /// No description provided for @permOrdersManage.
  ///
  /// In en, this message translates to:
  /// **'Manage orders'**
  String get permOrdersManage;

  /// No description provided for @adminOrdersPage.
  ///
  /// In en, this message translates to:
  /// **'Orders'**
  String get adminOrdersPage;

  /// No description provided for @adminDeliveries.
  ///
  /// In en, this message translates to:
  /// **'Deliveries'**
  String get adminDeliveries;

  /// No description provided for @adminEscalations.
  ///
  /// In en, this message translates to:
  /// **'Escalations'**
  String get adminEscalations;

  /// No description provided for @adminFinancialCenter.
  ///
  /// In en, this message translates to:
  /// **'Financial Center'**
  String get adminFinancialCenter;

  /// No description provided for @adminTransactionLedger.
  ///
  /// In en, this message translates to:
  /// **'Transaction Ledger'**
  String get adminTransactionLedger;

  /// No description provided for @adminWalletIntelligence.
  ///
  /// In en, this message translates to:
  /// **'Wallet Intelligence'**
  String get adminWalletIntelligence;

  /// No description provided for @adminServicePerformance.
  ///
  /// In en, this message translates to:
  /// **'Service Performance'**
  String get adminServicePerformance;

  /// No description provided for @adminServices.
  ///
  /// In en, this message translates to:
  /// **'Services'**
  String get adminServices;

  /// No description provided for @adminServiceCompletion.
  ///
  /// In en, this message translates to:
  /// **'Service Completion'**
  String get adminServiceCompletion;

  /// No description provided for @adminSLA.
  ///
  /// In en, this message translates to:
  /// **'SLA Adherence'**
  String get adminSLA;

  /// No description provided for @adminServicePerformancePending.
  ///
  /// In en, this message translates to:
  /// **'Service performance data pending'**
  String get adminServicePerformancePending;

  /// No description provided for @adminSLAPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'SLA data pending'**
  String get adminSLAPlaceholder;

  /// No description provided for @adminServiceCompletionPending.
  ///
  /// In en, this message translates to:
  /// **'Service completion data pending'**
  String get adminServiceCompletionPending;

  /// No description provided for @adminAnalytics.
  ///
  /// In en, this message translates to:
  /// **'Analytics'**
  String get adminAnalytics;

  /// No description provided for @adminPushNotifications.
  ///
  /// In en, this message translates to:
  /// **'Push Notifications'**
  String get adminPushNotifications;

  /// No description provided for @adminDeliveryIntelligence.
  ///
  /// In en, this message translates to:
  /// **'Delivery Intelligence'**
  String get adminDeliveryIntelligence;

  /// No description provided for @adminMerchantIntelligence.
  ///
  /// In en, this message translates to:
  /// **'Merchant Intelligence'**
  String get adminMerchantIntelligence;

  /// No description provided for @adminProviderIntelligence.
  ///
  /// In en, this message translates to:
  /// **'Merchant Intelligence'**
  String get adminProviderIntelligence;

  /// No description provided for @adminSettingsPage.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get adminSettingsPage;

  /// No description provided for @adminSettingsMenu.
  ///
  /// In en, this message translates to:
  /// **'Settings Menu'**
  String get adminSettingsMenu;

  /// No description provided for @adminPlatformConfig.
  ///
  /// In en, this message translates to:
  /// **'Platform Settings'**
  String get adminPlatformConfig;

  /// No description provided for @adminMore.
  ///
  /// In en, this message translates to:
  /// **'Actions'**
  String get adminMore;

  /// No description provided for @adminQuickActions.
  ///
  /// In en, this message translates to:
  /// **'Quick Actions'**
  String get adminQuickActions;

  /// No description provided for @adminOperationsSection.
  ///
  /// In en, this message translates to:
  /// **'Operations'**
  String get adminOperationsSection;

  /// No description provided for @adminSupportSection.
  ///
  /// In en, this message translates to:
  /// **'Support'**
  String get adminSupportSection;

  /// No description provided for @adminFinancialSection.
  ///
  /// In en, this message translates to:
  /// **'Financial'**
  String get adminFinancialSection;

  /// No description provided for @adminMarketingSection.
  ///
  /// In en, this message translates to:
  /// **'Marketing'**
  String get adminMarketingSection;

  /// No description provided for @adminAdvancedSection.
  ///
  /// In en, this message translates to:
  /// **'Advanced'**
  String get adminAdvancedSection;

  /// No description provided for @adminCollapse.
  ///
  /// In en, this message translates to:
  /// **'Collapse admin menu'**
  String get adminCollapse;

  /// No description provided for @adminExpand.
  ///
  /// In en, this message translates to:
  /// **'Expand admin menu'**
  String get adminExpand;

  /// No description provided for @adminLeadershipSection.
  ///
  /// In en, this message translates to:
  /// **'Leadership'**
  String get adminLeadershipSection;

  /// No description provided for @adminMembersSection.
  ///
  /// In en, this message translates to:
  /// **'Members'**
  String get adminMembersSection;

  /// No description provided for @adminPlatformSection.
  ///
  /// In en, this message translates to:
  /// **'Platform'**
  String get adminPlatformSection;

  /// No description provided for @adminAdministrationSection.
  ///
  /// In en, this message translates to:
  /// **'Administration'**
  String get adminAdministrationSection;

  /// No description provided for @adminSettingsGroupSection.
  ///
  /// In en, this message translates to:
  /// **'Admin Settings'**
  String get adminSettingsGroupSection;

  /// No description provided for @adminShellMenu.
  ///
  /// In en, this message translates to:
  /// **'Admin menu'**
  String get adminShellMenu;

  /// No description provided for @adminCommissions.
  ///
  /// In en, this message translates to:
  /// **'Commissions'**
  String get adminCommissions;

  /// No description provided for @adminCommissionManagement.
  ///
  /// In en, this message translates to:
  /// **'Commissions'**
  String get adminCommissionManagement;

  /// No description provided for @adminCommissionManagementDesc.
  ///
  /// In en, this message translates to:
  /// **'Configure the active commission rules for every account type, service type and service category'**
  String get adminCommissionManagementDesc;

  /// No description provided for @adminApprovals.
  ///
  /// In en, this message translates to:
  /// **'Approvals'**
  String get adminApprovals;

  /// No description provided for @adminApprovalsCenter.
  ///
  /// In en, this message translates to:
  /// **'Approval Center'**
  String get adminApprovalsCenter;

  /// No description provided for @adminApprovalsCenterDesc.
  ///
  /// In en, this message translates to:
  /// **'Decide pending admin, member deletion, sanction, campaign and configuration approval requests'**
  String get adminApprovalsCenterDesc;

  /// No description provided for @adminPersonalSettings.
  ///
  /// In en, this message translates to:
  /// **'Personal Settings'**
  String get adminPersonalSettings;

  /// No description provided for @adminPersonalSettingsDesc.
  ///
  /// In en, this message translates to:
  /// **'Preferences stored on this device'**
  String get adminPersonalSettingsDesc;

  /// No description provided for @adminGlobalSettings.
  ///
  /// In en, this message translates to:
  /// **'Global Platform Settings'**
  String get adminGlobalSettings;

  /// No description provided for @adminGlobalSettingsDesc.
  ///
  /// In en, this message translates to:
  /// **'Platform-wide configuration that affects every admin'**
  String get adminGlobalSettingsDesc;

  /// No description provided for @adminLanguage.
  ///
  /// In en, this message translates to:
  /// **'Admin Language'**
  String get adminLanguage;

  /// No description provided for @adminLanguageDesc.
  ///
  /// In en, this message translates to:
  /// **'Independent from the app language. Arabic by default'**
  String get adminLanguageDesc;

  /// No description provided for @commissionAccountGroup.
  ///
  /// In en, this message translates to:
  /// **'Account Types'**
  String get commissionAccountGroup;

  /// No description provided for @commissionServiceTypeGroup.
  ///
  /// In en, this message translates to:
  /// **'Service Types'**
  String get commissionServiceTypeGroup;

  /// No description provided for @commissionServiceTypeCourier.
  ///
  /// In en, this message translates to:
  /// **'Courier'**
  String get commissionServiceTypeCourier;

  /// No description provided for @commissionServiceTypeDocumentDelivery.
  ///
  /// In en, this message translates to:
  /// **'Document delivery'**
  String get commissionServiceTypeDocumentDelivery;

  /// No description provided for @commissionServiceTypeFlowerDelivery.
  ///
  /// In en, this message translates to:
  /// **'Flower delivery'**
  String get commissionServiceTypeFlowerDelivery;

  /// No description provided for @commissionServiceTypeFoodDelivery.
  ///
  /// In en, this message translates to:
  /// **'Food delivery'**
  String get commissionServiceTypeFoodDelivery;

  /// No description provided for @commissionServiceTypeGroceryDelivery.
  ///
  /// In en, this message translates to:
  /// **'Grocery delivery'**
  String get commissionServiceTypeGroceryDelivery;

  /// No description provided for @commissionServiceTypeMarketplaceDelivery.
  ///
  /// In en, this message translates to:
  /// **'Marketplace delivery'**
  String get commissionServiceTypeMarketplaceDelivery;

  /// No description provided for @commissionServiceTypePackageDelivery.
  ///
  /// In en, this message translates to:
  /// **'Package delivery'**
  String get commissionServiceTypePackageDelivery;

  /// No description provided for @commissionServiceTypeRetailDelivery.
  ///
  /// In en, this message translates to:
  /// **'Retail delivery'**
  String get commissionServiceTypeRetailDelivery;

  /// No description provided for @commissionServiceTypeRide.
  ///
  /// In en, this message translates to:
  /// **'Ride'**
  String get commissionServiceTypeRide;

  /// No description provided for @commissionServiceCategoryGroup.
  ///
  /// In en, this message translates to:
  /// **'Service Categories'**
  String get commissionServiceCategoryGroup;

  /// No description provided for @commissionChange.
  ///
  /// In en, this message translates to:
  /// **'Change rate'**
  String get commissionChange;

  /// No description provided for @commissionNewRate.
  ///
  /// In en, this message translates to:
  /// **'New rate (%)'**
  String get commissionNewRate;

  /// No description provided for @commissionRateHint.
  ///
  /// In en, this message translates to:
  /// **'Rate between 0 and 50'**
  String get commissionRateHint;

  /// No description provided for @commissionSave.
  ///
  /// In en, this message translates to:
  /// **'Save rate'**
  String get commissionSave;

  /// No description provided for @commissionRateUpdated.
  ///
  /// In en, this message translates to:
  /// **'Commission rate updated'**
  String get commissionRateUpdated;

  /// No description provided for @commissionRateFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to update commission rate'**
  String get commissionRateFailed;

  /// No description provided for @commissionEffectiveFrom.
  ///
  /// In en, this message translates to:
  /// **'Effective from'**
  String get commissionEffectiveFrom;

  /// No description provided for @commissionScheduled.
  ///
  /// In en, this message translates to:
  /// **'Scheduled: {rate}% from {date}'**
  String commissionScheduled(String rate, String date);

  /// No description provided for @commissionNoExpiry.
  ///
  /// In en, this message translates to:
  /// **'No expiry'**
  String get commissionNoExpiry;

  /// No description provided for @commissionActive.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get commissionActive;

  /// No description provided for @commissionHistory.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get commissionHistory;

  /// No description provided for @commissionAccountCustomer.
  ///
  /// In en, this message translates to:
  /// **'Customers'**
  String get commissionAccountCustomer;

  /// No description provided for @commissionAccountAdmin.
  ///
  /// In en, this message translates to:
  /// **'Platform staff'**
  String get commissionAccountAdmin;

  /// No description provided for @commissionAccountDriver.
  ///
  /// In en, this message translates to:
  /// **'Drivers'**
  String get commissionAccountDriver;

  /// No description provided for @commissionAccountProvider.
  ///
  /// In en, this message translates to:
  /// **'Merchants'**
  String get commissionAccountProvider;

  /// No description provided for @commissionAccountMerchant.
  ///
  /// In en, this message translates to:
  /// **'Merchants'**
  String get commissionAccountMerchant;

  /// No description provided for @commissionCategoryRestaurant.
  ///
  /// In en, this message translates to:
  /// **'Restaurants'**
  String get commissionCategoryRestaurant;

  /// No description provided for @commissionCategoryGrocery.
  ///
  /// In en, this message translates to:
  /// **'Groceries'**
  String get commissionCategoryGrocery;

  /// No description provided for @commissionCategoryMarketplace.
  ///
  /// In en, this message translates to:
  /// **'Marketplace'**
  String get commissionCategoryMarketplace;

  /// No description provided for @commissionCategoryPlumbing.
  ///
  /// In en, this message translates to:
  /// **'Plumbing'**
  String get commissionCategoryPlumbing;

  /// No description provided for @commissionCategoryElectrical.
  ///
  /// In en, this message translates to:
  /// **'Electrical'**
  String get commissionCategoryElectrical;

  /// No description provided for @commissionCategoryCleaning.
  ///
  /// In en, this message translates to:
  /// **'Cleaning'**
  String get commissionCategoryCleaning;

  /// No description provided for @approvalRequest.
  ///
  /// In en, this message translates to:
  /// **'Approval Request'**
  String get approvalRequest;

  /// No description provided for @approvalRequests.
  ///
  /// In en, this message translates to:
  /// **'Approval Requests'**
  String get approvalRequests;

  /// No description provided for @approvalDecide.
  ///
  /// In en, this message translates to:
  /// **'Decide'**
  String get approvalDecide;

  /// No description provided for @approveRequest.
  ///
  /// In en, this message translates to:
  /// **'Approve'**
  String get approveRequest;

  /// No description provided for @rejectRequest.
  ///
  /// In en, this message translates to:
  /// **'Reject'**
  String get rejectRequest;

  /// No description provided for @rejectionReasonHint.
  ///
  /// In en, this message translates to:
  /// **'Rejection requires a reason'**
  String get rejectionReasonHint;

  /// No description provided for @approvalApproved.
  ///
  /// In en, this message translates to:
  /// **'Approved'**
  String get approvalApproved;

  /// No description provided for @approvalRejected.
  ///
  /// In en, this message translates to:
  /// **'Rejected'**
  String get approvalRejected;

  /// No description provided for @approvalPending.
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get approvalPending;

  /// No description provided for @approvalRequestApproved.
  ///
  /// In en, this message translates to:
  /// **'Request approved'**
  String get approvalRequestApproved;

  /// No description provided for @approvalRequestRejected.
  ///
  /// In en, this message translates to:
  /// **'Request rejected'**
  String get approvalRequestRejected;

  /// No description provided for @approvalConfirmApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve this request?'**
  String get approvalConfirmApprove;

  /// No description provided for @approvalConfirmReject.
  ///
  /// In en, this message translates to:
  /// **'Reject this request?'**
  String get approvalConfirmReject;

  /// No description provided for @approvalDecisionFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to decide request'**
  String get approvalDecisionFailed;

  /// No description provided for @requestedBy.
  ///
  /// In en, this message translates to:
  /// **'Requested by'**
  String get requestedBy;

  /// No description provided for @requester.
  ///
  /// In en, this message translates to:
  /// **'Requester'**
  String get requester;

  /// No description provided for @reason.
  ///
  /// In en, this message translates to:
  /// **'Reason'**
  String get reason;

  /// No description provided for @noPendingApprovals.
  ///
  /// In en, this message translates to:
  /// **'No pending approval requests'**
  String get noPendingApprovals;

  /// No description provided for @reqTypeAdminCreate.
  ///
  /// In en, this message translates to:
  /// **'Create admin'**
  String get reqTypeAdminCreate;

  /// No description provided for @reqTypeAdminRole.
  ///
  /// In en, this message translates to:
  /// **'Admin role change'**
  String get reqTypeAdminRole;

  /// No description provided for @reqTypeAdminRegion.
  ///
  /// In en, this message translates to:
  /// **'Admin region change'**
  String get reqTypeAdminRegion;

  /// No description provided for @reqTypeAdminSupervisor.
  ///
  /// In en, this message translates to:
  /// **'Supervisor change'**
  String get reqTypeAdminSupervisor;

  /// No description provided for @reqTypeAdminDeactivate.
  ///
  /// In en, this message translates to:
  /// **'Deactivate admin'**
  String get reqTypeAdminDeactivate;

  /// No description provided for @reqTypeCampaign.
  ///
  /// In en, this message translates to:
  /// **'Campaign approval'**
  String get reqTypeCampaign;

  /// No description provided for @reqTypeMemberBan.
  ///
  /// In en, this message translates to:
  /// **'Member ban'**
  String get reqTypeMemberBan;

  /// No description provided for @reqTypeMemberDelete.
  ///
  /// In en, this message translates to:
  /// **'Member deletion'**
  String get reqTypeMemberDelete;

  /// No description provided for @reqTypeOfferApprove.
  ///
  /// In en, this message translates to:
  /// **'Offer approval'**
  String get reqTypeOfferApprove;

  /// No description provided for @reqTypeOfferPublish.
  ///
  /// In en, this message translates to:
  /// **'Offer publish'**
  String get reqTypeOfferPublish;

  /// No description provided for @reqTypeRewardConfig.
  ///
  /// In en, this message translates to:
  /// **'Rewards config change'**
  String get reqTypeRewardConfig;

  /// No description provided for @periodToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get periodToday;

  /// No description provided for @periodWeek.
  ///
  /// In en, this message translates to:
  /// **'This week'**
  String get periodWeek;

  /// No description provided for @periodMonth.
  ///
  /// In en, this message translates to:
  /// **'This month'**
  String get periodMonth;

  /// No description provided for @periodQuarter.
  ///
  /// In en, this message translates to:
  /// **'This quarter'**
  String get periodQuarter;

  /// No description provided for @periodAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get periodAll;

  /// No description provided for @dashGroupPlatform.
  ///
  /// In en, this message translates to:
  /// **'Platform'**
  String get dashGroupPlatform;

  /// No description provided for @dashGroupOperations.
  ///
  /// In en, this message translates to:
  /// **'Operations'**
  String get dashGroupOperations;

  /// No description provided for @dashGroupFinancial.
  ///
  /// In en, this message translates to:
  /// **'Financial'**
  String get dashGroupFinancial;

  /// No description provided for @dashGroupRisk.
  ///
  /// In en, this message translates to:
  /// **'Risk'**
  String get dashGroupRisk;

  /// No description provided for @kpiTotalUsers.
  ///
  /// In en, this message translates to:
  /// **'Total users'**
  String get kpiTotalUsers;

  /// No description provided for @kpiActiveMerchants.
  ///
  /// In en, this message translates to:
  /// **'Active merchants'**
  String get kpiActiveMerchants;

  /// No description provided for @kpiOnlineDrivers.
  ///
  /// In en, this message translates to:
  /// **'Online drivers'**
  String get kpiOnlineDrivers;

  /// No description provided for @kpiPendingVerification.
  ///
  /// In en, this message translates to:
  /// **'Pending verifications'**
  String get kpiPendingVerification;

  /// No description provided for @kpiTotalOrders.
  ///
  /// In en, this message translates to:
  /// **'Total orders'**
  String get kpiTotalOrders;

  /// No description provided for @kpiOpenComplaints.
  ///
  /// In en, this message translates to:
  /// **'Open complaints'**
  String get kpiOpenComplaints;

  /// No description provided for @kpiActiveSanctions.
  ///
  /// In en, this message translates to:
  /// **'Active sanctions'**
  String get kpiActiveSanctions;

  /// No description provided for @kpiTotalGmv.
  ///
  /// In en, this message translates to:
  /// **'Total GMV'**
  String get kpiTotalGmv;

  /// No description provided for @kpiPlatformCommission.
  ///
  /// In en, this message translates to:
  /// **'Platform commission'**
  String get kpiPlatformCommission;

  /// No description provided for @kpiWalletLiability.
  ///
  /// In en, this message translates to:
  /// **'Wallet liability'**
  String get kpiWalletLiability;

  /// No description provided for @kpiPaymentFailures.
  ///
  /// In en, this message translates to:
  /// **'Payment failures'**
  String get kpiPaymentFailures;

  /// No description provided for @kpiPendingWithdrawals.
  ///
  /// In en, this message translates to:
  /// **'Pending withdrawals'**
  String get kpiPendingWithdrawals;

  /// No description provided for @kpiCancelledOrders.
  ///
  /// In en, this message translates to:
  /// **'Cancelled orders'**
  String get kpiCancelledOrders;

  /// No description provided for @kpiPendingOrders.
  ///
  /// In en, this message translates to:
  /// **'Pending orders'**
  String get kpiPendingOrders;

  /// No description provided for @revenueGmv.
  ///
  /// In en, this message translates to:
  /// **'Total GMV'**
  String get revenueGmv;

  /// No description provided for @revenuePlatformCommission.
  ///
  /// In en, this message translates to:
  /// **'Platform commission'**
  String get revenuePlatformCommission;

  /// No description provided for @revenueDeliveryGmv.
  ///
  /// In en, this message translates to:
  /// **'Deliveries GMV'**
  String get revenueDeliveryGmv;

  /// No description provided for @operationalAlertsTitle.
  ///
  /// In en, this message translates to:
  /// **'Operational alerts'**
  String get operationalAlertsTitle;

  /// No description provided for @noOperationalAlerts.
  ///
  /// In en, this message translates to:
  /// **'No alerts'**
  String get noOperationalAlerts;

  /// No description provided for @platformHealthy.
  ///
  /// In en, this message translates to:
  /// **'The platform is operating normally'**
  String get platformHealthy;

  /// No description provided for @allGovernorates.
  ///
  /// In en, this message translates to:
  /// **'All governorates'**
  String get allGovernorates;

  /// No description provided for @weeksAgo.
  ///
  /// In en, this message translates to:
  /// **'w ago'**
  String get weeksAgo;

  /// No description provided for @recentActivityTitle.
  ///
  /// In en, this message translates to:
  /// **'Recent activity'**
  String get recentActivityTitle;

  /// No description provided for @memberNotFound.
  ///
  /// In en, this message translates to:
  /// **'Member not found'**
  String get memberNotFound;

  /// No description provided for @memberNotFoundMessage.
  ///
  /// In en, this message translates to:
  /// **'This member does not exist or you lack access.'**
  String get memberNotFoundMessage;

  /// No description provided for @unnamed.
  ///
  /// In en, this message translates to:
  /// **'Unnamed'**
  String get unnamed;

  /// No description provided for @onlineBadge.
  ///
  /// In en, this message translates to:
  /// **'online'**
  String get onlineBadge;

  /// No description provided for @lastSeenLabel.
  ///
  /// In en, this message translates to:
  /// **'Last seen: {time}'**
  String lastSeenLabel(Object time);

  /// No description provided for @identitySection.
  ///
  /// In en, this message translates to:
  /// **'Identity'**
  String get identitySection;

  /// No description provided for @userTypeLabel.
  ///
  /// In en, this message translates to:
  /// **'User Type'**
  String get userTypeLabel;

  /// No description provided for @avatarUrl.
  ///
  /// In en, this message translates to:
  /// **'Avatar URL'**
  String get avatarUrl;

  /// No description provided for @tradeLicense.
  ///
  /// In en, this message translates to:
  /// **'Trade License'**
  String get tradeLicense;

  /// No description provided for @verificationSection.
  ///
  /// In en, this message translates to:
  /// **'Verification'**
  String get verificationSection;

  /// No description provided for @failedToLoad.
  ///
  /// In en, this message translates to:
  /// **'Failed to load'**
  String get failedToLoad;

  /// No description provided for @noVerificationAttempts.
  ///
  /// In en, this message translates to:
  /// **'No verification attempts'**
  String get noVerificationAttempts;

  /// No description provided for @attempts.
  ///
  /// In en, this message translates to:
  /// **'Attempts'**
  String get attempts;

  /// No description provided for @reviewedBy.
  ///
  /// In en, this message translates to:
  /// **'Reviewed By'**
  String get reviewedBy;

  /// No description provided for @approveVerification.
  ///
  /// In en, this message translates to:
  /// **'Approve Verification'**
  String get approveVerification;

  /// No description provided for @rejectVerification.
  ///
  /// In en, this message translates to:
  /// **'Reject Verification'**
  String get rejectVerification;

  /// No description provided for @approvalNote.
  ///
  /// In en, this message translates to:
  /// **'Optional approval note'**
  String get approvalNote;

  /// No description provided for @rejectionReasonRequired.
  ///
  /// In en, this message translates to:
  /// **'Rejection reason *'**
  String get rejectionReasonRequired;

  /// No description provided for @locationSection.
  ///
  /// In en, this message translates to:
  /// **'Location'**
  String get locationSection;

  /// No description provided for @governorate.
  ///
  /// In en, this message translates to:
  /// **'Governorate'**
  String get governorate;

  /// No description provided for @coordinates.
  ///
  /// In en, this message translates to:
  /// **'Coordinates'**
  String get coordinates;

  /// No description provided for @lastLocationUpdate.
  ///
  /// In en, this message translates to:
  /// **'Last Location Update'**
  String get lastLocationUpdate;

  /// No description provided for @activityTimelineSection.
  ///
  /// In en, this message translates to:
  /// **'Activity Timeline'**
  String get activityTimelineSection;

  /// No description provided for @failedToLoadTimeline.
  ///
  /// In en, this message translates to:
  /// **'Failed to load timeline'**
  String get failedToLoadTimeline;

  /// No description provided for @noEventsYet.
  ///
  /// In en, this message translates to:
  /// **'No events yet'**
  String get noEventsYet;

  /// No description provided for @totalSpending.
  ///
  /// In en, this message translates to:
  /// **'Total Spending'**
  String get totalSpending;

  /// No description provided for @deliveriesSection.
  ///
  /// In en, this message translates to:
  /// **'Deliveries'**
  String get deliveriesSection;

  /// No description provided for @merchantOrdersSection.
  ///
  /// In en, this message translates to:
  /// **'Merchant Orders'**
  String get merchantOrdersSection;

  /// No description provided for @jobsSection.
  ///
  /// In en, this message translates to:
  /// **'Jobs'**
  String get jobsSection;

  /// No description provided for @ordersRequestsSection.
  ///
  /// In en, this message translates to:
  /// **'Orders & Requests'**
  String get ordersRequestsSection;

  /// No description provided for @responseRate.
  ///
  /// In en, this message translates to:
  /// **'Response Rate'**
  String get responseRate;

  /// No description provided for @completionRate.
  ///
  /// In en, this message translates to:
  /// **'Completion Rate'**
  String get completionRate;

  /// No description provided for @serviceArea.
  ///
  /// In en, this message translates to:
  /// **'Service Area'**
  String get serviceArea;

  /// No description provided for @walletFinancialsSection.
  ///
  /// In en, this message translates to:
  /// **'Wallet & Financials'**
  String get walletFinancialsSection;

  /// No description provided for @failedToLoadFinancials.
  ///
  /// In en, this message translates to:
  /// **'Failed to load financials'**
  String get failedToLoadFinancials;

  /// No description provided for @noFinancialData.
  ///
  /// In en, this message translates to:
  /// **'No financial data'**
  String get noFinancialData;

  /// No description provided for @balance.
  ///
  /// In en, this message translates to:
  /// **'Balance'**
  String get balance;

  /// No description provided for @availableStat.
  ///
  /// In en, this message translates to:
  /// **'Available'**
  String get availableStat;

  /// No description provided for @totalEarned.
  ///
  /// In en, this message translates to:
  /// **'Total Earned'**
  String get totalEarned;

  /// No description provided for @withdrawnStat.
  ///
  /// In en, this message translates to:
  /// **'Withdrawn'**
  String get withdrawnStat;

  /// No description provided for @commissionsStat.
  ///
  /// In en, this message translates to:
  /// **'Commissions'**
  String get commissionsStat;

  /// No description provided for @refunds.
  ///
  /// In en, this message translates to:
  /// **'Refunds'**
  String get refunds;

  /// No description provided for @earningsCommissionsSection.
  ///
  /// In en, this message translates to:
  /// **'Earnings & Commissions'**
  String get earningsCommissionsSection;

  /// No description provided for @noEarningsData.
  ///
  /// In en, this message translates to:
  /// **'No earnings data'**
  String get noEarningsData;

  /// Driver financial center: net of the most recent trip earnings (last 30 rows)
  ///
  /// In en, this message translates to:
  /// **'Net earnings (recent trips)'**
  String get driverNetEarningsRecent;

  /// Driver financial center: trip rows only, net of commission (excludes bonus and adjustments); the total card is the honest net figure
  ///
  /// In en, this message translates to:
  /// **'Trip earnings (net)'**
  String get driverTripNetEarnings;

  /// Driver financial center: correction rows (type 'adjustment', migration 617); shown only when non-zero
  ///
  /// In en, this message translates to:
  /// **'Adjustments (corrections)'**
  String get driverEarningsAdjustments;

  /// Driver financial center: trip + bonus + adjustments over all rows (migration 617)
  ///
  /// In en, this message translates to:
  /// **'Total earnings'**
  String get driverTotalEarnings;

  /// No description provided for @grossEarnings.
  ///
  /// In en, this message translates to:
  /// **'Gross Earnings'**
  String get grossEarnings;

  /// No description provided for @commissionRate.
  ///
  /// In en, this message translates to:
  /// **'Commission rate'**
  String get commissionRate;

  /// No description provided for @netEarnings.
  ///
  /// In en, this message translates to:
  /// **'Net Earnings'**
  String get netEarnings;

  /// No description provided for @paid.
  ///
  /// In en, this message translates to:
  /// **'Paid'**
  String get paid;

  /// No description provided for @complaintsSection.
  ///
  /// In en, this message translates to:
  /// **'Complaints'**
  String get complaintsSection;

  /// No description provided for @noComplaintsFound.
  ///
  /// In en, this message translates to:
  /// **'No complaints found'**
  String get noComplaintsFound;

  /// No description provided for @resolvedStat.
  ///
  /// In en, this message translates to:
  /// **'Resolved'**
  String get resolvedStat;

  /// No description provided for @escalated.
  ///
  /// In en, this message translates to:
  /// **'Escalated'**
  String get escalated;

  /// No description provided for @urgent.
  ///
  /// In en, this message translates to:
  /// **'Urgent'**
  String get urgent;

  /// No description provided for @latestComplaints.
  ///
  /// In en, this message translates to:
  /// **'Latest Complaints'**
  String get latestComplaints;

  /// No description provided for @noSupportConversations.
  ///
  /// In en, this message translates to:
  /// **'No support conversations'**
  String get noSupportConversations;

  /// No description provided for @conversations.
  ///
  /// In en, this message translates to:
  /// **'Conversations'**
  String get conversations;

  /// No description provided for @emergencyStat.
  ///
  /// In en, this message translates to:
  /// **'Emergency'**
  String get emergencyStat;

  /// No description provided for @sanctionsSection.
  ///
  /// In en, this message translates to:
  /// **'Sanctions'**
  String get sanctionsSection;

  /// No description provided for @activeSanctions.
  ///
  /// In en, this message translates to:
  /// **'Active Sanctions'**
  String get activeSanctions;

  /// No description provided for @issueSanction.
  ///
  /// In en, this message translates to:
  /// **'Issue Sanction'**
  String get issueSanction;

  /// No description provided for @sanctionType.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get sanctionType;

  /// No description provided for @warning.
  ///
  /// In en, this message translates to:
  /// **'Warning'**
  String get warning;

  /// No description provided for @fine.
  ///
  /// In en, this message translates to:
  /// **'Fine'**
  String get fine;

  /// No description provided for @suspension.
  ///
  /// In en, this message translates to:
  /// **'Suspension'**
  String get suspension;

  /// No description provided for @temporaryBan.
  ///
  /// In en, this message translates to:
  /// **'Temporary Ban'**
  String get temporaryBan;

  /// No description provided for @permanentBan.
  ///
  /// In en, this message translates to:
  /// **'Permanent Ban'**
  String get permanentBan;

  /// No description provided for @enterSanctionReason.
  ///
  /// In en, this message translates to:
  /// **'Enter reason for sanction'**
  String get enterSanctionReason;

  /// No description provided for @issue.
  ///
  /// In en, this message translates to:
  /// **'Issue'**
  String get issue;

  /// No description provided for @sanctionIssued.
  ///
  /// In en, this message translates to:
  /// **'Sanction issued'**
  String get sanctionIssued;

  /// No description provided for @issuedBy.
  ///
  /// In en, this message translates to:
  /// **'by {issuer}'**
  String issuedBy(Object issuer);

  /// No description provided for @revoke.
  ///
  /// In en, this message translates to:
  /// **'Revoke'**
  String get revoke;

  /// No description provided for @revokeSanction.
  ///
  /// In en, this message translates to:
  /// **'Revoke Sanction'**
  String get revokeSanction;

  /// No description provided for @revokeQuestion.
  ///
  /// In en, this message translates to:
  /// **'Revoke {type}?'**
  String revokeQuestion(Object type);

  /// No description provided for @enterRevocationReason.
  ///
  /// In en, this message translates to:
  /// **'Enter reason for revocation'**
  String get enterRevocationReason;

  /// No description provided for @sanctionRevoked.
  ///
  /// In en, this message translates to:
  /// **'Sanction revoked'**
  String get sanctionRevoked;

  /// No description provided for @documentsSection.
  ///
  /// In en, this message translates to:
  /// **'Documents'**
  String get documentsSection;

  /// No description provided for @documentSubmitted.
  ///
  /// In en, this message translates to:
  /// **'submitted'**
  String get documentSubmitted;

  /// No description provided for @adminActionsSection.
  ///
  /// In en, this message translates to:
  /// **'Admin Actions'**
  String get adminActionsSection;

  /// No description provided for @verificationDecision.
  ///
  /// In en, this message translates to:
  /// **'Verification Decision'**
  String get verificationDecision;

  /// No description provided for @restrictAccount.
  ///
  /// In en, this message translates to:
  /// **'Restrict Account'**
  String get restrictAccount;

  /// No description provided for @suspendAccount.
  ///
  /// In en, this message translates to:
  /// **'Suspend Account'**
  String get suspendAccount;

  /// No description provided for @restoreAccount.
  ///
  /// In en, this message translates to:
  /// **'Restore Account'**
  String get restoreAccount;

  /// No description provided for @actionAccountTitle.
  ///
  /// In en, this message translates to:
  /// **'{action} Account'**
  String actionAccountTitle(Object action);

  /// No description provided for @actionConfirmMessage.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to {action} this account?'**
  String actionConfirmMessage(Object action);

  /// No description provided for @enterReason.
  ///
  /// In en, this message translates to:
  /// **'Enter reason'**
  String get enterReason;

  /// No description provided for @restorationUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Restoring is not supported through the API; contact the owner to restore the account'**
  String get restorationUnsupported;

  /// No description provided for @accountActionCompleted.
  ///
  /// In en, this message translates to:
  /// **'Account {action} completed'**
  String accountActionCompleted(Object action);

  /// No description provided for @failedWithError.
  ///
  /// In en, this message translates to:
  /// **'Failed: {error}'**
  String failedWithError(Object error);

  /// No description provided for @submitDeletionRequest.
  ///
  /// In en, this message translates to:
  /// **'Submit deletion request'**
  String get submitDeletionRequest;

  /// No description provided for @deletionRequestSubmitted.
  ///
  /// In en, this message translates to:
  /// **'Deletion request submitted for approval'**
  String get deletionRequestSubmitted;

  /// No description provided for @deleteAccountMessage.
  ///
  /// In en, this message translates to:
  /// **'This will permanently deactivate the member and anonymize their personal data. An approval request is submitted for review.'**
  String get deleteAccountMessage;

  /// No description provided for @memberEmailLabel.
  ///
  /// In en, this message translates to:
  /// **'Member email: {email}'**
  String memberEmailLabel(Object email);

  /// No description provided for @allUsersSafe.
  ///
  /// In en, this message translates to:
  /// **'All platform users are safe'**
  String get allUsersSafe;

  /// No description provided for @noCriticalAlerts.
  ///
  /// In en, this message translates to:
  /// **'No critical alerts'**
  String get noCriticalAlerts;

  /// No description provided for @noCriticalIssues.
  ///
  /// In en, this message translates to:
  /// **'No critical issues require intervention'**
  String get noCriticalIssues;

  /// No description provided for @timeNow.
  ///
  /// In en, this message translates to:
  /// **'Now'**
  String get timeNow;

  /// No description provided for @sinceMinutes.
  ///
  /// In en, this message translates to:
  /// **'Since {count} min'**
  String sinceMinutes(Object count);

  /// No description provided for @sinceHours.
  ///
  /// In en, this message translates to:
  /// **'Since {count} h'**
  String sinceHours(Object count);

  /// No description provided for @sinceDays.
  ///
  /// In en, this message translates to:
  /// **'Since {count} d'**
  String sinceDays(Object count);

  /// No description provided for @driversSection.
  ///
  /// In en, this message translates to:
  /// **'Drivers'**
  String get driversSection;

  /// No description provided for @totalDrivers.
  ///
  /// In en, this message translates to:
  /// **'Total drivers'**
  String get totalDrivers;

  /// No description provided for @verifiedStat.
  ///
  /// In en, this message translates to:
  /// **'Verified'**
  String get verifiedStat;

  /// No description provided for @deliveryPerformance.
  ///
  /// In en, this message translates to:
  /// **'Delivery performance'**
  String get deliveryPerformance;

  /// No description provided for @driverEarnings.
  ///
  /// In en, this message translates to:
  /// **'Driver earnings'**
  String get driverEarnings;

  /// No description provided for @withdrawalsSection.
  ///
  /// In en, this message translates to:
  /// **'Withdrawals'**
  String get withdrawalsSection;

  /// No description provided for @pendingWithdrawalsCount.
  ///
  /// In en, this message translates to:
  /// **'{count} pending withdrawals'**
  String pendingWithdrawalsCount(Object count);

  /// No description provided for @paidWithdrawalsCount.
  ///
  /// In en, this message translates to:
  /// **'{count} paid withdrawals'**
  String paidWithdrawalsCount(Object count);

  /// No description provided for @revenueSummary.
  ///
  /// In en, this message translates to:
  /// **'Revenue summary'**
  String get revenueSummary;

  /// No description provided for @commissionRules.
  ///
  /// In en, this message translates to:
  /// **'Commission rules'**
  String get commissionRules;

  /// No description provided for @returnsLabel.
  ///
  /// In en, this message translates to:
  /// **'Returns'**
  String get returnsLabel;

  /// No description provided for @commissionRate3.
  ///
  /// In en, this message translates to:
  /// **'3% commission'**
  String get commissionRate3;

  /// No description provided for @realizedStat.
  ///
  /// In en, this message translates to:
  /// **'Realized'**
  String get realizedStat;

  /// No description provided for @activeRulesCount.
  ///
  /// In en, this message translates to:
  /// **'Active rules ({count})'**
  String activeRulesCount(Object count);

  /// No description provided for @serviceBookingType.
  ///
  /// In en, this message translates to:
  /// **'Service'**
  String get serviceBookingType;

  /// No description provided for @amount.
  ///
  /// In en, this message translates to:
  /// **'Amount'**
  String get amount;

  /// No description provided for @commissionLabel.
  ///
  /// In en, this message translates to:
  /// **'Commission'**
  String get commissionLabel;

  /// No description provided for @netLabel.
  ///
  /// In en, this message translates to:
  /// **'Net'**
  String get netLabel;

  /// No description provided for @totalLiability.
  ///
  /// In en, this message translates to:
  /// **'Total liability'**
  String get totalLiability;

  /// No description provided for @merchantsByType.
  ///
  /// In en, this message translates to:
  /// **'Merchants by type'**
  String get merchantsByType;

  /// No description provided for @providersByCategory.
  ///
  /// In en, this message translates to:
  /// **'Merchants by category'**
  String get providersByCategory;

  /// No description provided for @bookingsByCategory.
  ///
  /// In en, this message translates to:
  /// **'Bookings by category'**
  String get bookingsByCategory;

  /// No description provided for @typeLabel.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get typeLabel;

  /// No description provided for @statusLabel.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get statusLabel;

  /// No description provided for @completedDeliveries.
  ///
  /// In en, this message translates to:
  /// **'Completed deliveries'**
  String get completedDeliveries;

  /// No description provided for @pendingDeliveries.
  ///
  /// In en, this message translates to:
  /// **'Pending deliveries'**
  String get pendingDeliveries;

  /// No description provided for @cancelledDeliveries.
  ///
  /// In en, this message translates to:
  /// **'Cancelled deliveries'**
  String get cancelledDeliveries;

  /// No description provided for @deliveryGmv.
  ///
  /// In en, this message translates to:
  /// **'Deliveries GMV'**
  String get deliveryGmv;

  /// No description provided for @pendingWithdrawalsAmount.
  ///
  /// In en, this message translates to:
  /// **'Pending withdrawals amount'**
  String get pendingWithdrawalsAmount;

  /// No description provided for @paidWithdrawalsAmount.
  ///
  /// In en, this message translates to:
  /// **'Paid withdrawals amount'**
  String get paidWithdrawalsAmount;

  /// No description provided for @status.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get status;

  /// No description provided for @region.
  ///
  /// In en, this message translates to:
  /// **'Region'**
  String get region;

  /// No description provided for @history.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get history;

  /// No description provided for @lastSeen.
  ///
  /// In en, this message translates to:
  /// **'Last Seen'**
  String get lastSeen;

  /// No description provided for @reasonRequired.
  ///
  /// In en, this message translates to:
  /// **'Reason *'**
  String get reasonRequired;

  /// No description provided for @restrict.
  ///
  /// In en, this message translates to:
  /// **'Restrict'**
  String get restrict;

  /// No description provided for @restore.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get restore;

  /// No description provided for @submitted.
  ///
  /// In en, this message translates to:
  /// **'Submitted'**
  String get submitted;

  /// No description provided for @activeStat.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get activeStat;

  /// No description provided for @expiresIn.
  ///
  /// In en, this message translates to:
  /// **'expires {expiry}'**
  String expiresIn(Object expiry);

  /// No description provided for @onlineStat.
  ///
  /// In en, this message translates to:
  /// **'Online'**
  String get onlineStat;

  /// No description provided for @pendingStat.
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get pendingStat;

  /// No description provided for @unverified.
  ///
  /// In en, this message translates to:
  /// **'Unverified'**
  String get unverified;

  /// No description provided for @newest.
  ///
  /// In en, this message translates to:
  /// **'Newest'**
  String get newest;

  /// No description provided for @oldest.
  ///
  /// In en, this message translates to:
  /// **'Oldest'**
  String get oldest;

  /// No description provided for @applyFilters.
  ///
  /// In en, this message translates to:
  /// **'Apply Filters'**
  String get applyFilters;

  /// No description provided for @failedToLoadMembers.
  ///
  /// In en, this message translates to:
  /// **'Failed to load members'**
  String get failedToLoadMembers;

  /// No description provided for @tryAdjustingSearch.
  ///
  /// In en, this message translates to:
  /// **'Try adjusting your search or filters.'**
  String get tryAdjustingSearch;

  /// No description provided for @memberProfile.
  ///
  /// In en, this message translates to:
  /// **'Member Profile'**
  String get memberProfile;

  /// No description provided for @sanctionTypeLabel.
  ///
  /// In en, this message translates to:
  /// **'Sanction Type'**
  String get sanctionTypeLabel;

  /// No description provided for @durationDays.
  ///
  /// In en, this message translates to:
  /// **'Duration (days)'**
  String get durationDays;

  /// No description provided for @contact.
  ///
  /// In en, this message translates to:
  /// **'Contact'**
  String get contact;

  /// No description provided for @roleValueLabel.
  ///
  /// In en, this message translates to:
  /// **'Role: {role}'**
  String roleValueLabel(Object role);

  /// No description provided for @noActiveSanctions.
  ///
  /// In en, this message translates to:
  /// **'No active sanctions'**
  String get noActiveSanctions;

  /// No description provided for @timeline.
  ///
  /// In en, this message translates to:
  /// **'Timeline'**
  String get timeline;

  /// No description provided for @memberOperationsCenter.
  ///
  /// In en, this message translates to:
  /// **'Member Operations Center'**
  String get memberOperationsCenter;

  /// No description provided for @selectMemberHint.
  ///
  /// In en, this message translates to:
  /// **'Select a member to view details'**
  String get selectMemberHint;

  /// No description provided for @allRoles.
  ///
  /// In en, this message translates to:
  /// **'All Roles'**
  String get allRoles;

  /// No description provided for @nameLabel.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get nameLabel;

  /// No description provided for @retryLabel.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retryLabel;

  /// No description provided for @failedToIssueSanction.
  ///
  /// In en, this message translates to:
  /// **'Failed to issue sanction: {error}'**
  String failedToIssueSanction(Object error);

  /// No description provided for @failedToRevoke.
  ///
  /// In en, this message translates to:
  /// **'Failed to revoke: {error}'**
  String failedToRevoke(Object error);

  /// No description provided for @amountDollars.
  ///
  /// In en, this message translates to:
  /// **'Amount (\$)'**
  String get amountDollars;

  /// No description provided for @homeServiceCategoryPlumbing.
  ///
  /// In en, this message translates to:
  /// **'Plumbing'**
  String get homeServiceCategoryPlumbing;

  /// No description provided for @homeServiceCategoryElectrical.
  ///
  /// In en, this message translates to:
  /// **'Electrical'**
  String get homeServiceCategoryElectrical;

  /// No description provided for @homeServiceCategoryCarpentry.
  ///
  /// In en, this message translates to:
  /// **'Carpentry'**
  String get homeServiceCategoryCarpentry;

  /// No description provided for @homeServiceCategoryACMaintenance.
  ///
  /// In en, this message translates to:
  /// **'AC Maintenance'**
  String get homeServiceCategoryACMaintenance;

  /// No description provided for @homeServiceCategoryPainting.
  ///
  /// In en, this message translates to:
  /// **'Painting'**
  String get homeServiceCategoryPainting;

  /// No description provided for @homeServiceCategoryCleaning.
  ///
  /// In en, this message translates to:
  /// **'Cleaning'**
  String get homeServiceCategoryCleaning;

  /// No description provided for @homeServiceCategoryPestControl.
  ///
  /// In en, this message translates to:
  /// **'Pest Control'**
  String get homeServiceCategoryPestControl;

  /// No description provided for @homeServiceCategoryApplianceRepair.
  ///
  /// In en, this message translates to:
  /// **'Appliance Repair'**
  String get homeServiceCategoryApplianceRepair;

  /// No description provided for @homeServiceCategoryOther.
  ///
  /// In en, this message translates to:
  /// **'Other Services'**
  String get homeServiceCategoryOther;

  /// No description provided for @bookingSentSuccessfully.
  ///
  /// In en, this message translates to:
  /// **'Booking sent successfully'**
  String get bookingSentSuccessfully;

  /// No description provided for @bookingErrorTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Error, try again'**
  String get bookingErrorTryAgain;

  /// No description provided for @chooseServiceProvider.
  ///
  /// In en, this message translates to:
  /// **'Choose merchant'**
  String get chooseServiceProvider;

  /// No description provided for @errorTitle.
  ///
  /// In en, this message translates to:
  /// **'Error'**
  String get errorTitle;

  /// No description provided for @failedToLoadProviders.
  ///
  /// In en, this message translates to:
  /// **'Failed to load service providers.'**
  String get failedToLoadProviders;

  /// No description provided for @noProvidersAvailable.
  ///
  /// In en, this message translates to:
  /// **'No service providers available'**
  String get noProvidersAvailable;

  /// No description provided for @noAvailableProviders.
  ///
  /// In en, this message translates to:
  /// **'No available merchants found'**
  String get noAvailableProviders;

  /// No description provided for @dateAndTimeOfBooking.
  ///
  /// In en, this message translates to:
  /// **'Date and time of booking'**
  String get dateAndTimeOfBooking;

  /// No description provided for @problemDescription.
  ///
  /// In en, this message translates to:
  /// **'Problem description'**
  String get problemDescription;

  /// No description provided for @explainProblemDetail.
  ///
  /// In en, this message translates to:
  /// **'Explain the problem in detail...'**
  String get explainProblemDetail;

  /// No description provided for @additionalNotesOptional.
  ///
  /// In en, this message translates to:
  /// **'Additional notes (optional)'**
  String get additionalNotesOptional;

  /// No description provided for @confirmBooking.
  ///
  /// In en, this message translates to:
  /// **'Confirm booking'**
  String get confirmBooking;

  /// No description provided for @deleteAccountDirectMessage.
  ///
  /// In en, this message translates to:
  /// **'As the owner, this account will be permanently deleted.'**
  String get deleteAccountDirectMessage;

  /// No description provided for @deleteNow.
  ///
  /// In en, this message translates to:
  /// **'Delete Now'**
  String get deleteNow;

  /// No description provided for @memberDeletedSuccessfully.
  ///
  /// In en, this message translates to:
  /// **'Account deleted successfully'**
  String get memberDeletedSuccessfully;

  /// No description provided for @ownerPermanentDeleteConfirm.
  ///
  /// In en, this message translates to:
  /// **'Member {name} will be permanently removed from the platform and cannot return. This cannot be undone.'**
  String ownerPermanentDeleteConfirm(Object name);

  /// No description provided for @profileUpdated.
  ///
  /// In en, this message translates to:
  /// **'Profile updated'**
  String get profileUpdated;

  /// No description provided for @verificationDecisionSuccessful.
  ///
  /// In en, this message translates to:
  /// **'Verification decision saved'**
  String get verificationDecisionSuccessful;

  /// No description provided for @adminProfile.
  ///
  /// In en, this message translates to:
  /// **'Admin Profile'**
  String get adminProfile;

  /// No description provided for @adminEarnings.
  ///
  /// In en, this message translates to:
  /// **'My Earnings'**
  String get adminEarnings;

  /// No description provided for @adminEarningsDesc.
  ///
  /// In en, this message translates to:
  /// **'Revenue earned from your managed region'**
  String get adminEarningsDesc;

  /// No description provided for @adminRole.
  ///
  /// In en, this message translates to:
  /// **'Role'**
  String get adminRole;

  /// No description provided for @adminPosition.
  ///
  /// In en, this message translates to:
  /// **'Position'**
  String get adminPosition;

  /// No description provided for @adminAssignedRegion.
  ///
  /// In en, this message translates to:
  /// **'Assigned Region'**
  String get adminAssignedRegion;

  /// No description provided for @totalEarnings.
  ///
  /// In en, this message translates to:
  /// **'Total Earnings'**
  String get totalEarnings;

  /// No description provided for @platformRevenueShare.
  ///
  /// In en, this message translates to:
  /// **'Platform Revenue Share'**
  String get platformRevenueShare;

  /// No description provided for @regionPerformance.
  ///
  /// In en, this message translates to:
  /// **'Region Performance'**
  String get regionPerformance;

  /// No description provided for @assignSubAdmin.
  ///
  /// In en, this message translates to:
  /// **'Assign Sub-Admin'**
  String get assignSubAdmin;

  /// No description provided for @revokePermission.
  ///
  /// In en, this message translates to:
  /// **'Revoke Permission'**
  String get revokePermission;

  /// No description provided for @grantPermission.
  ///
  /// In en, this message translates to:
  /// **'Grant Permission'**
  String get grantPermission;

  /// No description provided for @permissionNeedsAdminRoleFirst.
  ///
  /// In en, this message translates to:
  /// **'Choose an admin role first (step 1). Permissions are not granted to a non-admin member automatically.'**
  String get permissionNeedsAdminRoleFirst;

  /// No description provided for @permissionGrantNeedsAdminRoleHint.
  ///
  /// In en, this message translates to:
  /// **'Granting a new permission needs an admin role first (step 1). Permissions already granted can still be revoked.'**
  String get permissionGrantNeedsAdminRoleHint;

  /// No description provided for @permissionDelegation.
  ///
  /// In en, this message translates to:
  /// **'Permission Delegation'**
  String get permissionDelegation;

  /// No description provided for @deletionApprovalPending.
  ///
  /// In en, this message translates to:
  /// **'Deletion Approval Pending'**
  String get deletionApprovalPending;

  /// No description provided for @approveDeletion.
  ///
  /// In en, this message translates to:
  /// **'Approve Deletion'**
  String get approveDeletion;

  /// No description provided for @rejectDeletion.
  ///
  /// In en, this message translates to:
  /// **'Reject Deletion'**
  String get rejectDeletion;

  /// No description provided for @deletionApproved.
  ///
  /// In en, this message translates to:
  /// **'Deletion approved'**
  String get deletionApproved;

  /// No description provided for @deletionRejected.
  ///
  /// In en, this message translates to:
  /// **'Deletion rejected'**
  String get deletionRejected;

  /// No description provided for @pendingDeletions.
  ///
  /// In en, this message translates to:
  /// **'Pending Deletions'**
  String get pendingDeletions;

  /// No description provided for @ownerFullAccess.
  ///
  /// In en, this message translates to:
  /// **'Full Access (Owner)'**
  String get ownerFullAccess;

  /// No description provided for @governorateAdmin.
  ///
  /// In en, this message translates to:
  /// **'Governorate Admin'**
  String get governorateAdmin;

  /// No description provided for @centerAdmin.
  ///
  /// In en, this message translates to:
  /// **'Center Admin'**
  String get centerAdmin;

  /// No description provided for @villageAdmin.
  ///
  /// In en, this message translates to:
  /// **'Village Admin'**
  String get villageAdmin;

  /// No description provided for @countryAdmin.
  ///
  /// In en, this message translates to:
  /// **'Country Admin'**
  String get countryAdmin;

  /// No description provided for @regionGovernorate.
  ///
  /// In en, this message translates to:
  /// **'Governorate'**
  String get regionGovernorate;

  /// No description provided for @regionCenter.
  ///
  /// In en, this message translates to:
  /// **'Center'**
  String get regionCenter;

  /// No description provided for @regionVillage.
  ///
  /// In en, this message translates to:
  /// **'Village'**
  String get regionVillage;

  /// No description provided for @regionEzba.
  ///
  /// In en, this message translates to:
  /// **'Ezba'**
  String get regionEzba;

  /// No description provided for @regionNagaa.
  ///
  /// In en, this message translates to:
  /// **'Nagaa'**
  String get regionNagaa;

  /// No description provided for @regionCountry.
  ///
  /// In en, this message translates to:
  /// **'Country'**
  String get regionCountry;

  /// No description provided for @assignRegion.
  ///
  /// In en, this message translates to:
  /// **'Assign Region'**
  String get assignRegion;

  /// No description provided for @selectGovernorate.
  ///
  /// In en, this message translates to:
  /// **'Select Governorate'**
  String get selectGovernorate;

  /// No description provided for @selectCenter.
  ///
  /// In en, this message translates to:
  /// **'Select Center'**
  String get selectCenter;

  /// No description provided for @selectVillage.
  ///
  /// In en, this message translates to:
  /// **'Select Vills'**
  String get selectVillage;

  /// No description provided for @noAdmins.
  ///
  /// In en, this message translates to:
  /// **'No admins found'**
  String get noAdmins;

  /// No description provided for @noPendingDeletions.
  ///
  /// In en, this message translates to:
  /// **'No pending deletions'**
  String get noPendingDeletions;

  /// No description provided for @allCaughtUp.
  ///
  /// In en, this message translates to:
  /// **'All caught up!'**
  String get allCaughtUp;

  /// No description provided for @deviceUnlockTitle.
  ///
  /// In en, this message translates to:
  /// **'Unlock App'**
  String get deviceUnlockTitle;

  /// No description provided for @deviceUnlockSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in with your fingerprint, device PIN, or face'**
  String get deviceUnlockSubtitle;

  /// No description provided for @deviceUnlockAction.
  ///
  /// In en, this message translates to:
  /// **'Unlock'**
  String get deviceUnlockAction;

  /// No description provided for @deviceUnlockAnotherAccount.
  ///
  /// In en, this message translates to:
  /// **'Use another account'**
  String get deviceUnlockAnotherAccount;

  /// No description provided for @deviceUnlockFailed.
  ///
  /// In en, this message translates to:
  /// **'Unlock failed, try again'**
  String get deviceUnlockFailed;

  /// No description provided for @deviceUnlockLockedOut.
  ///
  /// In en, this message translates to:
  /// **'Too many device attempts, use your password'**
  String get deviceUnlockLockedOut;

  /// No description provided for @deviceUnlockNotEnrolled.
  ///
  /// In en, this message translates to:
  /// **'No biometric or device credential enrolled'**
  String get deviceUnlockNotEnrolled;

  /// No description provided for @deviceUnlockStale.
  ///
  /// In en, this message translates to:
  /// **'Saved credentials are invalid, sign in with your password'**
  String get deviceUnlockStale;

  /// No description provided for @deviceUnlockSignOutFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not sign out on this phone. Try again, or close and reopen the app.'**
  String get deviceUnlockSignOutFailed;

  /// No description provided for @adminMgmtList.
  ///
  /// In en, this message translates to:
  /// **'Admin Management'**
  String get adminMgmtList;

  /// No description provided for @adminMgmtRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get adminMgmtRefresh;

  /// No description provided for @adminMgmtCreate.
  ///
  /// In en, this message translates to:
  /// **'Create Admin'**
  String get adminMgmtCreate;

  /// No description provided for @adminMgmtSearch.
  ///
  /// In en, this message translates to:
  /// **'Search admins...'**
  String get adminMgmtSearch;

  /// No description provided for @adminMgmtFilterRole.
  ///
  /// In en, this message translates to:
  /// **'Role'**
  String get adminMgmtFilterRole;

  /// No description provided for @adminMgmtFilterStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get adminMgmtFilterStatus;

  /// No description provided for @adminMgmtFilterRegion.
  ///
  /// In en, this message translates to:
  /// **'Region'**
  String get adminMgmtFilterRegion;

  /// No description provided for @adminMgmtAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get adminMgmtAll;

  /// No description provided for @adminMgmtRoleOwner.
  ///
  /// In en, this message translates to:
  /// **'Owner'**
  String get adminMgmtRoleOwner;

  /// No description provided for @adminMgmtRoleAdmin.
  ///
  /// In en, this message translates to:
  /// **'Admin'**
  String get adminMgmtRoleAdmin;

  /// No description provided for @adminMgmtRoleCountryAdmin.
  ///
  /// In en, this message translates to:
  /// **'Country admin'**
  String get adminMgmtRoleCountryAdmin;

  /// No description provided for @adminMgmtRoleGovernorateAdmin.
  ///
  /// In en, this message translates to:
  /// **'Governorate admin'**
  String get adminMgmtRoleGovernorateAdmin;

  /// No description provided for @adminMgmtRoleCenterAdmin.
  ///
  /// In en, this message translates to:
  /// **'Center admin'**
  String get adminMgmtRoleCenterAdmin;

  /// No description provided for @adminMgmtRoleVillageAdmin.
  ///
  /// In en, this message translates to:
  /// **'Village admin'**
  String get adminMgmtRoleVillageAdmin;

  /// No description provided for @adminMgmtVerificationGrantOwnerOnly.
  ///
  /// In en, this message translates to:
  /// **'This admin holds the verification grant. Only the owner can demote or deactivate them.'**
  String get adminMgmtVerificationGrantOwnerOnly;

  /// No description provided for @adminMgmtPermSearch.
  ///
  /// In en, this message translates to:
  /// **'Search permissions...'**
  String get adminMgmtPermSearch;

  /// No description provided for @adminOwnerCheckFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not verify whether you are the owner. Owner-only permissions are not offered until the owner check succeeds; other actions are checked when you try them.'**
  String get adminOwnerCheckFailed;

  /// No description provided for @adminPromoteRegionRequired.
  ///
  /// In en, this message translates to:
  /// **'Choose a region first — an admin without a region is unscoped.'**
  String get adminPromoteRegionRequired;

  /// No description provided for @adminPromotePermsLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load the current permissions. Try again before saving.'**
  String get adminPromotePermsLoadFailed;

  /// No description provided for @adminForbiddenTitle.
  ///
  /// In en, this message translates to:
  /// **'Not allowed'**
  String get adminForbiddenTitle;

  /// No description provided for @adminForbiddenBody.
  ///
  /// In en, this message translates to:
  /// **'You don\'t have permission to open this section.'**
  String get adminForbiddenBody;

  /// No description provided for @adminMgmtListCapHint.
  ///
  /// In en, this message translates to:
  /// **'Showing the first 200 admins. Use search to find others.'**
  String get adminMgmtListCapHint;

  /// No description provided for @adminWalletConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm transfer'**
  String get adminWalletConfirmTitle;

  /// No description provided for @adminWalletLookupFirst.
  ///
  /// In en, this message translates to:
  /// **'Look up the account holder first, then confirm.'**
  String get adminWalletLookupFirst;

  /// No description provided for @adminWalletConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Apply {amount} to the wallet of {holder}? The new balance will be {balance}.'**
  String adminWalletConfirmBody(String amount, String holder, String balance);

  /// No description provided for @adminWalletInsufficientBalance.
  ///
  /// In en, this message translates to:
  /// **'This debit is larger than the current balance, so it would be rejected.'**
  String get adminWalletInsufficientBalance;

  /// No description provided for @adminWalletLookupForbidden.
  ///
  /// In en, this message translates to:
  /// **'Only the owner can look up wallet holders.'**
  String get adminWalletLookupForbidden;

  /// No description provided for @adminWalletAccountNotFound.
  ///
  /// In en, this message translates to:
  /// **'No account was found for this ID.'**
  String get adminWalletAccountNotFound;

  /// No description provided for @memberRestoreSuccess.
  ///
  /// In en, this message translates to:
  /// **'Account restored'**
  String get memberRestoreSuccess;

  /// No description provided for @memberRestoreFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not restore the account'**
  String get memberRestoreFailed;

  /// No description provided for @adminMgmtStatusActive.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get adminMgmtStatusActive;

  /// No description provided for @adminMgmtStatusInactive.
  ///
  /// In en, this message translates to:
  /// **'Inactive'**
  String get adminMgmtStatusInactive;

  /// No description provided for @adminMgmtSortCreated.
  ///
  /// In en, this message translates to:
  /// **'Newest'**
  String get adminMgmtSortCreated;

  /// No description provided for @adminMgmtSortName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get adminMgmtSortName;

  /// No description provided for @adminMgmtSortRole.
  ///
  /// In en, this message translates to:
  /// **'Role'**
  String get adminMgmtSortRole;

  /// No description provided for @adminMgmtRegion.
  ///
  /// In en, this message translates to:
  /// **'Region'**
  String get adminMgmtRegion;

  /// No description provided for @adminMgmtUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get adminMgmtUnknown;

  /// No description provided for @adminMgmtPage.
  ///
  /// In en, this message translates to:
  /// **'Page'**
  String get adminMgmtPage;

  /// No description provided for @adminMgmtNoAdmins.
  ///
  /// In en, this message translates to:
  /// **'No admins found'**
  String get adminMgmtNoAdmins;

  /// No description provided for @adminMgmtFailed.
  ///
  /// In en, this message translates to:
  /// **'Operation failed'**
  String get adminMgmtFailed;

  /// No description provided for @adminMgmtCreateTitle.
  ///
  /// In en, this message translates to:
  /// **'Create Admin Account'**
  String get adminMgmtCreateTitle;

  /// No description provided for @adminMgmtFullName.
  ///
  /// In en, this message translates to:
  /// **'Full name'**
  String get adminMgmtFullName;

  /// No description provided for @adminMgmtEmail.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get adminMgmtEmail;

  /// No description provided for @adminMgmtFullNameRequired.
  ///
  /// In en, this message translates to:
  /// **'Full name is required'**
  String get adminMgmtFullNameRequired;

  /// No description provided for @adminMgmtEmailInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid email'**
  String get adminMgmtEmailInvalid;

  /// No description provided for @adminMgmtPassword.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get adminMgmtPassword;

  /// No description provided for @adminMgmtPasswordHint.
  ///
  /// In en, this message translates to:
  /// **'At least 8 characters'**
  String get adminMgmtPasswordHint;

  /// No description provided for @adminMgmtSelectSupervisor.
  ///
  /// In en, this message translates to:
  /// **'Select supervisor'**
  String get adminMgmtSelectSupervisor;

  /// No description provided for @adminMgmtSelectRegion.
  ///
  /// In en, this message translates to:
  /// **'Select region'**
  String get adminMgmtSelectRegion;

  /// No description provided for @adminMgmtNone.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get adminMgmtNone;

  /// No description provided for @adminMgmtCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get adminMgmtCancel;

  /// No description provided for @adminMgmtCreateSuccess.
  ///
  /// In en, this message translates to:
  /// **'Admin account created'**
  String get adminMgmtCreateSuccess;

  /// No description provided for @adminMgmtProfile.
  ///
  /// In en, this message translates to:
  /// **'Admin Profile'**
  String get adminMgmtProfile;

  /// No description provided for @adminMgmtIdentity.
  ///
  /// In en, this message translates to:
  /// **'Identity'**
  String get adminMgmtIdentity;

  /// No description provided for @adminMgmtAccountStatus.
  ///
  /// In en, this message translates to:
  /// **'Account Status'**
  String get adminMgmtAccountStatus;

  /// No description provided for @adminMgmtLastActivity.
  ///
  /// In en, this message translates to:
  /// **'Last activity'**
  String get adminMgmtLastActivity;

  /// No description provided for @adminMgmtNotTracked.
  ///
  /// In en, this message translates to:
  /// **'Not tracked'**
  String get adminMgmtNotTracked;

  /// No description provided for @adminMgmtHierarchy.
  ///
  /// In en, this message translates to:
  /// **'Hierarchy'**
  String get adminMgmtHierarchy;

  /// No description provided for @adminMgmtSupervisor.
  ///
  /// In en, this message translates to:
  /// **'Supervisor'**
  String get adminMgmtSupervisor;

  /// No description provided for @adminMgmtChangeSupervisor.
  ///
  /// In en, this message translates to:
  /// **'Change supervisor'**
  String get adminMgmtChangeSupervisor;

  /// No description provided for @adminMgmtRegionScope.
  ///
  /// In en, this message translates to:
  /// **'Region Scope'**
  String get adminMgmtRegionScope;

  /// No description provided for @adminMgmtScopeSelf.
  ///
  /// In en, this message translates to:
  /// **'Self only'**
  String get adminMgmtScopeSelf;

  /// No description provided for @adminMgmtScopeDescendants.
  ///
  /// In en, this message translates to:
  /// **'Self + descendants'**
  String get adminMgmtScopeDescendants;

  /// No description provided for @adminMgmtAssignRegion.
  ///
  /// In en, this message translates to:
  /// **'Assign region'**
  String get adminMgmtAssignRegion;

  /// No description provided for @adminMgmtPermissions.
  ///
  /// In en, this message translates to:
  /// **'Permissions'**
  String get adminMgmtPermissions;

  /// No description provided for @adminMgmtEffective.
  ///
  /// In en, this message translates to:
  /// **'Effective permissions'**
  String get adminMgmtEffective;

  /// No description provided for @adminMgmtGranted.
  ///
  /// In en, this message translates to:
  /// **'Explicitly granted'**
  String get adminMgmtGranted;

  /// No description provided for @adminMgmtGrant.
  ///
  /// In en, this message translates to:
  /// **'Grant'**
  String get adminMgmtGrant;

  /// No description provided for @adminMgmtRevoke.
  ///
  /// In en, this message translates to:
  /// **'Revoke'**
  String get adminMgmtRevoke;

  /// No description provided for @adminMgmtAudit.
  ///
  /// In en, this message translates to:
  /// **'Audit History'**
  String get adminMgmtAudit;

  /// No description provided for @adminMgmtNoAudit.
  ///
  /// In en, this message translates to:
  /// **'No audit history'**
  String get adminMgmtNoAudit;

  /// No description provided for @adminMgmtDeactivate.
  ///
  /// In en, this message translates to:
  /// **'Deactivate'**
  String get adminMgmtDeactivate;

  /// No description provided for @adminMgmtReactivate.
  ///
  /// In en, this message translates to:
  /// **'Reactivate'**
  String get adminMgmtReactivate;

  /// No description provided for @adminMgmtConfirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get adminMgmtConfirm;

  /// No description provided for @adminMgmtReason.
  ///
  /// In en, this message translates to:
  /// **'Reason'**
  String get adminMgmtReason;

  /// No description provided for @adminMgmtReasonHint.
  ///
  /// In en, this message translates to:
  /// **'Provide a reason for this action'**
  String get adminMgmtReasonHint;

  /// No description provided for @adminMgmtId.
  ///
  /// In en, this message translates to:
  /// **'ID'**
  String get adminMgmtId;

  /// No description provided for @adminMgmtStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get adminMgmtStatus;

  /// No description provided for @adminMgmtScope.
  ///
  /// In en, this message translates to:
  /// **'Scope'**
  String get adminMgmtScope;

  /// No description provided for @adminMgmtNotFound.
  ///
  /// In en, this message translates to:
  /// **'Admin not found'**
  String get adminMgmtNotFound;

  /// No description provided for @adminMgmtAssignRole.
  ///
  /// In en, this message translates to:
  /// **'Assign role'**
  String get adminMgmtAssignRole;

  /// No description provided for @adminMgmtSelectRole.
  ///
  /// In en, this message translates to:
  /// **'Select role'**
  String get adminMgmtSelectRole;

  /// No description provided for @adminMgmtRoleUpdated.
  ///
  /// In en, this message translates to:
  /// **'Role updated'**
  String get adminMgmtRoleUpdated;

  /// No description provided for @adminMgmtGrantedUpdated.
  ///
  /// In en, this message translates to:
  /// **'Permissions updated'**
  String get adminMgmtGrantedUpdated;

  /// No description provided for @adminMgmtNoGrants.
  ///
  /// In en, this message translates to:
  /// **'No explicit grants to revoke'**
  String get adminMgmtNoGrants;

  /// No description provided for @adminMgmtRole.
  ///
  /// In en, this message translates to:
  /// **'Role'**
  String get adminMgmtRole;

  /// No description provided for @adminMgmtRoleLabel.
  ///
  /// In en, this message translates to:
  /// **'Role'**
  String get adminMgmtRoleLabel;

  /// No description provided for @adminMgmtCreatedAt.
  ///
  /// In en, this message translates to:
  /// **'Created at'**
  String get adminMgmtCreatedAt;

  /// No description provided for @adminMgmtActions.
  ///
  /// In en, this message translates to:
  /// **'Actions'**
  String get adminMgmtActions;

  /// No description provided for @adminMgmtDeactivated.
  ///
  /// In en, this message translates to:
  /// **'Admin deactivated'**
  String get adminMgmtDeactivated;

  /// No description provided for @adminMgmtReactivated.
  ///
  /// In en, this message translates to:
  /// **'Admin reactivated'**
  String get adminMgmtReactivated;

  /// No description provided for @adminMgmtSupervisorUpdated.
  ///
  /// In en, this message translates to:
  /// **'Supervisor updated'**
  String get adminMgmtSupervisorUpdated;

  /// No description provided for @adminMgmtRegionUpdated.
  ///
  /// In en, this message translates to:
  /// **'Region updated'**
  String get adminMgmtRegionUpdated;

  /// No description provided for @bookingSubmitted.
  ///
  /// In en, this message translates to:
  /// **'Booking submitted successfully'**
  String get bookingSubmitted;

  /// No description provided for @bookingErrorRetry.
  ///
  /// In en, this message translates to:
  /// **'An error occurred. Please try again.'**
  String get bookingErrorRetry;

  /// No description provided for @reservations.
  ///
  /// In en, this message translates to:
  /// **'Reservations'**
  String get reservations;

  /// No description provided for @reset.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get reset;

  /// No description provided for @signOut.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get signOut;

  /// No description provided for @image.
  ///
  /// In en, this message translates to:
  /// **'Image'**
  String get image;

  /// No description provided for @nameAr.
  ///
  /// In en, this message translates to:
  /// **'Name (AR)'**
  String get nameAr;

  /// No description provided for @nameEn.
  ///
  /// In en, this message translates to:
  /// **'Name (EN)'**
  String get nameEn;

  /// No description provided for @sortOrder.
  ///
  /// In en, this message translates to:
  /// **'Sort order'**
  String get sortOrder;

  /// No description provided for @actions.
  ///
  /// In en, this message translates to:
  /// **'Actions'**
  String get actions;

  /// No description provided for @complete.
  ///
  /// In en, this message translates to:
  /// **'Complete'**
  String get complete;

  /// No description provided for @upload.
  ///
  /// In en, this message translates to:
  /// **'Upload'**
  String get upload;

  /// No description provided for @uploading.
  ///
  /// In en, this message translates to:
  /// **'Uploading…'**
  String get uploading;

  /// No description provided for @descendants.
  ///
  /// In en, this message translates to:
  /// **'Descendants'**
  String get descendants;

  /// No description provided for @self.
  ///
  /// In en, this message translates to:
  /// **'Self'**
  String get self;

  /// No description provided for @userApproved.
  ///
  /// In en, this message translates to:
  /// **'User approved successfully'**
  String get userApproved;

  /// No description provided for @userRejected.
  ///
  /// In en, this message translates to:
  /// **'User rejected'**
  String get userRejected;

  /// No description provided for @adminAssigned.
  ///
  /// In en, this message translates to:
  /// **'Admin assigned'**
  String get adminAssigned;

  /// No description provided for @auditResourceServiceCategory.
  ///
  /// In en, this message translates to:
  /// **'Service category'**
  String get auditResourceServiceCategory;

  /// No description provided for @auditCommissionRateUpdated.
  ///
  /// In en, this message translates to:
  /// **'Commission rate updated'**
  String get auditCommissionRateUpdated;

  /// No description provided for @walletTxCredit.
  ///
  /// In en, this message translates to:
  /// **'Credit'**
  String get walletTxCredit;

  /// No description provided for @walletTxDebit.
  ///
  /// In en, this message translates to:
  /// **'Debit'**
  String get walletTxDebit;

  /// No description provided for @roleUpdated.
  ///
  /// In en, this message translates to:
  /// **'Role updated'**
  String get roleUpdated;

  /// No description provided for @addCategory.
  ///
  /// In en, this message translates to:
  /// **'Add category'**
  String get addCategory;

  /// No description provided for @deleteCategory.
  ///
  /// In en, this message translates to:
  /// **'Delete category'**
  String get deleteCategory;

  /// No description provided for @deleteCategoryConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete \"{name}\"? This cannot be undone.'**
  String deleteCategoryConfirm(Object name);

  /// No description provided for @adminCategories.
  ///
  /// In en, this message translates to:
  /// **'Categories'**
  String get adminCategories;

  /// No description provided for @adminCategoriesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Manage store categories, images, and display order'**
  String get adminCategoriesSubtitle;

  /// No description provided for @adminCategoriesEmpty.
  ///
  /// In en, this message translates to:
  /// **'No categories yet'**
  String get adminCategoriesEmpty;

  /// No description provided for @adminCategoriesEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'Add your first category to get started'**
  String get adminCategoriesEmptyHint;

  /// No description provided for @adminHomeServiceCategories.
  ///
  /// In en, this message translates to:
  /// **'Home service categories'**
  String get adminHomeServiceCategories;

  /// No description provided for @adminHomeServiceCategoriesEmpty.
  ///
  /// In en, this message translates to:
  /// **'No home service categories yet'**
  String get adminHomeServiceCategoriesEmpty;

  /// No description provided for @adminVerificationsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Review and approve or reject merchant and driver registrations'**
  String get adminVerificationsSubtitle;

  /// No description provided for @adminVerificationsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No pending requests'**
  String get adminVerificationsEmpty;

  /// No description provided for @adminPendingCount.
  ///
  /// In en, this message translates to:
  /// **'{count} pending'**
  String adminPendingCount(Object count);

  /// No description provided for @editCategory.
  ///
  /// In en, this message translates to:
  /// **'Edit category'**
  String get editCategory;

  /// No description provided for @uploadImage.
  ///
  /// In en, this message translates to:
  /// **'Upload image'**
  String get uploadImage;

  /// No description provided for @removeImage.
  ///
  /// In en, this message translates to:
  /// **'Remove image'**
  String get removeImage;

  /// No description provided for @cancelReservationConfirm.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to cancel this reservation?'**
  String get cancelReservationConfirm;

  /// No description provided for @add.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get add;

  /// No description provided for @documentUploaded.
  ///
  /// In en, this message translates to:
  /// **'Document uploaded successfully'**
  String get documentUploaded;

  /// No description provided for @sequence.
  ///
  /// In en, this message translates to:
  /// **'Order'**
  String get sequence;

  /// No description provided for @errorOccurred.
  ///
  /// In en, this message translates to:
  /// **'Error: {error}'**
  String errorOccurred(Object error);

  /// No description provided for @todayRides.
  ///
  /// In en, this message translates to:
  /// **'Today\'s Deliveries'**
  String get todayRides;

  /// No description provided for @noActiveTrip.
  ///
  /// In en, this message translates to:
  /// **'No active delivery'**
  String get noActiveTrip;

  /// No description provided for @completedTrips.
  ///
  /// In en, this message translates to:
  /// **'Completed Deliveries'**
  String get completedTrips;

  /// No description provided for @kpiActiveDeliveries.
  ///
  /// In en, this message translates to:
  /// **'Active Deliveries'**
  String get kpiActiveDeliveries;

  /// No description provided for @driverDuringTrip.
  ///
  /// In en, this message translates to:
  /// **'During the delivery'**
  String get driverDuringTrip;

  /// No description provided for @beforeTrip.
  ///
  /// In en, this message translates to:
  /// **'Before the Delivery'**
  String get beforeTrip;

  /// No description provided for @afterTrip.
  ///
  /// In en, this message translates to:
  /// **'After the Delivery'**
  String get afterTrip;

  /// No description provided for @duringTrip.
  ///
  /// In en, this message translates to:
  /// **'During the Delivery'**
  String get duringTrip;

  /// No description provided for @beforeTripInstructions.
  ///
  /// In en, this message translates to:
  /// **'Confirm the pickup address. Check the order items.'**
  String get beforeTripInstructions;

  /// No description provided for @afterTripInstructions.
  ///
  /// In en, this message translates to:
  /// **'Confirm delivery completion. Collect feedback.'**
  String get afterTripInstructions;

  /// No description provided for @duringTripInstructions.
  ///
  /// In en, this message translates to:
  /// **'Follow the route. Keep the customer updated.'**
  String get duringTripInstructions;

  /// No description provided for @notifyOnRide.
  ///
  /// In en, this message translates to:
  /// **'Notify on Delivery'**
  String get notifyOnRide;

  /// No description provided for @notifyOnRideDescription.
  ///
  /// In en, this message translates to:
  /// **'Alert trusted contacts when a delivery starts'**
  String get notifyOnRideDescription;

  /// No description provided for @autoShareTrip.
  ///
  /// In en, this message translates to:
  /// **'Auto-share Delivery'**
  String get autoShareTrip;

  /// No description provided for @autoShareTripDescription.
  ///
  /// In en, this message translates to:
  /// **'Automatically share live delivery with trusted contacts'**
  String get autoShareTripDescription;

  /// No description provided for @availability.
  ///
  /// In en, this message translates to:
  /// **'Availability'**
  String get availability;

  /// No description provided for @customersCanPlaceOrders.
  ///
  /// In en, this message translates to:
  /// **'Customers can place orders'**
  String get customersCanPlaceOrders;

  /// No description provided for @temporarilyUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Temporarily unavailable'**
  String get temporarilyUnavailable;

  /// No description provided for @storeOpenForBusiness.
  ///
  /// In en, this message translates to:
  /// **'Store is open for business'**
  String get storeOpenForBusiness;

  /// No description provided for @availabilityHint.
  ///
  /// In en, this message translates to:
  /// **'Turn off to apply a temporary closure. Backend remains the source of truth.'**
  String get availabilityHint;

  /// No description provided for @weeklySchedule.
  ///
  /// In en, this message translates to:
  /// **'Weekly schedule'**
  String get weeklySchedule;

  /// No description provided for @noScheduleSet.
  ///
  /// In en, this message translates to:
  /// **'No schedule set'**
  String get noScheduleSet;

  /// No description provided for @configureWorkingHours.
  ///
  /// In en, this message translates to:
  /// **'Configure working hours from the merchant settings.'**
  String get configureWorkingHours;

  /// No description provided for @pendingReview.
  ///
  /// In en, this message translates to:
  /// **'Pending review'**
  String get pendingReview;

  /// No description provided for @notSubmitted.
  ///
  /// In en, this message translates to:
  /// **'Not submitted yet'**
  String get notSubmitted;

  /// No description provided for @reapply.
  ///
  /// In en, this message translates to:
  /// **'Re-apply'**
  String get reapply;

  /// No description provided for @choose.
  ///
  /// In en, this message translates to:
  /// **'Choose'**
  String get choose;

  /// No description provided for @notUploaded.
  ///
  /// In en, this message translates to:
  /// **'Not uploaded'**
  String get notUploaded;

  /// No description provided for @documentsSubmittedForReview.
  ///
  /// In en, this message translates to:
  /// **'Documents submitted for review'**
  String get documentsSubmittedForReview;

  /// No description provided for @uploadedForReview.
  ///
  /// In en, this message translates to:
  /// **'{label} uploaded for review'**
  String uploadedForReview(Object label);

  /// No description provided for @replace.
  ///
  /// In en, this message translates to:
  /// **'Replace'**
  String get replace;

  /// No description provided for @license.
  ///
  /// In en, this message translates to:
  /// **'Professional License'**
  String get license;

  /// No description provided for @certification.
  ///
  /// In en, this message translates to:
  /// **'Certification'**
  String get certification;

  /// No description provided for @docPreview.
  ///
  /// In en, this message translates to:
  /// **'Document preview'**
  String get docPreview;

  /// No description provided for @docRemoved.
  ///
  /// In en, this message translates to:
  /// **'{label} removed'**
  String docRemoved(Object label);

  /// No description provided for @financialCenter.
  ///
  /// In en, this message translates to:
  /// **'Financial Center'**
  String get financialCenter;

  /// No description provided for @walletBalance.
  ///
  /// In en, this message translates to:
  /// **'Wallet Balance'**
  String get walletBalance;

  /// No description provided for @commission.
  ///
  /// In en, this message translates to:
  /// **'Commission'**
  String get commission;

  /// No description provided for @noTransactionsYet.
  ///
  /// In en, this message translates to:
  /// **'No transactions yet.'**
  String get noTransactionsYet;

  /// No description provided for @pleaseLogInFinances.
  ///
  /// In en, this message translates to:
  /// **'Please log in to view your finances.'**
  String get pleaseLogInFinances;

  /// No description provided for @topUpAccount.
  ///
  /// In en, this message translates to:
  /// **'Top Up Account'**
  String get topUpAccount;

  /// No description provided for @accountId.
  ///
  /// In en, this message translates to:
  /// **'Account ID'**
  String get accountId;

  /// No description provided for @accountType.
  ///
  /// In en, this message translates to:
  /// **'Account Type'**
  String get accountType;

  /// No description provided for @provider.
  ///
  /// In en, this message translates to:
  /// **'Merchant'**
  String get provider;

  /// Admin-only label for the service provider role, distinct from merchant.
  ///
  /// In en, this message translates to:
  /// **'Merchant (services)'**
  String get providerAdminLabel;

  /// No description provided for @note.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get note;

  /// No description provided for @directTopupSuccess.
  ///
  /// In en, this message translates to:
  /// **'Account funded successfully'**
  String get directTopupSuccess;

  /// No description provided for @directTopupFailed.
  ///
  /// In en, this message translates to:
  /// **'Top-up failed: {reason}'**
  String directTopupFailed(Object reason);

  /// No description provided for @accountIdRequired.
  ///
  /// In en, this message translates to:
  /// **'Account ID is required'**
  String get accountIdRequired;

  /// No description provided for @requestTopUp.
  ///
  /// In en, this message translates to:
  /// **'Request top-up'**
  String get requestTopUp;

  /// No description provided for @noTopUpRequests.
  ///
  /// In en, this message translates to:
  /// **'No top-up requests yet.'**
  String get noTopUpRequests;

  /// No description provided for @topUpRequestCreated.
  ///
  /// In en, this message translates to:
  /// **'Top-up request: {code}'**
  String topUpRequestCreated(Object code);

  /// No description provided for @submitRequest.
  ///
  /// In en, this message translates to:
  /// **'Submit request'**
  String get submitRequest;

  /// No description provided for @pendingTopups.
  ///
  /// In en, this message translates to:
  /// **'Pending top-ups'**
  String get pendingTopups;

  /// No description provided for @graceLabel.
  ///
  /// In en, this message translates to:
  /// **'Grace'**
  String get graceLabel;

  /// No description provided for @graceUsed.
  ///
  /// In en, this message translates to:
  /// **'Used {used} / Limit {limit} ({remaining} remaining)'**
  String graceUsed(Object limit, Object remaining, Object used);

  /// No description provided for @topUpHistory.
  ///
  /// In en, this message translates to:
  /// **'Top-up history'**
  String get topUpHistory;

  /// No description provided for @transferReference.
  ///
  /// In en, this message translates to:
  /// **'Transfer reference (optional)'**
  String get transferReference;

  /// No description provided for @messageOptional.
  ///
  /// In en, this message translates to:
  /// **'Message (optional)'**
  String get messageOptional;

  /// No description provided for @paymentBankTransfer.
  ///
  /// In en, this message translates to:
  /// **'Bank transfer'**
  String get paymentBankTransfer;

  /// No description provided for @paymentInstapay.
  ///
  /// In en, this message translates to:
  /// **'InstaPay'**
  String get paymentInstapay;

  /// No description provided for @paymentVodafoneCash.
  ///
  /// In en, this message translates to:
  /// **'Vodafone Cash'**
  String get paymentVodafoneCash;

  /// No description provided for @paymentWallet.
  ///
  /// In en, this message translates to:
  /// **'Wallet'**
  String get paymentWallet;

  /// No description provided for @walletPaymentFailed.
  ///
  /// In en, this message translates to:
  /// **'Insufficient wallet balance, top up first'**
  String get walletPaymentFailed;

  /// No description provided for @paymentCash.
  ///
  /// In en, this message translates to:
  /// **'Cash'**
  String get paymentCash;

  /// No description provided for @proofOfPayment.
  ///
  /// In en, this message translates to:
  /// **'Proof of payment'**
  String get proofOfPayment;

  /// No description provided for @tapToAddProof.
  ///
  /// In en, this message translates to:
  /// **'Tap to attach transfer proof'**
  String get tapToAddProof;

  /// No description provided for @changeProof.
  ///
  /// In en, this message translates to:
  /// **'Change proof'**
  String get changeProof;

  /// No description provided for @verification.
  ///
  /// In en, this message translates to:
  /// **'Verification'**
  String get verification;

  /// No description provided for @identity.
  ///
  /// In en, this message translates to:
  /// **'Identity'**
  String get identity;

  /// No description provided for @exitAppTitle.
  ///
  /// In en, this message translates to:
  /// **'Exit app'**
  String get exitAppTitle;

  /// No description provided for @exitAppConfirm.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to exit the app?'**
  String get exitAppConfirm;

  /// No description provided for @exitApp.
  ///
  /// In en, this message translates to:
  /// **'Exit'**
  String get exitApp;

  /// No description provided for @stayInApp.
  ///
  /// In en, this message translates to:
  /// **'Stay on the platform'**
  String get stayInApp;

  /// No description provided for @serviceOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get serviceOther;

  /// No description provided for @noRequestsYet.
  ///
  /// In en, this message translates to:
  /// **'No requests yet'**
  String get noRequestsYet;

  /// No description provided for @adminStartReview.
  ///
  /// In en, this message translates to:
  /// **'Start review'**
  String get adminStartReview;

  /// No description provided for @statusPending.
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get statusPending;

  /// No description provided for @statusReviewing.
  ///
  /// In en, this message translates to:
  /// **'Reviewing'**
  String get statusReviewing;

  /// No description provided for @statusApproved.
  ///
  /// In en, this message translates to:
  /// **'Approved'**
  String get statusApproved;

  /// No description provided for @statusRejected.
  ///
  /// In en, this message translates to:
  /// **'Rejected'**
  String get statusRejected;

  /// No description provided for @statusCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get statusCompleted;

  /// No description provided for @statusCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get statusCancelled;

  /// No description provided for @pickupAddress.
  ///
  /// In en, this message translates to:
  /// **'Pickup address'**
  String get pickupAddress;

  /// No description provided for @dropoffAddress.
  ///
  /// In en, this message translates to:
  /// **'Drop-off address'**
  String get dropoffAddress;

  /// No description provided for @myRequests.
  ///
  /// In en, this message translates to:
  /// **'My requests'**
  String get myRequests;

  /// No description provided for @noProvidersFound.
  ///
  /// In en, this message translates to:
  /// **'No service providers found'**
  String get noProvidersFound;

  /// No description provided for @noProvidersNearby.
  ///
  /// In en, this message translates to:
  /// **'No service providers near you. Try a larger radius or check back later'**
  String get noProvidersNearby;

  /// No description provided for @searchRadius.
  ///
  /// In en, this message translates to:
  /// **'Search radius'**
  String get searchRadius;

  /// No description provided for @perHour.
  ///
  /// In en, this message translates to:
  /// **'/ hour'**
  String get perHour;

  /// No description provided for @scheduledTime.
  ///
  /// In en, this message translates to:
  /// **'Scheduled time (optional)'**
  String get scheduledTime;

  /// No description provided for @openInMaps.
  ///
  /// In en, this message translates to:
  /// **'Open in maps'**
  String get openInMaps;

  /// No description provided for @chooseDateTime.
  ///
  /// In en, this message translates to:
  /// **'Choose date & time'**
  String get chooseDateTime;

  /// No description provided for @editScheduleTime.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get editScheduleTime;

  /// No description provided for @placeAndMap.
  ///
  /// In en, this message translates to:
  /// **'Place & map'**
  String get placeAndMap;

  /// No description provided for @openInMapsHint.
  ///
  /// In en, this message translates to:
  /// **'View the driver\'s car location on the map'**
  String get openInMapsHint;

  /// No description provided for @fillRequiredFields.
  ///
  /// In en, this message translates to:
  /// **'Please fill in all required fields'**
  String get fillRequiredFields;

  /// No description provided for @enterPickupHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. 15 Talaat Harb St, Downtown'**
  String get enterPickupHint;

  /// No description provided for @enterDropoffHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. New Cairo, Fifth Settlement'**
  String get enterDropoffHint;

  /// No description provided for @enterPhoneHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. 01012345678'**
  String get enterPhoneHint;

  /// No description provided for @enterNoteHint.
  ///
  /// In en, this message translates to:
  /// **'Optional note for the driver'**
  String get enterNoteHint;

  /// No description provided for @seatsLabel.
  ///
  /// In en, this message translates to:
  /// **'seats'**
  String get seatsLabel;

  /// No description provided for @rateProvider.
  ///
  /// In en, this message translates to:
  /// **'Rate your merchant'**
  String get rateProvider;

  /// No description provided for @rateService.
  ///
  /// In en, this message translates to:
  /// **'Rate this service'**
  String get rateService;

  /// No description provided for @rateUs.
  ///
  /// In en, this message translates to:
  /// **'Rate Us'**
  String get rateUs;

  /// No description provided for @moderationSection.
  ///
  /// In en, this message translates to:
  /// **'Content Moderation'**
  String get moderationSection;

  /// No description provided for @adminReviewsModeration.
  ///
  /// In en, this message translates to:
  /// **'Reviews Moderation'**
  String get adminReviewsModeration;

  /// No description provided for @merchantReviews.
  ///
  /// In en, this message translates to:
  /// **'Merchant Reviews'**
  String get merchantReviews;

  /// No description provided for @serviceReviews.
  ///
  /// In en, this message translates to:
  /// **'Service Reviews'**
  String get serviceReviews;

  /// No description provided for @deleteReviewAction.
  ///
  /// In en, this message translates to:
  /// **'Delete Review'**
  String get deleteReviewAction;

  /// No description provided for @confirmDeleteReview.
  ///
  /// In en, this message translates to:
  /// **'Delete this review and its comment permanently?'**
  String get confirmDeleteReview;

  /// No description provided for @deleteMerchant.
  ///
  /// In en, this message translates to:
  /// **'Delete Merchant'**
  String get deleteMerchant;

  /// No description provided for @confirmDeleteMerchant.
  ///
  /// In en, this message translates to:
  /// **'Deleting the merchant permanently removes all its products and reviews. Continue?'**
  String get confirmDeleteMerchant;

  /// No description provided for @demoShop.
  ///
  /// In en, this message translates to:
  /// **'Demo shop'**
  String get demoShop;

  /// No description provided for @markDemoShop.
  ///
  /// In en, this message translates to:
  /// **'Mark as demo shop'**
  String get markDemoShop;

  /// No description provided for @unmarkDemoShop.
  ///
  /// In en, this message translates to:
  /// **'Unmark demo shop'**
  String get unmarkDemoShop;

  /// No description provided for @purgeDemoShop.
  ///
  /// In en, this message translates to:
  /// **'Remove demo shop completely'**
  String get purgeDemoShop;

  /// No description provided for @purgeDemoShopConfirm.
  ///
  /// In en, this message translates to:
  /// **'This permanently deletes the shop and EVERYTHING under it: products, orders, rides, reviews, payouts and ledger rows. This cannot be undone. Type the shop name below to confirm.'**
  String get purgeDemoShopConfirm;

  /// No description provided for @purgeDemoShopTypeName.
  ///
  /// In en, this message translates to:
  /// **'Type the shop name'**
  String get purgeDemoShopTypeName;

  /// No description provided for @demoShopPurged.
  ///
  /// In en, this message translates to:
  /// **'Demo shop removed completely'**
  String get demoShopPurged;

  /// No description provided for @demoShopPurgeFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not remove the demo shop'**
  String get demoShopPurgeFailed;

  /// No description provided for @demoShopMarked.
  ///
  /// In en, this message translates to:
  /// **'Marked as demo shop'**
  String get demoShopMarked;

  /// No description provided for @demoShopUnmarked.
  ///
  /// In en, this message translates to:
  /// **'Demo mark removed'**
  String get demoShopUnmarked;

  /// No description provided for @deleted.
  ///
  /// In en, this message translates to:
  /// **'Deleted successfully'**
  String get deleted;

  /// No description provided for @deleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Delete failed, try again'**
  String get deleteFailed;

  /// No description provided for @deleteSoftFailed.
  ///
  /// In en, this message translates to:
  /// **'Cannot hard-delete (referenced by past orders); item was hidden instead'**
  String get deleteSoftFailed;

  /// No description provided for @checkForUpdate.
  ///
  /// In en, this message translates to:
  /// **'Check for update'**
  String get checkForUpdate;

  /// No description provided for @checkingForUpdate.
  ///
  /// In en, this message translates to:
  /// **'Checking for update…'**
  String get checkingForUpdate;

  /// No description provided for @youAreUpToDate.
  ///
  /// In en, this message translates to:
  /// **'You\'re on the latest version'**
  String get youAreUpToDate;

  /// No description provided for @updateAvailableNow.
  ///
  /// In en, this message translates to:
  /// **'A new version is available'**
  String get updateAvailableNow;

  /// No description provided for @serviceCategoryDoctor.
  ///
  /// In en, this message translates to:
  /// **'Doctor Booking'**
  String get serviceCategoryDoctor;

  /// No description provided for @serviceCategoryNurse.
  ///
  /// In en, this message translates to:
  /// **'Nursing'**
  String get serviceCategoryNurse;

  /// No description provided for @serviceCategoryTeacher.
  ///
  /// In en, this message translates to:
  /// **'Tutoring'**
  String get serviceCategoryTeacher;

  /// No description provided for @serviceCategoryBarber.
  ///
  /// In en, this message translates to:
  /// **'Barber'**
  String get serviceCategoryBarber;

  /// No description provided for @serviceCategoryPlumbing.
  ///
  /// In en, this message translates to:
  /// **'Plumbing'**
  String get serviceCategoryPlumbing;

  /// No description provided for @serviceCategoryElectrical.
  ///
  /// In en, this message translates to:
  /// **'Electrical'**
  String get serviceCategoryElectrical;

  /// No description provided for @serviceCategoryCarpentry.
  ///
  /// In en, this message translates to:
  /// **'Carpentry'**
  String get serviceCategoryCarpentry;

  /// No description provided for @serviceCategoryPainting.
  ///
  /// In en, this message translates to:
  /// **'Painting'**
  String get serviceCategoryPainting;

  /// No description provided for @serviceCategoryCleaning.
  ///
  /// In en, this message translates to:
  /// **'Cleaning'**
  String get serviceCategoryCleaning;

  /// No description provided for @serviceCategoryAcMaintenance.
  ///
  /// In en, this message translates to:
  /// **'AC Maintenance'**
  String get serviceCategoryAcMaintenance;

  /// No description provided for @serviceCategoryPipeChange.
  ///
  /// In en, this message translates to:
  /// **'Pipe Change'**
  String get serviceCategoryPipeChange;

  /// No description provided for @serviceCategoryPlastering.
  ///
  /// In en, this message translates to:
  /// **'Plastering'**
  String get serviceCategoryPlastering;

  /// No description provided for @serviceCategoryCarpetCleaning.
  ///
  /// In en, this message translates to:
  /// **'Carpet Cleaning'**
  String get serviceCategoryCarpetCleaning;

  /// No description provided for @serviceCategoryDishRepair.
  ///
  /// In en, this message translates to:
  /// **'Dish Repair'**
  String get serviceCategoryDishRepair;

  /// No description provided for @serviceCategoryPestControl.
  ///
  /// In en, this message translates to:
  /// **'Pest Control'**
  String get serviceCategoryPestControl;

  /// No description provided for @serviceCategoryApplianceRepair.
  ///
  /// In en, this message translates to:
  /// **'Appliance Repair'**
  String get serviceCategoryApplianceRepair;

  /// Button to select every service.
  ///
  /// In en, this message translates to:
  /// **'Select all'**
  String get selectAll;

  /// How many services selected.
  ///
  /// In en, this message translates to:
  /// **'{count} selected'**
  String selectedCount(int count);

  /// No description provided for @adminManagementMode.
  ///
  /// In en, this message translates to:
  /// **'Management Mode'**
  String get adminManagementMode;

  /// No description provided for @inventory.
  ///
  /// In en, this message translates to:
  /// **'Inventory'**
  String get inventory;

  /// No description provided for @noInventoryItems.
  ///
  /// In en, this message translates to:
  /// **'No inventory yet'**
  String get noInventoryItems;

  /// No description provided for @noInventoryItemsDescription.
  ///
  /// In en, this message translates to:
  /// **'Add products and set their stock to start tracking inventory.'**
  String get noInventoryItemsDescription;

  /// No description provided for @products.
  ///
  /// In en, this message translates to:
  /// **'Products'**
  String get products;

  /// No description provided for @lowStock.
  ///
  /// In en, this message translates to:
  /// **'Low stock'**
  String get lowStock;

  /// No description provided for @stockQuantity.
  ///
  /// In en, this message translates to:
  /// **'Stock quantity'**
  String get stockQuantity;

  /// No description provided for @lowStockThreshold.
  ///
  /// In en, this message translates to:
  /// **'Low stock alert at'**
  String get lowStockThreshold;

  /// No description provided for @availableLabel.
  ///
  /// In en, this message translates to:
  /// **'available'**
  String get availableLabel;

  /// No description provided for @noMerchantAccount.
  ///
  /// In en, this message translates to:
  /// **'No merchant account'**
  String get noMerchantAccount;

  /// No description provided for @noMerchantAccountDescription.
  ///
  /// In en, this message translates to:
  /// **'This account is not linked to a merchant store yet.'**
  String get noMerchantAccountDescription;

  /// No description provided for @refresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get refresh;

  /// No description provided for @storefront.
  ///
  /// In en, this message translates to:
  /// **'Storefront'**
  String get storefront;

  /// No description provided for @storeIdentity.
  ///
  /// In en, this message translates to:
  /// **'Store identity'**
  String get storeIdentity;

  /// No description provided for @storeName.
  ///
  /// In en, this message translates to:
  /// **'Store name'**
  String get storeName;

  /// No description provided for @logoUrl.
  ///
  /// In en, this message translates to:
  /// **'Logo URL'**
  String get logoUrl;

  /// No description provided for @deliveryPolicy.
  ///
  /// In en, this message translates to:
  /// **'Delivery policy'**
  String get deliveryPolicy;

  /// No description provided for @storefrontAdminManaged.
  ///
  /// In en, this message translates to:
  /// **'Delivery fee, minimum order, delivery time and store category are set by the admin.'**
  String get storefrontAdminManaged;

  /// No description provided for @deliveryTimeMinutes.
  ///
  /// In en, this message translates to:
  /// **'Delivery time (minutes)'**
  String get deliveryTimeMinutes;

  /// No description provided for @openAlerts.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get openAlerts;

  /// No description provided for @markResolved.
  ///
  /// In en, this message translates to:
  /// **'Resolve'**
  String get markResolved;

  /// No description provided for @dismiss.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get dismiss;

  /// No description provided for @auditLog.
  ///
  /// In en, this message translates to:
  /// **'Audit log'**
  String get auditLog;

  /// No description provided for @noAuditEntries.
  ///
  /// In en, this message translates to:
  /// **'No audit entries'**
  String get noAuditEntries;

  /// No description provided for @noAuditEntriesDescription.
  ///
  /// In en, this message translates to:
  /// **'Administrative actions will appear here.'**
  String get noAuditEntriesDescription;

  /// No description provided for @searchAudit.
  ///
  /// In en, this message translates to:
  /// **'Search actions or resources'**
  String get searchAudit;

  /// No description provided for @assignToMe.
  ///
  /// In en, this message translates to:
  /// **'Assign to me'**
  String get assignToMe;

  /// No description provided for @complaintAssignedToYou.
  ///
  /// In en, this message translates to:
  /// **'The complaint is now assigned to you.'**
  String get complaintAssignedToYou;

  /// No description provided for @bookings.
  ///
  /// In en, this message translates to:
  /// **'bookings'**
  String get bookings;

  /// No description provided for @slaCompliance.
  ///
  /// In en, this message translates to:
  /// **'SLA'**
  String get slaCompliance;

  /// No description provided for @deliveryRides.
  ///
  /// In en, this message translates to:
  /// **'Rides'**
  String get deliveryRides;

  /// No description provided for @deliveryDetails.
  ///
  /// In en, this message translates to:
  /// **'Delivery details'**
  String get deliveryDetails;

  /// No description provided for @otpPrompt.
  ///
  /// In en, this message translates to:
  /// **'Enter the confirmation code'**
  String get otpPrompt;

  /// No description provided for @arriveAtPickup.
  ///
  /// In en, this message translates to:
  /// **'Arrived at pickup'**
  String get arriveAtPickup;

  /// No description provided for @startDelivery.
  ///
  /// In en, this message translates to:
  /// **'Start delivery'**
  String get startDelivery;

  /// No description provided for @completeDelivery.
  ///
  /// In en, this message translates to:
  /// **'Complete delivery'**
  String get completeDelivery;

  /// No description provided for @orderNotFound.
  ///
  /// In en, this message translates to:
  /// **'Order not found'**
  String get orderNotFound;

  /// No description provided for @items.
  ///
  /// In en, this message translates to:
  /// **'Items'**
  String get items;

  /// No description provided for @fare.
  ///
  /// In en, this message translates to:
  /// **'Fare'**
  String get fare;

  /// No description provided for @expectedMinutes.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min'**
  String expectedMinutes(Object minutes);

  /// No description provided for @expectedKm.
  ///
  /// In en, this message translates to:
  /// **'{km} km'**
  String expectedKm(Object km);

  /// No description provided for @selectServiceProvider.
  ///
  /// In en, this message translates to:
  /// **'Choose a service provider'**
  String get selectServiceProvider;

  /// No description provided for @noProvidersDescription.
  ///
  /// In en, this message translates to:
  /// **'Try changing the date or time.'**
  String get noProvidersDescription;

  /// No description provided for @bookingDateTime.
  ///
  /// In en, this message translates to:
  /// **'Booking date and time'**
  String get bookingDateTime;

  /// No description provided for @problemDescriptionHint.
  ///
  /// In en, this message translates to:
  /// **'Describe the problem in detail...'**
  String get problemDescriptionHint;

  /// No description provided for @additionalNotes.
  ///
  /// In en, this message translates to:
  /// **'Additional notes (optional)'**
  String get additionalNotes;

  /// No description provided for @submitSettlement.
  ///
  /// In en, this message translates to:
  /// **'Submit Settlement'**
  String get submitSettlement;

  /// No description provided for @instapay.
  ///
  /// In en, this message translates to:
  /// **'InstaPay'**
  String get instapay;

  /// No description provided for @settlementSubmitted.
  ///
  /// In en, this message translates to:
  /// **'Settlement submitted'**
  String get settlementSubmitted;

  /// No description provided for @settlements.
  ///
  /// In en, this message translates to:
  /// **'Settlements'**
  String get settlements;

  /// No description provided for @addPlatformReceivingAccount.
  ///
  /// In en, this message translates to:
  /// **'Add Platform Receiving Account'**
  String get addPlatformReceivingAccount;

  /// No description provided for @receivingAccountAdded.
  ///
  /// In en, this message translates to:
  /// **'Receiving account added'**
  String get receivingAccountAdded;

  /// No description provided for @addReceivingWallet.
  ///
  /// In en, this message translates to:
  /// **'Add Receiving Wallet'**
  String get addReceivingWallet;

  /// No description provided for @receivingWalletAdded.
  ///
  /// In en, this message translates to:
  /// **'Receiving wallet added'**
  String get receivingWalletAdded;

  /// No description provided for @receivingAccounts.
  ///
  /// In en, this message translates to:
  /// **'Receiving Accounts'**
  String get receivingAccounts;

  /// No description provided for @globalFinancialAudit.
  ///
  /// In en, this message translates to:
  /// **'Global Financial Audit'**
  String get globalFinancialAudit;

  /// No description provided for @byRegion.
  ///
  /// In en, this message translates to:
  /// **'By region'**
  String get byRegion;

  /// No description provided for @recentCollections.
  ///
  /// In en, this message translates to:
  /// **'Recent collections'**
  String get recentCollections;

  /// No description provided for @recentSettlements.
  ///
  /// In en, this message translates to:
  /// **'Recent settlements'**
  String get recentSettlements;

  /// No description provided for @graceLimitUpdated.
  ///
  /// In en, this message translates to:
  /// **'Grace limit updated'**
  String get graceLimitUpdated;

  /// No description provided for @graceManagement.
  ///
  /// In en, this message translates to:
  /// **'Grace Management'**
  String get graceManagement;

  /// No description provided for @fetch.
  ///
  /// In en, this message translates to:
  /// **'Fetch'**
  String get fetch;

  /// No description provided for @updateGraceLimit.
  ///
  /// In en, this message translates to:
  /// **'Update Grace Limit'**
  String get updateGraceLimit;

  /// No description provided for @regionalCollections.
  ///
  /// In en, this message translates to:
  /// **'Regional Collections'**
  String get regionalCollections;

  /// No description provided for @settlementApproved.
  ///
  /// In en, this message translates to:
  /// **'Settlement approved'**
  String get settlementApproved;

  /// No description provided for @settlementRejected.
  ///
  /// In en, this message translates to:
  /// **'Settlement rejected'**
  String get settlementRejected;

  /// No description provided for @confirmApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve'**
  String get confirmApprove;

  /// No description provided for @confirmReject.
  ///
  /// In en, this message translates to:
  /// **'Reject'**
  String get confirmReject;

  /// No description provided for @areYouSure.
  ///
  /// In en, this message translates to:
  /// **'Are you sure?'**
  String get areYouSure;

  /// No description provided for @topupApproved.
  ///
  /// In en, this message translates to:
  /// **'Top-up approved'**
  String get topupApproved;

  /// No description provided for @topupRejected.
  ///
  /// In en, this message translates to:
  /// **'Top-up rejected'**
  String get topupRejected;

  /// No description provided for @rejectReason.
  ///
  /// In en, this message translates to:
  /// **'Rejection reason'**
  String get rejectReason;

  /// No description provided for @reviewedByAdmin.
  ///
  /// In en, this message translates to:
  /// **'Reviewed by admin'**
  String get reviewedByAdmin;

  /// No description provided for @topupConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Approve the top-up of {amount} {symbol}? It will be credited to the member wallet immediately.'**
  String topupConfirmBody(Object amount, Object symbol);

  /// No description provided for @approveConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Approve this settlement? The amount will be released.'**
  String get approveConfirmBody;

  /// No description provided for @rejectConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Reject this settlement? This cannot be undone from this screen.'**
  String get rejectConfirmBody;

  /// No description provided for @approveDeletionTitle.
  ///
  /// In en, this message translates to:
  /// **'Approve account deletion?'**
  String get approveDeletionTitle;

  /// No description provided for @approveDeletionBody.
  ///
  /// In en, this message translates to:
  /// **'This permanently deletes the member account and its data. It cannot be undone.'**
  String get approveDeletionBody;

  /// No description provided for @rejectDeletionTitle.
  ///
  /// In en, this message translates to:
  /// **'Reject this deletion request?'**
  String get rejectDeletionTitle;

  /// No description provided for @permanentActionWarning.
  ///
  /// In en, this message translates to:
  /// **'This action is permanent'**
  String get permanentActionWarning;

  /// No description provided for @suspendDriverBody.
  ///
  /// In en, this message translates to:
  /// **'Suspend {name}? They will stop receiving delivery offers until reactivated.'**
  String suspendDriverBody(Object name);

  /// No description provided for @operationFailed.
  ///
  /// In en, this message translates to:
  /// **'Operation failed'**
  String get operationFailed;

  /// No description provided for @nameInArabic.
  ///
  /// In en, this message translates to:
  /// **'Name in Arabic'**
  String get nameInArabic;

  /// No description provided for @categoryName.
  ///
  /// In en, this message translates to:
  /// **'Category name'**
  String get categoryName;

  /// No description provided for @increase.
  ///
  /// In en, this message translates to:
  /// **'Increase'**
  String get increase;

  /// No description provided for @decrease.
  ///
  /// In en, this message translates to:
  /// **'Decrease'**
  String get decrease;

  /// No description provided for @showPassword.
  ///
  /// In en, this message translates to:
  /// **'Show password'**
  String get showPassword;

  /// No description provided for @moveUp.
  ///
  /// In en, this message translates to:
  /// **'Move up'**
  String get moveUp;

  /// No description provided for @openDetails.
  ///
  /// In en, this message translates to:
  /// **'Open details'**
  String get openDetails;

  /// No description provided for @errorTimeout.
  ///
  /// In en, this message translates to:
  /// **'The request took too long. Please try again.'**
  String get errorTimeout;

  /// No description provided for @errorUnauthenticated.
  ///
  /// In en, this message translates to:
  /// **'Your session has expired. Please sign in again.'**
  String get errorUnauthenticated;

  /// No description provided for @errorForbidden.
  ///
  /// In en, this message translates to:
  /// **'You do not have permission to do that.'**
  String get errorForbidden;

  /// No description provided for @unsupportedImageType.
  ///
  /// In en, this message translates to:
  /// **'This file type isn\'t supported. Choose a photo'**
  String get unsupportedImageType;

  /// No description provided for @imageTooLarge.
  ///
  /// In en, this message translates to:
  /// **'The photo is too big. It must be 5 MB or less'**
  String get imageTooLarge;

  /// No description provided for @errorNotFound.
  ///
  /// In en, this message translates to:
  /// **'That item is no longer available.'**
  String get errorNotFound;

  /// No description provided for @errorConflict.
  ///
  /// In en, this message translates to:
  /// **'Something changed while you were working. Refresh and try again.'**
  String get errorConflict;

  /// No description provided for @errorServerIssue.
  ///
  /// In en, this message translates to:
  /// **'A server error occurred. Please try again shortly.'**
  String get errorServerIssue;

  /// No description provided for @adminDashboardOverview.
  ///
  /// In en, this message translates to:
  /// **'Dashboard Overview'**
  String get adminDashboardOverview;

  /// No description provided for @adminDashboardOverviewSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Live platform counters at a glance'**
  String get adminDashboardOverviewSubtitle;

  /// No description provided for @adminLoadingLiveStats.
  ///
  /// In en, this message translates to:
  /// **'Loading live stats…'**
  String get adminLoadingLiveStats;

  /// No description provided for @adminTotalUsers.
  ///
  /// In en, this message translates to:
  /// **'Total Users'**
  String get adminTotalUsers;

  /// No description provided for @adminTotalMerchants.
  ///
  /// In en, this message translates to:
  /// **'Total Merchants'**
  String get adminTotalMerchants;

  /// No description provided for @adminTotalOrders.
  ///
  /// In en, this message translates to:
  /// **'Total Orders'**
  String get adminTotalOrders;

  /// No description provided for @adminActiveDrivers.
  ///
  /// In en, this message translates to:
  /// **'Active Drivers'**
  String get adminActiveDrivers;

  /// No description provided for @adminServiceBookings.
  ///
  /// In en, this message translates to:
  /// **'Service Bookings'**
  String get adminServiceBookings;

  /// No description provided for @noSettlementsYet.
  ///
  /// In en, this message translates to:
  /// **'No settlements yet.'**
  String get noSettlementsYet;

  /// No description provided for @submitSettlementHint.
  ///
  /// In en, this message translates to:
  /// **'Submit a settlement to move collected funds.'**
  String get submitSettlementHint;

  /// No description provided for @lookupAccount.
  ///
  /// In en, this message translates to:
  /// **'Lookup Account'**
  String get lookupAccount;

  /// No description provided for @noGraceAccount.
  ///
  /// In en, this message translates to:
  /// **'No account'**
  String get noGraceAccount;

  /// No description provided for @graceAccountHint.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid account UUID to manage its grace limit.'**
  String get graceAccountHint;

  /// No description provided for @currentGrace.
  ///
  /// In en, this message translates to:
  /// **'Current Grace'**
  String get currentGrace;

  /// No description provided for @platformReceivingAccounts.
  ///
  /// In en, this message translates to:
  /// **'Platform Receiving Accounts'**
  String get platformReceivingAccounts;

  /// No description provided for @methodType.
  ///
  /// In en, this message translates to:
  /// **'Method type'**
  String get methodType;

  /// No description provided for @displayNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Display name'**
  String get displayNameLabel;

  /// No description provided for @accountNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Account name'**
  String get accountNameLabel;

  /// No description provided for @accountNumberLabel.
  ///
  /// In en, this message translates to:
  /// **'Account number'**
  String get accountNumberLabel;

  /// No description provided for @walletNumberLabel.
  ///
  /// In en, this message translates to:
  /// **'Wallet number'**
  String get walletNumberLabel;

  /// No description provided for @instructionsLabel.
  ///
  /// In en, this message translates to:
  /// **'Instructions'**
  String get instructionsLabel;

  /// No description provided for @regionIdLabel.
  ///
  /// In en, this message translates to:
  /// **'Region ID (UUID)'**
  String get regionIdLabel;

  /// No description provided for @addLabel.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get addLabel;

  /// No description provided for @rejectTopUpTitle.
  ///
  /// In en, this message translates to:
  /// **'Reject Top-Up'**
  String get rejectTopUpTitle;

  /// No description provided for @rejectTopUpReasonHint.
  ///
  /// In en, this message translates to:
  /// **'Reason (required)'**
  String get rejectTopUpReasonHint;

  /// No description provided for @adminLabel.
  ///
  /// In en, this message translates to:
  /// **'Admin'**
  String get adminLabel;

  /// No description provided for @noTopUpRequestsScope.
  ///
  /// In en, this message translates to:
  /// **'There are no top-up requests in this scope.'**
  String get noTopUpRequestsScope;

  /// No description provided for @settlementsGraceLimit.
  ///
  /// In en, this message translates to:
  /// **'New grace limit'**
  String get settlementsGraceLimit;

  /// No description provided for @settlementsGraceLimitHint.
  ///
  /// In en, this message translates to:
  /// **'0, 1, 2, 3, 4, 5, 6, 10 ...'**
  String get settlementsGraceLimitHint;

  /// No description provided for @adminOwnerGlobalAudit.
  ///
  /// In en, this message translates to:
  /// **'Owner Global Audit'**
  String get adminOwnerGlobalAudit;

  /// No description provided for @chatPermissionsShort.
  ///
  /// In en, this message translates to:
  /// **'Chat Access'**
  String get chatPermissionsShort;

  /// No description provided for @registerWithPhoneFast.
  ///
  /// In en, this message translates to:
  /// **'Quick Registration with Phone & WhatsApp'**
  String get registerWithPhoneFast;

  /// No description provided for @verifyViaWhatsApp.
  ///
  /// In en, this message translates to:
  /// **'Verify via WhatsApp'**
  String get verifyViaWhatsApp;

  /// No description provided for @phoneChangeUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Your phone number is linked to WhatsApp verification and cannot be changed here.'**
  String get phoneChangeUnavailable;

  /// No description provided for @phoneNotVerifiedHint.
  ///
  /// In en, this message translates to:
  /// **'Saved as a contact number (not used to sign in)'**
  String get phoneNotVerifiedHint;

  /// No description provided for @phoneAlreadyRegistered.
  ///
  /// In en, this message translates to:
  /// **'This phone number is already registered. Sign in or reset your password.'**
  String get phoneAlreadyRegistered;

  /// No description provided for @phoneIdentityMismatch.
  ///
  /// In en, this message translates to:
  /// **'The verified number does not match this registration. Check your number and verify it again.'**
  String get phoneIdentityMismatch;

  /// No description provided for @phoneSignupRequired.
  ///
  /// In en, this message translates to:
  /// **'Use your phone number and WhatsApp verification, or continue with Google.'**
  String get phoneSignupRequired;

  /// No description provided for @whatsappOtpTitle.
  ///
  /// In en, this message translates to:
  /// **'WhatsApp Account Verification'**
  String get whatsappOtpTitle;

  /// No description provided for @whatsappOtpSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Open WhatsApp and send the verification message from the number you entered. We will confirm it automatically.'**
  String get whatsappOtpSubtitle;

  /// No description provided for @sendCodeViaWhatsApp.
  ///
  /// In en, this message translates to:
  /// **'Send Verification via WhatsApp'**
  String get sendCodeViaWhatsApp;

  /// No description provided for @openWhatsAppToVerify.
  ///
  /// In en, this message translates to:
  /// **'Open WhatsApp to Activate'**
  String get openWhatsAppToVerify;

  /// No description provided for @whatsappCodeSentBanner.
  ///
  /// In en, this message translates to:
  /// **'Verification message code: {code}'**
  String whatsappCodeSentBanner(String code);

  /// No description provided for @enterOtpCode.
  ///
  /// In en, this message translates to:
  /// **'Enter 6-digit verification code'**
  String get enterOtpCode;

  /// No description provided for @verifyAndActivateAccount.
  ///
  /// In en, this message translates to:
  /// **'Verify & Activate Account'**
  String get verifyAndActivateAccount;

  /// No description provided for @resendWhatsAppCode.
  ///
  /// In en, this message translates to:
  /// **'Resend Code'**
  String get resendWhatsAppCode;

  /// No description provided for @whatsappYourCodeLabel.
  ///
  /// In en, this message translates to:
  /// **'Your verification code'**
  String get whatsappYourCodeLabel;

  /// No description provided for @copyOtpCode.
  ///
  /// In en, this message translates to:
  /// **'Copy code'**
  String get copyOtpCode;

  /// No description provided for @otpCodeCopied.
  ///
  /// In en, this message translates to:
  /// **'Code copied'**
  String get otpCodeCopied;

  /// No description provided for @whatsappWaitingAuto.
  ///
  /// In en, this message translates to:
  /// **'Waiting for WhatsApp confirmation. This screen updates automatically once your message arrives.'**
  String get whatsappWaitingAuto;

  /// No description provided for @otpExpiresIn.
  ///
  /// In en, this message translates to:
  /// **'Code expires in {time}'**
  String otpExpiresIn(String time);

  /// No description provided for @otpExpiredTitle.
  ///
  /// In en, this message translates to:
  /// **'Code expired'**
  String get otpExpiredTitle;

  /// No description provided for @otpExpiredBody.
  ///
  /// In en, this message translates to:
  /// **'Codes last 10 minutes. Get a fresh one - it takes seconds.'**
  String get otpExpiredBody;

  /// No description provided for @requestNewOtpCode.
  ///
  /// In en, this message translates to:
  /// **'Get a new code'**
  String get requestNewOtpCode;

  /// No description provided for @otpNotConfirmedYet.
  ///
  /// In en, this message translates to:
  /// **'Not confirmed yet. Make sure you sent the message from your WhatsApp ({phone}), then give it a few seconds.'**
  String otpNotConfirmedYet(String phone);

  /// No description provided for @wrongPhoneNumberHint.
  ///
  /// In en, this message translates to:
  /// **'Wrong number? Close this and go back to edit it.'**
  String get wrongPhoneNumberHint;

  /// No description provided for @resendOtpAvailableIn.
  ///
  /// In en, this message translates to:
  /// **'Resend available in {time}'**
  String resendOtpAvailableIn(String time);

  /// No description provided for @retryRequest.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get retryRequest;

  /// No description provided for @iSentItCheckNow.
  ///
  /// In en, this message translates to:
  /// **'I\'ve sent it - check now'**
  String get iSentItCheckNow;

  /// No description provided for @phoneOrEmailOrUsername.
  ///
  /// In en, this message translates to:
  /// **'Phone Number or Username'**
  String get phoneOrEmailOrUsername;

  /// No description provided for @phoneOptionalEmailHint.
  ///
  /// In en, this message translates to:
  /// **'Email (Optional - auto-generated from phone if left blank)'**
  String get phoneOptionalEmailHint;

  /// No description provided for @whatsappVerifiedSuccess.
  ///
  /// In en, this message translates to:
  /// **'Phone number verified via WhatsApp successfully!'**
  String get whatsappVerifiedSuccess;

  /// No description provided for @invalidOtpCode.
  ///
  /// In en, this message translates to:
  /// **'Invalid or expired verification code.'**
  String get invalidOtpCode;

  /// No description provided for @pickLocationOnMap.
  ///
  /// In en, this message translates to:
  /// **'Pick Exact Location on Map'**
  String get pickLocationOnMap;

  /// No description provided for @pickLocationOnMapCompact.
  ///
  /// In en, this message translates to:
  /// **'Pick location'**
  String get pickLocationOnMapCompact;

  /// No description provided for @exactLocationRequired.
  ///
  /// In en, this message translates to:
  /// **'Pick your exact location on the map so the courier can find you.'**
  String get exactLocationRequired;

  /// No description provided for @pickOnMap.
  ///
  /// In en, this message translates to:
  /// **'Pick on map'**
  String get pickOnMap;

  /// No description provided for @smartGpsHighPrecision.
  ///
  /// In en, this message translates to:
  /// **'Ultra-Precise Smart GPS'**
  String get smartGpsHighPrecision;

  /// No description provided for @acquiringHighAccuracyGps.
  ///
  /// In en, this message translates to:
  /// **'Locking onto high-precision satellite signal…'**
  String get acquiringHighAccuracyGps;

  /// No description provided for @acquiringLocationCompact.
  ///
  /// In en, this message translates to:
  /// **'Finding location'**
  String get acquiringLocationCompact;

  /// No description provided for @gpsLockedWithinMeters.
  ///
  /// In en, this message translates to:
  /// **'High-accuracy GPS locked (±{meters}m)'**
  String gpsLockedWithinMeters(String meters);

  /// No description provided for @gpsAccuracyCompact.
  ///
  /// In en, this message translates to:
  /// **'±{meters}m accuracy'**
  String gpsAccuracyCompact(String meters);

  /// No description provided for @dragMapToRefineLocation.
  ///
  /// In en, this message translates to:
  /// **'Move the map to place the pin at your exact doorstep'**
  String get dragMapToRefineLocation;

  /// No description provided for @dragMapToRefineLocationCompact.
  ///
  /// In en, this message translates to:
  /// **'Drag the map to choose the location'**
  String get dragMapToRefineLocationCompact;

  /// No description provided for @confirmSelectedLocation.
  ///
  /// In en, this message translates to:
  /// **'Confirm Exact Location'**
  String get confirmSelectedLocation;

  /// No description provided for @selectedAddressLabel.
  ///
  /// In en, this message translates to:
  /// **'Selected Location'**
  String get selectedAddressLabel;

  /// No description provided for @useSmartGpsLocation.
  ///
  /// In en, this message translates to:
  /// **'Detect My Location Precisely'**
  String get useSmartGpsLocation;

  /// No description provided for @requireProviderDocumentsTitle.
  ///
  /// In en, this message translates to:
  /// **'Require Merchant Store Documents'**
  String get requireProviderDocumentsTitle;

  /// No description provided for @requireProviderDocumentsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'When disabled, restaurants and merchants can register and operate immediately without uploading store papers.'**
  String get requireProviderDocumentsSubtitle;

  /// No description provided for @ownerExclusiveControlBadge.
  ///
  /// In en, this message translates to:
  /// **'Owner Exclusive Authority'**
  String get ownerExclusiveControlBadge;

  /// No description provided for @providerDocumentsDisabledNotice.
  ///
  /// In en, this message translates to:
  /// **'Fast Launch Mode Active: Document upload is currently waived by the platform owner.'**
  String get providerDocumentsDisabledNotice;

  /// No description provided for @providerDocumentsOptionalBadge.
  ///
  /// In en, this message translates to:
  /// **'Optional during initial launch phase'**
  String get providerDocumentsOptionalBadge;

  /// No description provided for @navigateToPickup.
  ///
  /// In en, this message translates to:
  /// **'Navigate to Pickup'**
  String get navigateToPickup;

  /// No description provided for @navigateToCustomer.
  ///
  /// In en, this message translates to:
  /// **'Navigate to Customer'**
  String get navigateToCustomer;

  /// No description provided for @callCustomer.
  ///
  /// In en, this message translates to:
  /// **'Call Customer'**
  String get callCustomer;

  /// No description provided for @whatsappCustomer.
  ///
  /// In en, this message translates to:
  /// **'WhatsApp Customer'**
  String get whatsappCustomer;

  /// No description provided for @callMerchant.
  ///
  /// In en, this message translates to:
  /// **'Call Store'**
  String get callMerchant;

  /// No description provided for @whatsappMerchant.
  ///
  /// In en, this message translates to:
  /// **'WhatsApp Store'**
  String get whatsappMerchant;

  /// No description provided for @liveDeliveryMapTitle.
  ///
  /// In en, this message translates to:
  /// **'Live Route & Customer Map'**
  String get liveDeliveryMapTitle;

  /// No description provided for @pickupPointLabel.
  ///
  /// In en, this message translates to:
  /// **'Pickup Point (Store)'**
  String get pickupPointLabel;

  /// No description provided for @dropoffPointLabel.
  ///
  /// In en, this message translates to:
  /// **'Dropoff Point (Customer)'**
  String get dropoffPointLabel;

  /// No description provided for @orderItemsSummary.
  ///
  /// In en, this message translates to:
  /// **'Order Items'**
  String get orderItemsSummary;

  /// No description provided for @deliveryNotesLabel.
  ///
  /// In en, this message translates to:
  /// **'Delivery Notes'**
  String get deliveryNotesLabel;

  /// No description provided for @estimatedMinutesValue.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min'**
  String estimatedMinutesValue(int minutes);

  /// No description provided for @confirmCancelDeliveryTitle.
  ///
  /// In en, this message translates to:
  /// **'Cancel Active Delivery?'**
  String get confirmCancelDeliveryTitle;

  /// No description provided for @confirmCancelDeliveryBody.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to cancel this delivery assignment?'**
  String get confirmCancelDeliveryBody;

  /// No description provided for @reportIncidentTitle.
  ///
  /// In en, this message translates to:
  /// **'Report a problem'**
  String get reportIncidentTitle;

  /// No description provided for @reportIncidentBody.
  ///
  /// In en, this message translates to:
  /// **'The order is already with the driver, so it can\'t simply be cancelled. Report the problem and support will step in.'**
  String get reportIncidentBody;

  /// No description provided for @incidentKindBreakdown.
  ///
  /// In en, this message translates to:
  /// **'Vehicle breakdown'**
  String get incidentKindBreakdown;

  /// No description provided for @incidentKindAccident.
  ///
  /// In en, this message translates to:
  /// **'Accident'**
  String get incidentKindAccident;

  /// No description provided for @incidentKindGoodsDamaged.
  ///
  /// In en, this message translates to:
  /// **'Goods damaged'**
  String get incidentKindGoodsDamaged;

  /// No description provided for @incidentKindCustomerUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Customer unreachable'**
  String get incidentKindCustomerUnreachable;

  /// No description provided for @incidentKindOther.
  ///
  /// In en, this message translates to:
  /// **'Something else'**
  String get incidentKindOther;

  /// No description provided for @incidentNoteHint.
  ///
  /// In en, this message translates to:
  /// **'What happened? (optional)'**
  String get incidentNoteHint;

  /// No description provided for @incidentReported.
  ///
  /// In en, this message translates to:
  /// **'Report sent. Support will take it from here.'**
  String get incidentReported;

  /// No description provided for @sendReport.
  ///
  /// In en, this message translates to:
  /// **'Send report'**
  String get sendReport;

  /// No description provided for @radarSearchingForOrders.
  ///
  /// In en, this message translates to:
  /// **'Scanning nearby zones for incoming orders…'**
  String get radarSearchingForOrders;

  /// No description provided for @onlineReadyForOrders.
  ///
  /// In en, this message translates to:
  /// **'You are Online & Ready for Orders'**
  String get onlineReadyForOrders;

  /// No description provided for @offlineTapToGoOnline.
  ///
  /// In en, this message translates to:
  /// **'You are Offline — Toggle to receive orders'**
  String get offlineTapToGoOnline;

  /// No description provided for @pickStoreLocationOnMap.
  ///
  /// In en, this message translates to:
  /// **'Set Store Location on Map'**
  String get pickStoreLocationOnMap;

  /// No description provided for @useCurrentStoreGps.
  ///
  /// In en, this message translates to:
  /// **'Use Current GPS for Store'**
  String get useCurrentStoreGps;

  /// No description provided for @storeCoordinatesSaved.
  ///
  /// In en, this message translates to:
  /// **'Store map coordinates updated'**
  String get storeCoordinatesSaved;

  /// No description provided for @copyHoursToAllDays.
  ///
  /// In en, this message translates to:
  /// **'Apply to All Days'**
  String get copyHoursToAllDays;

  /// No description provided for @uploadProductPhoto.
  ///
  /// In en, this message translates to:
  /// **'Upload Product Photo'**
  String get uploadProductPhoto;

  /// No description provided for @productImagesTitle.
  ///
  /// In en, this message translates to:
  /// **'Product photos'**
  String get productImagesTitle;

  /// No description provided for @productImagesCount.
  ///
  /// In en, this message translates to:
  /// **'{count} of {max}'**
  String productImagesCount(String count, String max);

  /// No description provided for @productImagesHint.
  ///
  /// In en, this message translates to:
  /// **'Long-press and drag to reorder. The first photo is the main one.'**
  String get productImagesHint;

  /// No description provided for @productImagesLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t load this product\'s photos. Retry before editing them.'**
  String get productImagesLoadFailed;

  /// No description provided for @productImagesAdd.
  ///
  /// In en, this message translates to:
  /// **'Add photos'**
  String get productImagesAdd;

  /// No description provided for @productImagesMainBadge.
  ///
  /// In en, this message translates to:
  /// **'Main'**
  String get productImagesMainBadge;

  /// No description provided for @productImagesRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove photo'**
  String get productImagesRemove;

  /// No description provided for @productImagesLimit.
  ///
  /// In en, this message translates to:
  /// **'You can add up to {max} photos per product.'**
  String productImagesLimit(String max);

  /// No description provided for @productImagesFormats.
  ///
  /// In en, this message translates to:
  /// **'JPG, PNG or WebP, up to 5 MB each. Photos are resized automatically so they load fast on older phones.'**
  String get productImagesFormats;

  /// No description provided for @productGalleryPhotoLabel.
  ///
  /// In en, this message translates to:
  /// **'Photo {n} of {total}'**
  String productGalleryPhotoLabel(String n, String total);

  /// No description provided for @toggleProductAvailability.
  ///
  /// In en, this message translates to:
  /// **'Toggle Availability'**
  String get toggleProductAvailability;

  /// No description provided for @startOrderDelivery.
  ///
  /// In en, this message translates to:
  /// **'Out for Delivery'**
  String get startOrderDelivery;

  /// No description provided for @orderCustomerPhone.
  ///
  /// In en, this message translates to:
  /// **'Customer Phone'**
  String get orderCustomerPhone;

  /// No description provided for @orderDeliveryAddress.
  ///
  /// In en, this message translates to:
  /// **'Delivery Address'**
  String get orderDeliveryAddress;

  /// No description provided for @orderSpecialNotes.
  ///
  /// In en, this message translates to:
  /// **'Special Instructions'**
  String get orderSpecialNotes;

  /// No description provided for @autoProvisionedStoreReady.
  ///
  /// In en, this message translates to:
  /// **'Your store profile is active and ready'**
  String get autoProvisionedStoreReady;

  /// No description provided for @dispatchDeliveryDriver.
  ///
  /// In en, this message translates to:
  /// **'Dispatch Delivery Driver'**
  String get dispatchDeliveryDriver;

  /// No description provided for @driverDispatchedSuccess.
  ///
  /// In en, this message translates to:
  /// **'Delivery driver dispatch requested!'**
  String get driverDispatchedSuccess;

  /// No description provided for @storeOpenStatus.
  ///
  /// In en, this message translates to:
  /// **'Store is Open & Receiving Orders'**
  String get storeOpenStatus;

  /// No description provided for @storeClosedStatus.
  ///
  /// In en, this message translates to:
  /// **'Store is Currently Closed'**
  String get storeClosedStatus;

  /// No description provided for @uploadStoreLogo.
  ///
  /// In en, this message translates to:
  /// **'Upload Store Logo'**
  String get uploadStoreLogo;

  /// No description provided for @uploadStoreCover.
  ///
  /// In en, this message translates to:
  /// **'Upload Cover Photo'**
  String get uploadStoreCover;

  /// No description provided for @storeCategoryLabel.
  ///
  /// In en, this message translates to:
  /// **'Store / Service Category'**
  String get storeCategoryLabel;

  /// No description provided for @serviceBookingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Service Bookings'**
  String get serviceBookingsTitle;

  /// No description provided for @tableReservationsTitle.
  ///
  /// In en, this message translates to:
  /// **'Table Reservations'**
  String get tableReservationsTitle;

  /// No description provided for @markSeated.
  ///
  /// In en, this message translates to:
  /// **'Mark Seated'**
  String get markSeated;

  /// No description provided for @markCompleted.
  ///
  /// In en, this message translates to:
  /// **'Mark Completed'**
  String get markCompleted;

  /// No description provided for @guestsCount.
  ///
  /// In en, this message translates to:
  /// **'{count} guests'**
  String guestsCount(int count);

  /// No description provided for @primaryBranchBadge.
  ///
  /// In en, this message translates to:
  /// **'Primary'**
  String get primaryBranchBadge;

  /// No description provided for @branchDeleted.
  ///
  /// In en, this message translates to:
  /// **'Branch deleted'**
  String get branchDeleted;

  /// No description provided for @merchantReplyLabel.
  ///
  /// In en, this message translates to:
  /// **'Store Reply'**
  String get merchantReplyLabel;

  /// No description provided for @writeReplyHint.
  ///
  /// In en, this message translates to:
  /// **'Write your reply to the customer…'**
  String get writeReplyHint;

  /// No description provided for @receivingAccountTitle.
  ///
  /// In en, this message translates to:
  /// **'Platform Receiving Account (Transfer To)'**
  String get receivingAccountTitle;

  /// No description provided for @copyAccountNumber.
  ///
  /// In en, this message translates to:
  /// **'Copy Account / Wallet Number'**
  String get copyAccountNumber;

  /// No description provided for @viewDocumentTooltip.
  ///
  /// In en, this message translates to:
  /// **'Preview Document'**
  String get viewDocumentTooltip;

  /// No description provided for @switchWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Switch Service / Workspace'**
  String get switchWorkspace;

  /// No description provided for @activeWorkspaceLabel.
  ///
  /// In en, this message translates to:
  /// **'Active Business Line'**
  String get activeWorkspaceLabel;

  /// No description provided for @requestAdditionalService.
  ///
  /// In en, this message translates to:
  /// **'Add Another Business / Service'**
  String get requestAdditionalService;

  /// No description provided for @additionalServiceHint.
  ///
  /// In en, this message translates to:
  /// **'Apply to operate an additional service line under one account (requires Admin approval).'**
  String get additionalServiceHint;

  /// No description provided for @serviceDisplayName.
  ///
  /// In en, this message translates to:
  /// **'Business / Service Name'**
  String get serviceDisplayName;

  /// No description provided for @serviceRequestSubmitted.
  ///
  /// In en, this message translates to:
  /// **'Request sent! Awaiting Admin approval.'**
  String get serviceRequestSubmitted;

  /// No description provided for @ownerAllModesUnlocked.
  ///
  /// In en, this message translates to:
  /// **'Owner Access: All Service Verticals Unlocked'**
  String get ownerAllModesUnlocked;

  /// No description provided for @multiServiceRequestsTitle.
  ///
  /// In en, this message translates to:
  /// **'Multi-Service Expansion Requests'**
  String get multiServiceRequestsTitle;

  /// No description provided for @noMultiServiceRequests.
  ///
  /// In en, this message translates to:
  /// **'No pending multi-service requests'**
  String get noMultiServiceRequests;

  /// No description provided for @minutesAgoShort.
  ///
  /// In en, this message translates to:
  /// **'{minutes}m'**
  String minutesAgoShort(int minutes);

  /// No description provided for @hoursAgoShort.
  ///
  /// In en, this message translates to:
  /// **'{hours}h'**
  String hoursAgoShort(int hours);

  /// No description provided for @daysAgoShort.
  ///
  /// In en, this message translates to:
  /// **'{days}d'**
  String daysAgoShort(int days);

  /// No description provided for @openMenuTooltip.
  ///
  /// In en, this message translates to:
  /// **'Menu'**
  String get openMenuTooltip;

  /// No description provided for @notificationsTooltip.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get notificationsTooltip;

  /// No description provided for @tapToAnswer.
  ///
  /// In en, this message translates to:
  /// **'Tap to answer'**
  String get tapToAnswer;

  /// No description provided for @pushChannelName.
  ///
  /// In en, this message translates to:
  /// **'Delwaqty Notifications'**
  String get pushChannelName;

  /// No description provided for @pushChannelDescription.
  ///
  /// In en, this message translates to:
  /// **'Orders, rides, messages, and important updates'**
  String get pushChannelDescription;

  /// No description provided for @notifNewSupportMessageTitle.
  ///
  /// In en, this message translates to:
  /// **'New support message'**
  String get notifNewSupportMessageTitle;

  /// No description provided for @notifNewSupportMessageBody.
  ///
  /// In en, this message translates to:
  /// **'You have a new reply in support chat'**
  String get notifNewSupportMessageBody;

  /// No description provided for @notifNewCustomerMessageTitle.
  ///
  /// In en, this message translates to:
  /// **'New customer message'**
  String get notifNewCustomerMessageTitle;

  /// No description provided for @notifNewCustomerMessageBody.
  ///
  /// In en, this message translates to:
  /// **'A customer replied in support chat'**
  String get notifNewCustomerMessageBody;

  /// No description provided for @notifSupportEscalatedTitle.
  ///
  /// In en, this message translates to:
  /// **'Support chat escalated'**
  String get notifSupportEscalatedTitle;

  /// No description provided for @notifSupportEscalatedBody.
  ///
  /// In en, this message translates to:
  /// **'Your chat has been escalated to the next support level.'**
  String get notifSupportEscalatedBody;

  /// No description provided for @notifEmergencySupportTitle.
  ///
  /// In en, this message translates to:
  /// **'EMERGENCY support request'**
  String get notifEmergencySupportTitle;

  /// No description provided for @notifEmergencySupportBody.
  ///
  /// In en, this message translates to:
  /// **'Immediate assistance required.'**
  String get notifEmergencySupportBody;

  /// No description provided for @notifNewComplaintTitle.
  ///
  /// In en, this message translates to:
  /// **'New complaint'**
  String get notifNewComplaintTitle;

  /// No description provided for @notifNewComplaintBody.
  ///
  /// In en, this message translates to:
  /// **'A new complaint requires review'**
  String get notifNewComplaintBody;

  /// No description provided for @notifComplaintUpdateTitle.
  ///
  /// In en, this message translates to:
  /// **'Complaint update'**
  String get notifComplaintUpdateTitle;

  /// No description provided for @notifComplaintUpdateBody.
  ///
  /// In en, this message translates to:
  /// **'Your complaint status has been updated'**
  String get notifComplaintUpdateBody;

  /// No description provided for @notifVerificationApprovedTitle.
  ///
  /// In en, this message translates to:
  /// **'Account Verified'**
  String get notifVerificationApprovedTitle;

  /// No description provided for @notifVerificationApprovedBody.
  ///
  /// In en, this message translates to:
  /// **'Your account verification has been approved.'**
  String get notifVerificationApprovedBody;

  /// No description provided for @notifVerificationRejectedTitle.
  ///
  /// In en, this message translates to:
  /// **'Verification Update'**
  String get notifVerificationRejectedTitle;

  /// No description provided for @notifVerificationRejectedBody.
  ///
  /// In en, this message translates to:
  /// **'Your verification needs attention. Please check the details.'**
  String get notifVerificationRejectedBody;

  /// No description provided for @notifTopupApprovedTitle.
  ///
  /// In en, this message translates to:
  /// **'Top-up Approved'**
  String get notifTopupApprovedTitle;

  /// No description provided for @notifTopupApprovedBody.
  ///
  /// In en, this message translates to:
  /// **'Your wallet top-up request has been approved and credited.'**
  String get notifTopupApprovedBody;

  /// No description provided for @notifWalletCreditedTitle.
  ///
  /// In en, this message translates to:
  /// **'Wallet Credited'**
  String get notifWalletCreditedTitle;

  /// No description provided for @notifWalletCreditedBody.
  ///
  /// In en, this message translates to:
  /// **'Your wallet balance has been updated by administration.'**
  String get notifWalletCreditedBody;

  /// No description provided for @notifServiceApprovedTitle.
  ///
  /// In en, this message translates to:
  /// **'Service Line Approved'**
  String get notifServiceApprovedTitle;

  /// No description provided for @notifServiceApprovedBody.
  ///
  /// In en, this message translates to:
  /// **'Your additional service line has been approved.'**
  String get notifServiceApprovedBody;

  /// No description provided for @notifServiceRejectedTitle.
  ///
  /// In en, this message translates to:
  /// **'Service Line Update'**
  String get notifServiceRejectedTitle;

  /// No description provided for @notifServiceRejectedBody.
  ///
  /// In en, this message translates to:
  /// **'Your additional service line request was reviewed.'**
  String get notifServiceRejectedBody;

  /// No description provided for @clearCartTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear cart?'**
  String get clearCartTitle;

  /// No description provided for @clearCartConfirm.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to remove all items from your cart?'**
  String get clearCartConfirm;

  /// No description provided for @confirmTopUpMessage.
  ///
  /// In en, this message translates to:
  /// **'Top up your wallet with {amount} {currency}?'**
  String confirmTopUpMessage(String amount, String currency);

  /// No description provided for @confirmWithdrawAmount.
  ///
  /// In en, this message translates to:
  /// **'Withdraw {amount} {currency}?'**
  String confirmWithdrawAmount(String amount, String currency);

  /// No description provided for @confirmBookingMessage.
  ///
  /// In en, this message translates to:
  /// **'Confirm booking this service?'**
  String get confirmBookingMessage;

  /// No description provided for @addressRequired.
  ///
  /// In en, this message translates to:
  /// **'Please enter a delivery address'**
  String get addressRequired;

  /// No description provided for @orderCancelled.
  ///
  /// In en, this message translates to:
  /// **'Order cancelled'**
  String get orderCancelled;

  /// No description provided for @rateDriver.
  ///
  /// In en, this message translates to:
  /// **'Rate driver'**
  String get rateDriver;

  /// No description provided for @deliveryDriver.
  ///
  /// In en, this message translates to:
  /// **'Delivery Driver'**
  String get deliveryDriver;

  /// No description provided for @serviceProvider.
  ///
  /// In en, this message translates to:
  /// **'Merchant'**
  String get serviceProvider;

  /// No description provided for @lowPriority.
  ///
  /// In en, this message translates to:
  /// **'Low'**
  String get lowPriority;

  /// No description provided for @mediumPriority.
  ///
  /// In en, this message translates to:
  /// **'Medium'**
  String get mediumPriority;

  /// No description provided for @highPriority.
  ///
  /// In en, this message translates to:
  /// **'High'**
  String get highPriority;

  /// No description provided for @promotion.
  ///
  /// In en, this message translates to:
  /// **'Promotion'**
  String get promotion;

  /// No description provided for @draft.
  ///
  /// In en, this message translates to:
  /// **'Draft'**
  String get draft;

  /// No description provided for @searchHintRestaurants.
  ///
  /// In en, this message translates to:
  /// **'Search restaurants or meals...'**
  String get searchHintRestaurants;

  /// No description provided for @searchHintMarket.
  ///
  /// In en, this message translates to:
  /// **'Search groceries or products...'**
  String get searchHintMarket;

  /// No description provided for @searchHintServices.
  ///
  /// In en, this message translates to:
  /// **'Search services or repairs...'**
  String get searchHintServices;

  /// No description provided for @searchHintDelivery.
  ///
  /// In en, this message translates to:
  /// **'Search food or fast delivery...'**
  String get searchHintDelivery;

  /// No description provided for @orderNowFast.
  ///
  /// In en, this message translates to:
  /// **'Instant pickup & delivery anywhere'**
  String get orderNowFast;

  /// No description provided for @adminBannersTitle.
  ///
  /// In en, this message translates to:
  /// **'Banners & Ads'**
  String get adminBannersTitle;

  /// No description provided for @createBanner.
  ///
  /// In en, this message translates to:
  /// **'Create Banner Ad'**
  String get createBanner;

  /// No description provided for @targetScope.
  ///
  /// In en, this message translates to:
  /// **'Target Audience'**
  String get targetScope;

  /// No description provided for @allEgypt.
  ///
  /// In en, this message translates to:
  /// **'All Egypt'**
  String get allEgypt;

  /// No description provided for @specificGovernorate.
  ///
  /// In en, this message translates to:
  /// **'Specific Governorate'**
  String get specificGovernorate;

  /// No description provided for @bannerTitleAr.
  ///
  /// In en, this message translates to:
  /// **'Title (Arabic)'**
  String get bannerTitleAr;

  /// No description provided for @bannerTitleEn.
  ///
  /// In en, this message translates to:
  /// **'Title (English)'**
  String get bannerTitleEn;

  /// No description provided for @bannerSubtitleAr.
  ///
  /// In en, this message translates to:
  /// **'Subtitle (Arabic)'**
  String get bannerSubtitleAr;

  /// No description provided for @bannerSubtitleEn.
  ///
  /// In en, this message translates to:
  /// **'Subtitle (English)'**
  String get bannerSubtitleEn;

  /// No description provided for @selectBannerImage.
  ///
  /// In en, this message translates to:
  /// **'Select Banner Image'**
  String get selectBannerImage;

  /// No description provided for @submitForApproval.
  ///
  /// In en, this message translates to:
  /// **'Submit for Approval'**
  String get submitForApproval;

  /// No description provided for @publishNow.
  ///
  /// In en, this message translates to:
  /// **'Publish Now'**
  String get publishNow;

  /// No description provided for @pauseBanner.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get pauseBanner;

  /// No description provided for @resumeBanner.
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get resumeBanner;

  /// No description provided for @bannerSubmitted.
  ///
  /// In en, this message translates to:
  /// **'Banner submitted for admin approval'**
  String get bannerSubmitted;

  /// No description provided for @bannerPublished.
  ///
  /// In en, this message translates to:
  /// **'Banner published successfully'**
  String get bannerPublished;

  /// No description provided for @scheduleBanner.
  ///
  /// In en, this message translates to:
  /// **'Schedule (Optional)'**
  String get scheduleBanner;

  /// No description provided for @editBanner.
  ///
  /// In en, this message translates to:
  /// **'Edit Banner'**
  String get editBanner;

  /// No description provided for @deleteBanner.
  ///
  /// In en, this message translates to:
  /// **'Delete Banner'**
  String get deleteBanner;

  /// No description provided for @bannerUpdated.
  ///
  /// In en, this message translates to:
  /// **'Banner updated successfully'**
  String get bannerUpdated;

  /// No description provided for @bannerDeleted.
  ///
  /// In en, this message translates to:
  /// **'Banner deleted successfully'**
  String get bannerDeleted;

  /// No description provided for @manageRegions.
  ///
  /// In en, this message translates to:
  /// **'Regions & Boundaries'**
  String get manageRegions;

  /// No description provided for @addSubRegion.
  ///
  /// In en, this message translates to:
  /// **'Add City / Village / Locality'**
  String get addSubRegion;

  /// No description provided for @regionCoordinates.
  ///
  /// In en, this message translates to:
  /// **'Location Coordinates'**
  String get regionCoordinates;

  /// No description provided for @boundaryRadiusKm.
  ///
  /// In en, this message translates to:
  /// **'Boundary Radius (km)'**
  String get boundaryRadiusKm;

  /// No description provided for @pickFromMap.
  ///
  /// In en, this message translates to:
  /// **'Pick on Map'**
  String get pickFromMap;

  /// Shown after the customer submits a wallet top-up request that awaits approval.
  ///
  /// In en, this message translates to:
  /// **'Top-up request submitted. Your wallet will be credited after review.'**
  String get topUpRequestSubmitted;

  /// Owner wallet adjustment dialog
  ///
  /// In en, this message translates to:
  /// **'Adjust wallet'**
  String get adjustWallet;

  /// Owner wallet adjustment dialog
  ///
  /// In en, this message translates to:
  /// **'Wallet adjusted. New balance: {balance}'**
  String adjustWalletSuccess(String balance);

  /// Owner wallet adjustment dialog
  ///
  /// In en, this message translates to:
  /// **'Wallet adjustment failed: {code}'**
  String adjustWalletFailed(String code);

  /// Owner wallet adjustment dialog
  ///
  /// In en, this message translates to:
  /// **'A note is required for adjustments'**
  String get noteRequired;

  /// Owner wallet adjustment dialog
  ///
  /// In en, this message translates to:
  /// **'Use a negative amount to debit (e.g. -750)'**
  String get signedAmountHint;

  /// No description provided for @reviewDriverDocuments.
  ///
  /// In en, this message translates to:
  /// **'Review driver documents'**
  String get reviewDriverDocuments;

  /// No description provided for @driverDocumentsReviewedIdOnly.
  ///
  /// In en, this message translates to:
  /// **'I reviewed the national ID'**
  String get driverDocumentsReviewedIdOnly;

  /// No description provided for @driverDocumentsReviewedAll.
  ///
  /// In en, this message translates to:
  /// **'I reviewed the national ID, the driving license and the vehicle registration'**
  String get driverDocumentsReviewedAll;

  /// No description provided for @driverRequiredDocuments.
  ///
  /// In en, this message translates to:
  /// **'Upload your national ID before submitting. The driving license and vehicle registration are optional.'**
  String get driverRequiredDocuments;

  /// No description provided for @driverActiveVehicleRequired.
  ///
  /// In en, this message translates to:
  /// **'Add an active vehicle before submitting your application.'**
  String get driverActiveVehicleRequired;

  /// No description provided for @identityDocumentSubtitle.
  ///
  /// In en, this message translates to:
  /// **'National ID card'**
  String get identityDocumentSubtitle;

  /// No description provided for @documentRequiredLabel.
  ///
  /// In en, this message translates to:
  /// **'Required'**
  String get documentRequiredLabel;

  /// No description provided for @documentOptionalLabel.
  ///
  /// In en, this message translates to:
  /// **'Optional'**
  String get documentOptionalLabel;

  /// No description provided for @documentOptionalHint.
  ///
  /// In en, this message translates to:
  /// **'Not required to activate your account'**
  String get documentOptionalHint;

  /// No description provided for @documentRequiredHint.
  ///
  /// In en, this message translates to:
  /// **'Required to activate your account'**
  String get documentRequiredHint;

  /// No description provided for @documentUploadedShort.
  ///
  /// In en, this message translates to:
  /// **'Uploaded'**
  String get documentUploadedShort;

  /// No description provided for @documentNotUploadedLabel.
  ///
  /// In en, this message translates to:
  /// **'Not uploaded'**
  String get documentNotUploadedLabel;

  /// No description provided for @documentsCompleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Ready to activate'**
  String get documentsCompleteTitle;

  /// No description provided for @onboardingMissingRequiredDocument.
  ///
  /// In en, this message translates to:
  /// **'A required document is still missing. Upload it to continue.'**
  String get onboardingMissingRequiredDocument;

  /// No description provided for @onboardingDocumentsRuleUnconfirmed.
  ///
  /// In en, this message translates to:
  /// **'We could not confirm which documents are required. We will confirm when you submit.'**
  String get onboardingDocumentsRuleUnconfirmed;

  /// No description provided for @nationalIdRejectedSentence.
  ///
  /// In en, this message translates to:
  /// **'Your national ID was rejected. Upload a new photo and we will review it again.'**
  String get nationalIdRejectedSentence;

  /// No description provided for @documentsCompleteBody.
  ///
  /// In en, this message translates to:
  /// **'Your national ID is required. The driving license and vehicle registration are optional, and so is every other document on this screen.'**
  String get documentsCompleteBody;

  /// No description provided for @nationalIdUploadedShort.
  ///
  /// In en, this message translates to:
  /// **'National ID uploaded.'**
  String get nationalIdUploadedShort;

  /// No description provided for @onboardingDocumentsLead.
  ///
  /// In en, this message translates to:
  /// **'Your national ID is the only document required.'**
  String get onboardingDocumentsLead;

  /// No description provided for @onboardingDocumentsLeadAll.
  ///
  /// In en, this message translates to:
  /// **'Your national ID, driving license and vehicle registration are required.'**
  String get onboardingDocumentsLeadAll;

  /// No description provided for @onboardingNoOtherDocuments.
  ///
  /// In en, this message translates to:
  /// **'No other document will be asked for'**
  String get onboardingNoOtherDocuments;

  /// No description provided for @driverDocumentsMissingForReview.
  ///
  /// In en, this message translates to:
  /// **'This captain is missing a required document.'**
  String get driverDocumentsMissingForReview;

  /// No description provided for @pickupHandoffCode.
  ///
  /// In en, this message translates to:
  /// **'Pickup handoff code'**
  String get pickupHandoffCode;

  /// No description provided for @recipientHandoffCode.
  ///
  /// In en, this message translates to:
  /// **'Recipient handoff code'**
  String get recipientHandoffCode;

  /// No description provided for @pickupHandoffHint.
  ///
  /// In en, this message translates to:
  /// **'Give this code to the driver only when handing over the items.'**
  String get pickupHandoffHint;

  /// No description provided for @recipientHandoffHint.
  ///
  /// In en, this message translates to:
  /// **'Give this code to the driver only after receiving the items. For another recipient, share it with them, not the driver.'**
  String get recipientHandoffHint;

  /// No description provided for @showHandoffCode.
  ///
  /// In en, this message translates to:
  /// **'Show handoff code'**
  String get showHandoffCode;

  /// No description provided for @askRecipientHandoff.
  ///
  /// In en, this message translates to:
  /// **'Ask the recipient for their code after handing over the items.'**
  String get askRecipientHandoff;

  /// No description provided for @askPickupHandoff.
  ///
  /// In en, this message translates to:
  /// **'Ask the merchant or sender for their code when collecting the items.'**
  String get askPickupHandoff;

  /// No description provided for @adminUsersPageSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Every registered account on the platform'**
  String get adminUsersPageSubtitle;

  /// No description provided for @adminUsersSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search by name, email, or phone...'**
  String get adminUsersSearchHint;

  /// No description provided for @adminUsersListForbidden.
  ///
  /// In en, this message translates to:
  /// **'You don\'t have permission to list users.'**
  String get adminUsersListForbidden;

  /// No description provided for @adminUsersInvalidRole.
  ///
  /// In en, this message translates to:
  /// **'Unknown role filter.'**
  String get adminUsersInvalidRole;

  /// No description provided for @joinedDate.
  ///
  /// In en, this message translates to:
  /// **'Joined'**
  String get joinedDate;

  /// No description provided for @posCashier.
  ///
  /// In en, this message translates to:
  /// **'Cashier (POS)'**
  String get posCashier;

  /// No description provided for @posCompleteSale.
  ///
  /// In en, this message translates to:
  /// **'Complete Sale'**
  String get posCompleteSale;

  /// No description provided for @posSaleComplete.
  ///
  /// In en, this message translates to:
  /// **'Sale completed'**
  String get posSaleComplete;

  /// No description provided for @posSaleTotal.
  ///
  /// In en, this message translates to:
  /// **'Charged total'**
  String get posSaleTotal;

  /// No description provided for @posCustomerNameOptional.
  ///
  /// In en, this message translates to:
  /// **'Customer name (optional)'**
  String get posCustomerNameOptional;

  /// No description provided for @posTapToAdd.
  ///
  /// In en, this message translates to:
  /// **'Tap a product to add it'**
  String get posTapToAdd;

  /// No description provided for @posVodafoneCash.
  ///
  /// In en, this message translates to:
  /// **'Vodafone Cash'**
  String get posVodafoneCash;

  /// No description provided for @posSaleFailed.
  ///
  /// In en, this message translates to:
  /// **'Sale failed'**
  String get posSaleFailed;

  /// No description provided for @posNoProducts.
  ///
  /// In en, this message translates to:
  /// **'No sellable products yet'**
  String get posNoProducts;

  /// Unit-price suffix on a cart line, e.g. '25 EGP each'
  ///
  /// In en, this message translates to:
  /// **'each'**
  String get each;

  /// No description provided for @mapUnavailableOnWeb.
  ///
  /// In en, this message translates to:
  /// **'Map preview is unavailable in the browser. Search for your address above or use Detect My Location.'**
  String get mapUnavailableOnWeb;

  /// No description provided for @mapUnavailableOnWebRide.
  ///
  /// In en, this message translates to:
  /// **'Map preview is not available in the browser. Use the Navigate buttons below.'**
  String get mapUnavailableOnWebRide;

  /// No description provided for @webMapSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search for your address or tap Detect My Location'**
  String get webMapSearchHint;

  /// No description provided for @locationConfirmFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t confirm the location. Check your connection and try again.'**
  String get locationConfirmFailed;

  /// Friendly zero-state title on the driver financial center
  ///
  /// In en, this message translates to:
  /// **'No earnings yet'**
  String get earningsEmptyTitle;

  /// Friendly zero-state body on the driver financial center
  ///
  /// In en, this message translates to:
  /// **'Go online and accept your first delivery to start earning. Your balance, bonuses and payouts will show up here.'**
  String get earningsEmptyBody;

  /// Checkout RPC error mapping
  ///
  /// In en, this message translates to:
  /// **'{product} is out of stock'**
  String checkoutOutOfStock(String product);

  /// Checkout RPC error mapping
  ///
  /// In en, this message translates to:
  /// **'{product} is no longer available'**
  String checkoutProductUnavailable(String product);

  /// Checkout RPC error mapping
  ///
  /// In en, this message translates to:
  /// **'This store is unavailable right now'**
  String get checkoutMerchantUnavailable;

  /// Checkout RPC error mapping
  ///
  /// In en, this message translates to:
  /// **'Your cart is empty'**
  String get checkoutEmptyCartError;

  /// Checkout RPC error mapping
  ///
  /// In en, this message translates to:
  /// **'This store requires a minimum order of {amount}'**
  String checkoutBelowMinOrder(String amount);

  /// Checkout RPC error mapping
  ///
  /// In en, this message translates to:
  /// **'This coupon cannot be used for this order'**
  String get checkoutCouponInvalid;

  /// Checkout RPC error mapping
  ///
  /// In en, this message translates to:
  /// **'Wallet payment is not available yet. Please pay cash on delivery.'**
  String get checkoutWalletNotAvailable;

  /// Checkout RPC error mapping
  ///
  /// In en, this message translates to:
  /// **'Card payment is not available. Please pay cash on delivery.'**
  String get checkoutCardNotAvailable;

  /// Checkout RPC error mapping
  ///
  /// In en, this message translates to:
  /// **'Please choose a delivery location on the map'**
  String get checkoutMissingDeliveryLocation;

  /// No description provided for @checkoutDeliveryOutOfZone.
  ///
  /// In en, this message translates to:
  /// **'This store doesn\'t deliver to this address. Please pick a closer delivery address'**
  String get checkoutDeliveryOutOfZone;

  /// Checkout RPC error mapping
  ///
  /// In en, this message translates to:
  /// **'Your account cannot place orders right now'**
  String get checkoutAccountSuspended;

  /// Checkout RPC error mapping (788: the delivery needs a reachable recipient)
  ///
  /// In en, this message translates to:
  /// **'Add a phone number the captain can call, then try again'**
  String get checkoutRecipientPhoneRequired;

  /// Checkout RPC error mapping (788: the recipient name is required)
  ///
  /// In en, this message translates to:
  /// **'Add the name of the person receiving the order, then try again'**
  String get checkoutRecipientNameRequired;

  /// Checkout RPC error mapping (no product detail)
  ///
  /// In en, this message translates to:
  /// **'This item is out of stock'**
  String get checkoutItemOutOfStock;

  /// Checkout RPC error mapping (required modifier group)
  ///
  /// In en, this message translates to:
  /// **'Please choose an option for: {group}'**
  String checkoutRequiredModifier(Object group);

  /// Checkout RPC error mapping (modifier group max selections)
  ///
  /// In en, this message translates to:
  /// **'Too many options chosen for: {group}'**
  String checkoutModifierMaxExceeded(Object group);

  /// Checkout RPC error mapping (COMMISSION_RATE_MISSING, migrations 595/596)
  ///
  /// In en, this message translates to:
  /// **'The commission rate for this order isn\'t set up yet, so it can\'t be completed. Please try again later.'**
  String get checkoutCommissionRateMissing;

  /// Checkout RPC error mapping (IDEMPOTENCY_MISMATCH, migration 617)
  ///
  /// In en, this message translates to:
  /// **'Your order changed while it was being placed. Please review your cart and try again.'**
  String get checkoutIdempotencyMismatch;

  /// Driver offer accept button
  ///
  /// In en, this message translates to:
  /// **'Accept ride · {fare}'**
  String acceptRideWithFare(Object fare);

  /// No description provided for @decline.
  ///
  /// In en, this message translates to:
  /// **'Decline'**
  String get decline;

  /// No description provided for @offerTimedOut.
  ///
  /// In en, this message translates to:
  /// **'Request timed out. It will be offered to another driver.'**
  String get offerTimedOut;

  /// No description provided for @wentOfflineLocation.
  ///
  /// In en, this message translates to:
  /// **'Location updates stopped, so you were set offline. Go online again when you are back.'**
  String get wentOfflineLocation;

  /// No description provided for @deliveryCompletedSuccess.
  ///
  /// In en, this message translates to:
  /// **'Delivery completed.'**
  String get deliveryCompletedSuccess;

  /// Shown to the driver after completing a delivery
  ///
  /// In en, this message translates to:
  /// **'Delivery completed. You earned {amount}.'**
  String deliveryCompletedEarnings(Object amount);

  /// No description provided for @pickupLabel.
  ///
  /// In en, this message translates to:
  /// **'Pickup'**
  String get pickupLabel;

  /// No description provided for @dropoffLabel.
  ///
  /// In en, this message translates to:
  /// **'Dropoff'**
  String get dropoffLabel;

  /// No description provided for @secondsUnit.
  ///
  /// In en, this message translates to:
  /// **'sec'**
  String get secondsUnit;

  /// No description provided for @offerAddressAfterAccept.
  ///
  /// In en, this message translates to:
  /// **'Address shown after you accept'**
  String get offerAddressAfterAccept;

  /// Distance away
  ///
  /// In en, this message translates to:
  /// **'{km} km away'**
  String kmAway(Object km);

  /// Drive time
  ///
  /// In en, this message translates to:
  /// **'{minutes} min'**
  String minutesAway(Object minutes);

  /// Elapsed time in minutes
  ///
  /// In en, this message translates to:
  /// **'{minutes} min ago'**
  String sinceMinutesAgo(Object minutes);

  /// Elapsed time in hours
  ///
  /// In en, this message translates to:
  /// **'{hours} h ago'**
  String sinceHoursAgo(Object hours);

  /// No description provided for @posCharge.
  ///
  /// In en, this message translates to:
  /// **'Charge'**
  String get posCharge;

  /// No description provided for @authBrandingMerchant.
  ///
  /// In en, this message translates to:
  /// **'Run your shop from one place'**
  String get authBrandingMerchant;

  /// No description provided for @authBrandingDriver.
  ///
  /// In en, this message translates to:
  /// **'Work on your time, earn daily'**
  String get authBrandingDriver;

  /// No description provided for @authBrandingAdmin.
  ///
  /// In en, this message translates to:
  /// **'Delwaqty control panel'**
  String get authBrandingAdmin;

  /// Register wizard progress
  ///
  /// In en, this message translates to:
  /// **'Step {current} of {total}'**
  String stepXOfY(Object current, Object total);

  /// No description provided for @errorRetryCta.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get errorRetryCta;

  /// Persistent banner on a ready merchant order whose dispatch found no driver yet
  ///
  /// In en, this message translates to:
  /// **'No drivers free yet. We keep retrying automatically; tap dispatch to retry now.'**
  String get noDriversYetAutoRetry;

  /// POS: posModifierRequired
  ///
  /// In en, this message translates to:
  /// **'Required'**
  String get posModifierRequired;

  /// POS: posModifierConfirm
  ///
  /// In en, this message translates to:
  /// **'Add to cart'**
  String get posModifierConfirm;

  /// POS: posErrModifierRequired
  ///
  /// In en, this message translates to:
  /// **'A required option is missing for one of the items'**
  String get posErrModifierRequired;

  /// POS: posErrModifierMax
  ///
  /// In en, this message translates to:
  /// **'Too many options selected for one of the items'**
  String get posErrModifierMax;

  /// POS: posErrModifierInvalid
  ///
  /// In en, this message translates to:
  /// **'One of the selected options is not valid'**
  String get posErrModifierInvalid;

  /// POS: posErrStock
  ///
  /// In en, this message translates to:
  /// **'Not enough stock for one of the items'**
  String get posErrStock;

  /// POS: posErrRecordsIncomplete
  ///
  /// In en, this message translates to:
  /// **'The batch records for this product do not match its stock. Count the product and fix the quantity so you can sell it.'**
  String get posErrRecordsIncomplete;

  /// POS: posErrUnavailable
  ///
  /// In en, this message translates to:
  /// **'One of the items is no longer available'**
  String get posErrUnavailable;

  /// POS: posErrInvalidQty
  ///
  /// In en, this message translates to:
  /// **'Invalid quantity for one of the items'**
  String get posErrInvalidQty;

  /// POS: posErrMerchantSuspended
  ///
  /// In en, this message translates to:
  /// **'This shop is suspended — selling is stopped. Contact support.'**
  String get posErrMerchantSuspended;

  /// POS: posErrMerchantAccountSuspended
  ///
  /// In en, this message translates to:
  /// **'The shop owner\'s account is suspended — selling is stopped. Contact support.'**
  String get posErrMerchantAccountSuspended;

  /// POS: posErrLicenseRequired
  ///
  /// In en, this message translates to:
  /// **'The cashier subscription is missing or expired — renew it to keep selling.'**
  String get posErrLicenseRequired;

  /// POS: posCashReceived
  ///
  /// In en, this message translates to:
  /// **'Amount received (cash)'**
  String get posCashReceived;

  /// POS: posChangeDue
  ///
  /// In en, this message translates to:
  /// **'Change due'**
  String get posChangeDue;

  /// POS: posTenderedShort
  ///
  /// In en, this message translates to:
  /// **'The amount received is less than the total'**
  String get posTenderedShort;

  /// POS: posErrTenderedShort
  ///
  /// In en, this message translates to:
  /// **'The amount received is less than the sale total'**
  String get posErrTenderedShort;

  /// POS: posTransferRef
  ///
  /// In en, this message translates to:
  /// **'Transfer reference'**
  String get posTransferRef;

  /// POS: posErrTransferRef
  ///
  /// In en, this message translates to:
  /// **'Enter the transfer reference (6 to 64 characters) so the transfer can be matched'**
  String get posErrTransferRef;

  /// POS: posScanBarcode
  ///
  /// In en, this message translates to:
  /// **'Scan barcode'**
  String get posScanBarcode;

  /// POS: posSearchHint
  ///
  /// In en, this message translates to:
  /// **'Search name or barcode'**
  String get posSearchHint;

  /// POS: posScanAdded
  ///
  /// In en, this message translates to:
  /// **'Added to cart'**
  String get posScanAdded;

  /// POS: posQuickAddTitle
  ///
  /// In en, this message translates to:
  /// **'New product for this barcode'**
  String get posQuickAddTitle;

  /// POS: posQuickAddCreate
  ///
  /// In en, this message translates to:
  /// **'Create & add'**
  String get posQuickAddCreate;

  /// Product form: barcodeFieldLabel
  ///
  /// In en, this message translates to:
  /// **'Barcode'**
  String get barcodeFieldLabel;

  /// Product form: barcodeFieldHint
  ///
  /// In en, this message translates to:
  /// **'Product ID'**
  String get barcodeFieldHint;

  /// Product form: barcodeUniqueHint
  ///
  /// In en, this message translates to:
  /// **'One barcode per product in this store'**
  String get barcodeUniqueHint;

  /// Merchant product form: what the price includes
  ///
  /// In en, this message translates to:
  /// **'This is the price the customer pays. The platform commission is deducted from it after the order is delivered, so you receive the price minus the commission.'**
  String get merchantPriceHelper;

  /// Merchant product form: price helper with the live commission rate and a net example for 100
  ///
  /// In en, this message translates to:
  /// **'This is the price the customer pays. The commission is {rate}%, deducted after delivery: for a price of 100 you receive {net}.'**
  String merchantPriceHelperLive(String rate, String net);

  /// No description provided for @merchantOrderGoods.
  ///
  /// In en, this message translates to:
  /// **'Goods'**
  String get merchantOrderGoods;

  /// No description provided for @merchantOrderCommission.
  ///
  /// In en, this message translates to:
  /// **'Commission ({rate}%)'**
  String merchantOrderCommission(String rate);

  /// No description provided for @merchantOrderNet.
  ///
  /// In en, this message translates to:
  /// **'You receive'**
  String get merchantOrderNet;

  /// Merchant storefront: delivery fee helper
  ///
  /// In en, this message translates to:
  /// **'The delivery fee is added to the customer bill.'**
  String get merchantDeliveryFeeHelper;

  /// Admin delivery-policy dialog: fixed platform delivery fee helper
  ///
  /// In en, this message translates to:
  /// **'The delivery fee is priced by the platform for this store. Change it in Delivery pricing settings.'**
  String get deliveryFeeFixedPlatformHelper;

  /// No description provided for @adminPricingModeTitle.
  ///
  /// In en, this message translates to:
  /// **'Delivery fee mode'**
  String get adminPricingModeTitle;

  /// No description provided for @adminPricingModeCurrent.
  ///
  /// In en, this message translates to:
  /// **'Current mode: {mode}'**
  String adminPricingModeCurrent(String mode);

  /// No description provided for @adminPricingModeManual.
  ///
  /// In en, this message translates to:
  /// **'Manual'**
  String get adminPricingModeManual;

  /// No description provided for @adminPricingModeAuto.
  ///
  /// In en, this message translates to:
  /// **'Automatic (road distance)'**
  String get adminPricingModeAuto;

  /// No description provided for @adminPricingModeManualHint.
  ///
  /// In en, this message translates to:
  /// **'The fee comes from the rules below, or the default fee when no rule matches.'**
  String get adminPricingModeManualHint;

  /// No description provided for @adminPricingModeAutoHint.
  ///
  /// In en, this message translates to:
  /// **'The fee is calculated from the road distance with the automatic rate below.'**
  String get adminPricingModeAutoHint;

  /// No description provided for @adminPricingDefaultPrice.
  ///
  /// In en, this message translates to:
  /// **'Default delivery fee (EGP)'**
  String get adminPricingDefaultPrice;

  /// No description provided for @adminPricingConfirmModeTitle.
  ///
  /// In en, this message translates to:
  /// **'Change delivery fee mode?'**
  String get adminPricingConfirmModeTitle;

  /// No description provided for @adminPricingConfirmModeManual.
  ///
  /// In en, this message translates to:
  /// **'New orders will use the manual rules and the default fee.'**
  String get adminPricingConfirmModeManual;

  /// No description provided for @adminPricingConfirmModeAuto.
  ///
  /// In en, this message translates to:
  /// **'New orders will be priced from the road distance.'**
  String get adminPricingConfirmModeAuto;

  /// No description provided for @adminPricingActiveSection.
  ///
  /// In en, this message translates to:
  /// **'Active now'**
  String get adminPricingActiveSection;

  /// No description provided for @adminPricingRulesTitle.
  ///
  /// In en, this message translates to:
  /// **'Manual pricing rules'**
  String get adminPricingRulesTitle;

  /// No description provided for @adminPricingPrecedence.
  ///
  /// In en, this message translates to:
  /// **'Priority: specific shop > place/village/city/center > governorate > default fee. The minimum fee is always 15 EGP.'**
  String get adminPricingPrecedence;

  /// No description provided for @adminPricingScopeShop.
  ///
  /// In en, this message translates to:
  /// **'Specific shop'**
  String get adminPricingScopeShop;

  /// No description provided for @adminPricingScopeRegion.
  ///
  /// In en, this message translates to:
  /// **'Region'**
  String get adminPricingScopeRegion;

  /// No description provided for @adminPricingSearchShopHint.
  ///
  /// In en, this message translates to:
  /// **'Search shops by name'**
  String get adminPricingSearchShopHint;

  /// No description provided for @adminPricingSearchRegionHint.
  ///
  /// In en, this message translates to:
  /// **'Search regions by name'**
  String get adminPricingSearchRegionHint;

  /// No description provided for @adminPricingSearchEmpty.
  ///
  /// In en, this message translates to:
  /// **'No results'**
  String get adminPricingSearchEmpty;

  /// No description provided for @adminPricingRuleAmount.
  ///
  /// In en, this message translates to:
  /// **'Delivery fee (EGP)'**
  String get adminPricingRuleAmount;

  /// No description provided for @adminPricingAddRule.
  ///
  /// In en, this message translates to:
  /// **'Add rule'**
  String get adminPricingAddRule;

  /// No description provided for @adminPricingNoRules.
  ///
  /// In en, this message translates to:
  /// **'No manual rules yet. The default fee applies to every order.'**
  String get adminPricingNoRules;

  /// No description provided for @adminPricingRuleInactive.
  ///
  /// In en, this message translates to:
  /// **'Inactive'**
  String get adminPricingRuleInactive;

  /// No description provided for @adminPricingAmountEgp.
  ///
  /// In en, this message translates to:
  /// **'{amount} EGP'**
  String adminPricingAmountEgp(String amount);

  /// No description provided for @adminPricingDeleteRuleTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete this rule?'**
  String get adminPricingDeleteRuleTitle;

  /// No description provided for @adminPricingDeleteRuleBody.
  ///
  /// In en, this message translates to:
  /// **'Orders for {name} will fall back to the next rule in priority, or the default fee.'**
  String adminPricingDeleteRuleBody(String name);

  /// No description provided for @adminPricingRuleSaved.
  ///
  /// In en, this message translates to:
  /// **'Rule saved'**
  String get adminPricingRuleSaved;

  /// No description provided for @adminPricingRuleDeleted.
  ///
  /// In en, this message translates to:
  /// **'Rule deleted'**
  String get adminPricingRuleDeleted;

  /// No description provided for @adminPricingSelectTarget.
  ///
  /// In en, this message translates to:
  /// **'Choose a shop or region first'**
  String get adminPricingSelectTarget;

  /// No description provided for @adminPricingAmountInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a fee between 15 and 500 EGP'**
  String get adminPricingAmountInvalid;

  /// No description provided for @adminPricingAutoTitle.
  ///
  /// In en, this message translates to:
  /// **'Automatic pricing'**
  String get adminPricingAutoTitle;

  /// No description provided for @adminPricingAutoFormula.
  ///
  /// In en, this message translates to:
  /// **'Fee = max(15, base fee + per-km x road distance in km)'**
  String get adminPricingAutoFormula;

  /// No description provided for @adminPricingExampleDistance.
  ///
  /// In en, this message translates to:
  /// **'Example distance (km)'**
  String get adminPricingExampleDistance;

  /// No description provided for @adminPricingPreviewFare.
  ///
  /// In en, this message translates to:
  /// **'Fare for {km} km: {fare} EGP'**
  String adminPricingPreviewFare(String km, String fare);

  /// No description provided for @adminPricingAutoInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter valid numbers. Base fee up to 500, per km up to 50.'**
  String get adminPricingAutoInvalid;

  /// No description provided for @deliveryFeeFrom.
  ///
  /// In en, this message translates to:
  /// **'From {amount}'**
  String deliveryFeeFrom(String amount);

  /// No description provided for @deliveryFeeCalculating.
  ///
  /// In en, this message translates to:
  /// **'Calculating delivery fee…'**
  String get deliveryFeeCalculating;

  /// No description provided for @deliveryFeeUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t calculate the delivery fee'**
  String get deliveryFeeUnavailable;

  /// No description provided for @deliveryFeePickLocation.
  ///
  /// In en, this message translates to:
  /// **'Pick your delivery location to see the fee'**
  String get deliveryFeePickLocation;

  /// No description provided for @deliveryFeeUpdatedReviewTotal.
  ///
  /// In en, this message translates to:
  /// **'The delivery fee changed. Please review the new total, then place your order.'**
  String get deliveryFeeUpdatedReviewTotal;

  /// Merchant storefront: min order helper
  ///
  /// In en, this message translates to:
  /// **'The lowest order value the shop accepts.'**
  String get merchantMinOrderHelper;

  /// Merchant storefront: delivery time helper
  ///
  /// In en, this message translates to:
  /// **'Expected delivery time in minutes, shown to the customer.'**
  String get merchantDeliveryTimeHelper;

  /// Merchant storefront: note that delivery policy is set by the team
  ///
  /// In en, this message translates to:
  /// **'These values are set by the Delwaqty team. Contact support to change them.'**
  String get merchantDeliveryPolicyNote;

  /// Product form: barcodeScanToFill
  ///
  /// In en, this message translates to:
  /// **'Scan to fill'**
  String get barcodeScanToFill;

  /// Product form: barcodeDuplicateError
  ///
  /// In en, this message translates to:
  /// **'Another product in this store already uses this barcode'**
  String get barcodeDuplicateError;

  /// Scanner: scannerTitle
  ///
  /// In en, this message translates to:
  /// **'Scan barcode'**
  String get scannerTitle;

  /// Scanner: scannerTorch
  ///
  /// In en, this message translates to:
  /// **'Flashlight'**
  String get scannerTorch;

  /// Scanner: scannerEnterManually
  ///
  /// In en, this message translates to:
  /// **'Type barcode manually'**
  String get scannerEnterManually;

  /// Scanner: scannerManualHint
  ///
  /// In en, this message translates to:
  /// **'Barcode number'**
  String get scannerManualHint;

  /// Scanner: scannerAimHint
  ///
  /// In en, this message translates to:
  /// **'Point the camera at the product barcode'**
  String get scannerAimHint;

  /// Scanner: scannerPermissionNeeded
  ///
  /// In en, this message translates to:
  /// **'Camera access is needed to scan barcodes. You can still type the barcode manually.'**
  String get scannerPermissionNeeded;

  /// Scanner: scannerGrantPermission
  ///
  /// In en, this message translates to:
  /// **'Allow camera'**
  String get scannerGrantPermission;

  /// Scanner: scannerOpenSettings
  ///
  /// In en, this message translates to:
  /// **'Open settings'**
  String get scannerOpenSettings;

  /// Shown when required product modifier groups have no selection
  ///
  /// In en, this message translates to:
  /// **'Please select the required options first'**
  String get productModifierRequiredError;

  /// Merchant modifiers: modifiersManage
  ///
  /// In en, this message translates to:
  /// **'Modifiers'**
  String get modifiersManage;

  /// Merchant modifiers: modifierAddGroup
  ///
  /// In en, this message translates to:
  /// **'Add group'**
  String get modifierAddGroup;

  /// Merchant modifiers: modifierAddOption
  ///
  /// In en, this message translates to:
  /// **'Add option'**
  String get modifierAddOption;

  /// Merchant modifiers: modifierGroupTitle
  ///
  /// In en, this message translates to:
  /// **'Modifier group'**
  String get modifierGroupTitle;

  /// Merchant modifiers: modifierOptionTitle
  ///
  /// In en, this message translates to:
  /// **'Modifier option'**
  String get modifierOptionTitle;

  /// Merchant modifiers: modifierNameEn
  ///
  /// In en, this message translates to:
  /// **'Name (English)'**
  String get modifierNameEn;

  /// Merchant modifiers: modifierNameAr
  ///
  /// In en, this message translates to:
  /// **'Name (Arabic)'**
  String get modifierNameAr;

  /// Merchant modifiers: modifierPriceAdjustment
  ///
  /// In en, this message translates to:
  /// **'Price adjustment'**
  String get modifierPriceAdjustment;

  /// Merchant modifiers: modifierMaxSelections
  ///
  /// In en, this message translates to:
  /// **'Max selections (0 = unlimited)'**
  String get modifierMaxSelections;

  /// No description provided for @modifierMaxInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a whole number, 0 or more'**
  String get modifierMaxInvalid;

  /// Merchant modifiers: modifierEmptyGroups
  ///
  /// In en, this message translates to:
  /// **'No modifier groups yet'**
  String get modifierEmptyGroups;

  /// No description provided for @accountSuspendedBody.
  ///
  /// In en, this message translates to:
  /// **'Your admin access has been suspended. Contact the platform owner if you believe this is a mistake.'**
  String get accountSuspendedBody;

  /// No description provided for @appInvitationsTitle.
  ///
  /// In en, this message translates to:
  /// **'App download invitations'**
  String get appInvitationsTitle;

  /// No description provided for @appInvitationsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Your approved role has its own app. Download it here and sign in with the same account.'**
  String get appInvitationsSubtitle;

  /// No description provided for @appInvitationsEmpty.
  ///
  /// In en, this message translates to:
  /// **'There are no active app invitations for this account. Approved roles appear here after activation.'**
  String get appInvitationsEmpty;

  /// No description provided for @appInvitationsLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not check your invitations. Try again.'**
  String get appInvitationsLoadFailed;

  /// No description provided for @appInvitationUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This invitation is no longer active. Contact support if you need help.'**
  String get appInvitationUnavailable;

  /// No description provided for @appInvitationProvider.
  ///
  /// In en, this message translates to:
  /// **'Delwaqty Merchant'**
  String get appInvitationProvider;

  /// No description provided for @appInvitationDriver.
  ///
  /// In en, this message translates to:
  /// **'Delwaqty Delivery'**
  String get appInvitationDriver;

  /// No description provided for @appInvitationAdmin.
  ///
  /// In en, this message translates to:
  /// **'Delwaqty Admin'**
  String get appInvitationAdmin;

  /// No description provided for @appInvitationApproved.
  ///
  /// In en, this message translates to:
  /// **'Approved and active'**
  String get appInvitationApproved;

  /// No description provided for @appInvitationDownload.
  ///
  /// In en, this message translates to:
  /// **'Download the app'**
  String get appInvitationDownload;

  /// No description provided for @appInvitationDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading securely...'**
  String get appInvitationDownloading;

  /// No description provided for @appInvitationInstallReady.
  ///
  /// In en, this message translates to:
  /// **'The verified download is ready. Follow the installation prompt.'**
  String get appInvitationInstallReady;

  /// No description provided for @appInvitationInstall.
  ///
  /// In en, this message translates to:
  /// **'Install'**
  String get appInvitationInstall;

  /// No description provided for @appInvitationOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get appInvitationOpen;

  /// No description provided for @appInvitationUpdate.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get appInvitationUpdate;

  /// No description provided for @appInvitationUpToDate.
  ///
  /// In en, this message translates to:
  /// **'Installed and up to date'**
  String get appInvitationUpToDate;

  /// No description provided for @appInvitationDownloadFailed.
  ///
  /// In en, this message translates to:
  /// **'Download could not start. Check your connection and installation permission, then retry.'**
  String get appInvitationDownloadFailed;

  /// No description provided for @appInvitationsFooter.
  ///
  /// In en, this message translates to:
  /// **'Downloading an app does not grant a role. Access follows your current account approval. Android installation permission may be required.'**
  String get appInvitationsFooter;

  /// No description provided for @adminProviderPricing.
  ///
  /// In en, this message translates to:
  /// **'Merchant Pricing'**
  String get adminProviderPricing;

  /// No description provided for @adminProviderPricingDesc.
  ///
  /// In en, this message translates to:
  /// **'Set hourly and fixed rates for home-service merchants and category defaults'**
  String get adminProviderPricingDesc;

  /// No description provided for @providerPricingTabProviders.
  ///
  /// In en, this message translates to:
  /// **'Merchants'**
  String get providerPricingTabProviders;

  /// No description provided for @providerPricingTabCategories.
  ///
  /// In en, this message translates to:
  /// **'Category defaults'**
  String get providerPricingTabCategories;

  /// No description provided for @providerPricingSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search by name or city'**
  String get providerPricingSearchHint;

  /// No description provided for @providerPricingAllCategories.
  ///
  /// In en, this message translates to:
  /// **'All categories'**
  String get providerPricingAllCategories;

  /// No description provided for @providerPricingHourly.
  ///
  /// In en, this message translates to:
  /// **'Hourly rate'**
  String get providerPricingHourly;

  /// No description provided for @providerPricingFixedMin.
  ///
  /// In en, this message translates to:
  /// **'Fixed price from'**
  String get providerPricingFixedMin;

  /// No description provided for @providerPricingFixedMax.
  ///
  /// In en, this message translates to:
  /// **'Fixed price to'**
  String get providerPricingFixedMax;

  /// No description provided for @providerPricingNote.
  ///
  /// In en, this message translates to:
  /// **'Note (optional)'**
  String get providerPricingNote;

  /// No description provided for @providerPricingCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get providerPricingCustom;

  /// No description provided for @providerPricingCategoryDefault.
  ///
  /// In en, this message translates to:
  /// **'Category default'**
  String get providerPricingCategoryDefault;

  /// No description provided for @providerPricingPlatformDefault.
  ///
  /// In en, this message translates to:
  /// **'Platform default'**
  String get providerPricingPlatformDefault;

  /// No description provided for @providerPricingNoFixed.
  ///
  /// In en, this message translates to:
  /// **'No fixed price'**
  String get providerPricingNoFixed;

  /// No description provided for @providerPricingEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit pricing'**
  String get providerPricingEditTitle;

  /// No description provided for @providerPricingSaved.
  ///
  /// In en, this message translates to:
  /// **'Pricing updated'**
  String get providerPricingSaved;

  /// No description provided for @providerPricingFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not update pricing'**
  String get providerPricingFailed;

  /// No description provided for @providerPricingEmpty.
  ///
  /// In en, this message translates to:
  /// **'No merchants in your scope'**
  String get providerPricingEmpty;

  /// No description provided for @providerPricingReadOnlyHint.
  ///
  /// In en, this message translates to:
  /// **'Category defaults can be changed by the owner or country admins only'**
  String get providerPricingReadOnlyHint;

  /// No description provided for @providerPricingLeaveEmpty.
  ///
  /// In en, this message translates to:
  /// **'Leave empty to use the default'**
  String get providerPricingLeaveEmpty;

  /// No description provided for @providerMyPricing.
  ///
  /// In en, this message translates to:
  /// **'My pricing'**
  String get providerMyPricing;

  /// No description provided for @providerMyPricingAdminNote.
  ///
  /// In en, this message translates to:
  /// **'Prices are set by the administration. Contact support to request a change.'**
  String get providerMyPricingAdminNote;

  /// No description provided for @providerMyPricingEmpty.
  ///
  /// In en, this message translates to:
  /// **'No service profiles yet'**
  String get providerMyPricingEmpty;

  /// No description provided for @closesNextDay.
  ///
  /// In en, this message translates to:
  /// **'Closes next day'**
  String get closesNextDay;

  /// No description provided for @open24Hours.
  ///
  /// In en, this message translates to:
  /// **'Open 24 hours'**
  String get open24Hours;

  /// عنوان بطاقة التحصيل في تطبيق الكابتن
  ///
  /// In en, this message translates to:
  /// **'Cash to collect'**
  String get cashToCollectTitle;

  /// جسم بطاقة التحصيل
  ///
  /// In en, this message translates to:
  /// **'Delivered. Collect {amount} from the customer, then confirm.'**
  String cashToCollectBody(String amount);

  /// زر تم التحصيل
  ///
  /// In en, this message translates to:
  /// **'Cash collected'**
  String get collectCashCta;

  /// تأكيد التحصيل
  ///
  /// In en, this message translates to:
  /// **'Cash collected'**
  String get cashCollectedTitle;

  /// تأكيد تفاصيل التحصيل
  ///
  /// In en, this message translates to:
  /// **'Collected {amount}. It shows in your settlement.'**
  String cashCollectedBody(String amount);

  /// No description provided for @rateDriverAfterCollection.
  ///
  /// In en, this message translates to:
  /// **'You can rate the driver once the cash is collected.'**
  String get rateDriverAfterCollection;

  /// No description provided for @cashCollectionStateError.
  ///
  /// In en, this message translates to:
  /// **'Could not load the collection state. Check the connection and retry.'**
  String get cashCollectionStateError;

  /// No description provided for @driverReviewHint.
  ///
  /// In en, this message translates to:
  /// **'Write your review of the captain (optional)'**
  String get driverReviewHint;

  /// No description provided for @providerPricingInvalidInput.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid number within the allowed range'**
  String get providerPricingInvalidInput;

  /// No description provided for @providerPricingShowingOf.
  ///
  /// In en, this message translates to:
  /// **'Showing {shown} of {total}'**
  String providerPricingShowingOf(int shown, int total);

  /// No description provided for @providerPricingLoadMore.
  ///
  /// In en, this message translates to:
  /// **'Load more'**
  String get providerPricingLoadMore;

  /// No description provided for @otaTitle.
  ///
  /// In en, this message translates to:
  /// **'A new update is available'**
  String get otaTitle;

  /// No description provided for @otaIntro.
  ///
  /// In en, this message translates to:
  /// **'New improvements are ready to install.'**
  String get otaIntro;

  /// No description provided for @otaIntroHint.
  ///
  /// In en, this message translates to:
  /// **'The update will be downloaded and installed without reinstalling the app.'**
  String get otaIntroHint;

  /// No description provided for @otaDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading…'**
  String get otaDownloading;

  /// No description provided for @otaReadyTitle.
  ///
  /// In en, this message translates to:
  /// **'The update is ready to install'**
  String get otaReadyTitle;

  /// No description provided for @otaReadyBody.
  ///
  /// In en, this message translates to:
  /// **'The update has been downloaded. Tap Install to finish.'**
  String get otaReadyBody;

  /// No description provided for @otaPermissionBody.
  ///
  /// In en, this message translates to:
  /// **'Allow Delwaqty to install updates in the settings screen, then come back. The installation will continue by itself and the download is kept.'**
  String get otaPermissionBody;

  /// No description provided for @otaDownloadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not download the update. Check your connection and try again.'**
  String get otaDownloadFailed;

  /// No description provided for @otaInstallFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not start the installation. Tap Install to try again.'**
  String get otaInstallFailed;

  /// No description provided for @otaChecksumFailed.
  ///
  /// In en, this message translates to:
  /// **'The downloaded update could not be verified. Tap Update now to download it again.'**
  String get otaChecksumFailed;

  /// No description provided for @otaLater.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get otaLater;

  /// No description provided for @otaUpdateNow.
  ///
  /// In en, this message translates to:
  /// **'Update now'**
  String get otaUpdateNow;

  /// No description provided for @otaInstall.
  ///
  /// In en, this message translates to:
  /// **'Install'**
  String get otaInstall;

  /// No description provided for @otaRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get otaRetry;

  /// No description provided for @minVersionTitle.
  ///
  /// In en, this message translates to:
  /// **'Please update the app'**
  String get minVersionTitle;

  /// No description provided for @minVersionBody.
  ///
  /// In en, this message translates to:
  /// **'This version is too old to keep working. Update now to continue.'**
  String get minVersionBody;

  /// No description provided for @minVersionNoBuild.
  ///
  /// In en, this message translates to:
  /// **'The new version is not ready yet. Try again in a moment.'**
  String get minVersionNoBuild;

  /// No description provided for @whatsappLaunchUnavailable.
  ///
  /// In en, this message translates to:
  /// **'WhatsApp could not open. Copy the code and send it manually.'**
  String get whatsappLaunchUnavailable;

  /// No description provided for @whatsappOtpRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Too many requests. Please try again later.'**
  String get whatsappOtpRateLimited;

  /// No description provided for @whatsappNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'WhatsApp verification is not available yet. You can still sign in with Google.'**
  String get whatsappNotConfigured;

  /// No description provided for @approved.
  ///
  /// In en, this message translates to:
  /// **'Approved'**
  String get approved;

  /// No description provided for @settled.
  ///
  /// In en, this message translates to:
  /// **'Settled'**
  String get settled;

  /// No description provided for @collected.
  ///
  /// In en, this message translates to:
  /// **'Collected'**
  String get collected;

  /// No description provided for @outstanding.
  ///
  /// In en, this message translates to:
  /// **'Outstanding'**
  String get outstanding;

  /// No description provided for @underReview.
  ///
  /// In en, this message translates to:
  /// **'Under Review'**
  String get underReview;

  /// No description provided for @failed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get failed;

  /// No description provided for @reconciliation.
  ///
  /// In en, this message translates to:
  /// **'Reconciliation'**
  String get reconciliation;

  /// No description provided for @totalCollected.
  ///
  /// In en, this message translates to:
  /// **'Total Collected'**
  String get totalCollected;

  /// No description provided for @approvedSettlements.
  ///
  /// In en, this message translates to:
  /// **'Approved Settlements'**
  String get approvedSettlements;

  /// No description provided for @closingOutstanding.
  ///
  /// In en, this message translates to:
  /// **'Closing Outstanding'**
  String get closingOutstanding;

  /// No description provided for @collectionLedger.
  ///
  /// In en, this message translates to:
  /// **'Collection Ledger'**
  String get collectionLedger;

  /// No description provided for @noCollections.
  ///
  /// In en, this message translates to:
  /// **'No collections'**
  String get noCollections;

  /// No description provided for @noCollectionsYet.
  ///
  /// In en, this message translates to:
  /// **'No received top-ups in this region yet.'**
  String get noCollectionsYet;

  /// No description provided for @platformCollectionsAllRegions.
  ///
  /// In en, this message translates to:
  /// **'Platform Collections (all regions)'**
  String get platformCollectionsAllRegions;

  /// No description provided for @platformSettlementsAllRegions.
  ///
  /// In en, this message translates to:
  /// **'Platform Settlements (all regions)'**
  String get platformSettlementsAllRegions;

  /// No description provided for @graceLimitLabel.
  ///
  /// In en, this message translates to:
  /// **'Limit'**
  String get graceLimitLabel;

  /// No description provided for @graceUsedLabel.
  ///
  /// In en, this message translates to:
  /// **'Used'**
  String get graceUsedLabel;

  /// No description provided for @graceRemainingLabel.
  ///
  /// In en, this message translates to:
  /// **'Remaining'**
  String get graceRemainingLabel;

  /// No description provided for @revokeSanctionConfirm.
  ///
  /// In en, this message translates to:
  /// **'Revoke {type} for {role}?'**
  String revokeSanctionConfirm(Object role, Object type);

  /// No description provided for @adminRegionScopeTitle.
  ///
  /// In en, this message translates to:
  /// **'Region Scope'**
  String get adminRegionScopeTitle;

  /// No description provided for @adminRegionSelectUser.
  ///
  /// In en, this message translates to:
  /// **'Select an admin user to manage scope'**
  String get adminRegionSelectUser;

  /// No description provided for @adminRegionScopeSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Assign region scope to admin-tier users at any level (governorate, markaz, district, village, ...). An admin with no assignments is global.'**
  String get adminRegionScopeSubtitle;

  /// No description provided for @adminManagement.
  ///
  /// In en, this message translates to:
  /// **'Admin management'**
  String get adminManagement;

  /// No description provided for @customerTourStep1Title.
  ///
  /// In en, this message translates to:
  /// **'Explore everything around you'**
  String get customerTourStep1Title;

  /// No description provided for @customerTourStep1Body.
  ///
  /// In en, this message translates to:
  /// **'Restaurants, markets, home services and more, all from the main screen in front of you.'**
  String get customerTourStep1Body;

  /// No description provided for @customerTourStep3Title.
  ///
  /// In en, this message translates to:
  /// **'Track your order live'**
  String get customerTourStep3Title;

  /// No description provided for @customerTourStep3Body.
  ///
  /// In en, this message translates to:
  /// **'Follow your order on the map and get a notification at every step until it reaches your door.'**
  String get customerTourStep3Body;

  /// No description provided for @customerTourStep4Title.
  ///
  /// In en, this message translates to:
  /// **'Your wallet and rewards'**
  String get customerTourStep4Title;

  /// No description provided for @customerTourStep4Body.
  ///
  /// In en, this message translates to:
  /// **'Keep an eye on your wallet balance and collect reward points with every order.'**
  String get customerTourStep4Body;

  /// No description provided for @customerTourStep5Title.
  ///
  /// In en, this message translates to:
  /// **'Menu and notifications'**
  String get customerTourStep5Title;

  /// No description provided for @customerTourStep5Body.
  ///
  /// In en, this message translates to:
  /// **'From the side menu you reach your orders, profile and complaints, and the bell keeps you up to date.'**
  String get customerTourStep5Body;

  /// No description provided for @merchantGuideStep1Title.
  ///
  /// In en, this message translates to:
  /// **'Open your products'**
  String get merchantGuideStep1Title;

  /// No description provided for @merchantGuideStep1Body.
  ///
  /// In en, this message translates to:
  /// **'From your dashboard, open the products screen to see and manage everything you sell.'**
  String get merchantGuideStep1Body;

  /// No description provided for @merchantGuideStep2Title.
  ///
  /// In en, this message translates to:
  /// **'Tap the add button'**
  String get merchantGuideStep2Title;

  /// No description provided for @merchantGuideStep2Body.
  ///
  /// In en, this message translates to:
  /// **'Tap the + button to start adding a new product to your catalog.'**
  String get merchantGuideStep2Body;

  /// No description provided for @merchantGuideStep3Title.
  ///
  /// In en, this message translates to:
  /// **'A real photo and a clear name'**
  String get merchantGuideStep3Title;

  /// No description provided for @merchantGuideStep3Body.
  ///
  /// In en, this message translates to:
  /// **'Add a real photo, a clear name and a short description so customers buy faster.'**
  String get merchantGuideStep3Body;

  /// No description provided for @merchantGuideStep4Title.
  ///
  /// In en, this message translates to:
  /// **'Price and stock'**
  String get merchantGuideStep4Title;

  /// No description provided for @merchantGuideStep4Body.
  ///
  /// In en, this message translates to:
  /// **'Set the right price and keep the quantity up to date so customers always see what is available.'**
  String get merchantGuideStep4Body;

  /// No description provided for @merchantGuideStep5Title.
  ///
  /// In en, this message translates to:
  /// **'Save and start selling'**
  String get merchantGuideStep5Title;

  /// No description provided for @merchantGuideStep5Body.
  ///
  /// In en, this message translates to:
  /// **'Once you save, the product is in your catalog and customers see it whenever it\'s available - you can edit or pause it anytime.'**
  String get merchantGuideStep5Body;

  /// No description provided for @merchantGuideOpenTooltip.
  ///
  /// In en, this message translates to:
  /// **'How to add products'**
  String get merchantGuideOpenTooltip;

  /// No description provided for @cashierLicenseTitle.
  ///
  /// In en, this message translates to:
  /// **'Cashier license'**
  String get cashierLicenseTitle;

  /// No description provided for @cashierLicenseStartTrial.
  ///
  /// In en, this message translates to:
  /// **'Start 30-day free trial'**
  String get cashierLicenseStartTrial;

  /// No description provided for @cashierLicenseIssuePaid.
  ///
  /// In en, this message translates to:
  /// **'Issue a paid license'**
  String get cashierLicenseIssuePaid;

  /// No description provided for @cashierLicenseYourKey.
  ///
  /// In en, this message translates to:
  /// **'License key'**
  String get cashierLicenseYourKey;

  /// No description provided for @cashierLicenseKeyHint.
  ///
  /// In en, this message translates to:
  /// **'Enter this code in the Delwaqty Cashier app. Keep it private.'**
  String get cashierLicenseKeyHint;

  /// No description provided for @cashierLicenseCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy code'**
  String get cashierLicenseCopy;

  /// No description provided for @cashierLicenseCopied.
  ///
  /// In en, this message translates to:
  /// **'Code copied'**
  String get cashierLicenseCopied;

  /// No description provided for @cashierLicenseNone.
  ///
  /// In en, this message translates to:
  /// **'No license yet'**
  String get cashierLicenseNone;

  /// No description provided for @cashierLicenseDaysOptional.
  ///
  /// In en, this message translates to:
  /// **'Days (optional)'**
  String get cashierLicenseDaysOptional;

  /// No description provided for @cashierLicenseTrialUsed.
  ///
  /// In en, this message translates to:
  /// **'The free trial was already used for this shop.'**
  String get cashierLicenseTrialUsed;

  /// No description provided for @cashierLicenseAdminOnly.
  ///
  /// In en, this message translates to:
  /// **'Paid licenses are issued by the platform owner only.'**
  String get cashierLicenseAdminOnly;

  /// No description provided for @cashierLicenseNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'You are not allowed to issue a license for this shop.'**
  String get cashierLicenseNotAllowed;

  /// No description provided for @cashierLicenseIssueFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not issue the license. Try again.'**
  String get cashierLicenseIssueFailed;

  /// No description provided for @cashierLicenseInvalidDays.
  ///
  /// In en, this message translates to:
  /// **'Days must be between 1 and 400.'**
  String get cashierLicenseInvalidDays;

  /// No description provided for @cashierLicenseNeverExpires.
  ///
  /// In en, this message translates to:
  /// **'Never expires'**
  String get cashierLicenseNeverExpires;

  /// No description provided for @cashierLicenseExpiresOn.
  ///
  /// In en, this message translates to:
  /// **'Expires {date}'**
  String cashierLicenseExpiresOn(String date);

  /// No description provided for @cashierLicensePrices.
  ///
  /// In en, this message translates to:
  /// **'Cashier license prices'**
  String get cashierLicensePrices;

  /// No description provided for @cashierLicensePlanWithPrice.
  ///
  /// In en, this message translates to:
  /// **'{plan}: {price} EGP'**
  String cashierLicensePlanWithPrice(String plan, int price);

  /// No description provided for @cashierLicensePlanPriceSoon.
  ///
  /// In en, this message translates to:
  /// **'{plan}: price coming soon'**
  String cashierLicensePlanPriceSoon(String plan);

  /// No description provided for @cashierLicensePlanTrial.
  ///
  /// In en, this message translates to:
  /// **'Free trial'**
  String get cashierLicensePlanTrial;

  /// No description provided for @cashierLicensePlanMonthly.
  ///
  /// In en, this message translates to:
  /// **'Monthly'**
  String get cashierLicensePlanMonthly;

  /// No description provided for @cashierLicensePlanBimonthly.
  ///
  /// In en, this message translates to:
  /// **'Two months'**
  String get cashierLicensePlanBimonthly;

  /// No description provided for @cashierLicensePricesUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load the prices'**
  String get cashierLicensePricesUnavailable;

  /// No description provided for @cashierLicensePlanQuarterly.
  ///
  /// In en, this message translates to:
  /// **'Quarterly'**
  String get cashierLicensePlanQuarterly;

  /// No description provided for @cashierLicensePlanSemiannual.
  ///
  /// In en, this message translates to:
  /// **'Six months'**
  String get cashierLicensePlanSemiannual;

  /// No description provided for @cashierLicensePlanAnnual.
  ///
  /// In en, this message translates to:
  /// **'Annual'**
  String get cashierLicensePlanAnnual;

  /// No description provided for @cashierLicensePlanLifetime.
  ///
  /// In en, this message translates to:
  /// **'Lifetime'**
  String get cashierLicensePlanLifetime;

  /// No description provided for @cashierLicenseOpen.
  ///
  /// In en, this message translates to:
  /// **'Cashier license'**
  String get cashierLicenseOpen;

  /// No description provided for @cashierLicenseIssue.
  ///
  /// In en, this message translates to:
  /// **'Issue'**
  String get cashierLicenseIssue;

  /// No description provided for @cashierLicenseStatusIssued.
  ///
  /// In en, this message translates to:
  /// **'Issued, not activated'**
  String get cashierLicenseStatusIssued;

  /// No description provided for @cashierLicenseStatusActive.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get cashierLicenseStatusActive;

  /// No description provided for @cashierLicenseStatusExpired.
  ///
  /// In en, this message translates to:
  /// **'Expired'**
  String get cashierLicenseStatusExpired;

  /// No description provided for @cashierLicenseStatusSuspended.
  ///
  /// In en, this message translates to:
  /// **'Suspended'**
  String get cashierLicenseStatusSuspended;

  /// No description provided for @cancelOrderConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Cancel this order? If you already paid, the amount is refunded.'**
  String get cancelOrderConfirmBody;

  /// No description provided for @cancelOrderLimitNote.
  ///
  /// In en, this message translates to:
  /// **'You can cancel 2 orders per month. A third cancellation in the same month suspends your account for a few days. If that happens, contact support in the app to explain the repeated cancellations.'**
  String get cancelOrderLimitNote;

  /// No description provided for @cancelOrderKeep.
  ///
  /// In en, this message translates to:
  /// **'Keep order'**
  String get cancelOrderKeep;

  /// No description provided for @cancelOrderDone.
  ///
  /// In en, this message translates to:
  /// **'Order cancelled'**
  String get cancelOrderDone;

  /// No description provided for @cancelOrderOutForDelivery.
  ///
  /// In en, this message translates to:
  /// **'The order is already out for delivery and cannot be cancelled here.'**
  String get cancelOrderOutForDelivery;

  /// No description provided for @cancelOrderNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'This order can no longer be cancelled.'**
  String get cancelOrderNotAllowed;

  /// No description provided for @cancelOrderFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not cancel the order. Try again.'**
  String get cancelOrderFailed;

  /// No description provided for @refundRequestTitle.
  ///
  /// In en, this message translates to:
  /// **'Request a refund'**
  String get refundRequestTitle;

  /// No description provided for @refundReasonMissingItem.
  ///
  /// In en, this message translates to:
  /// **'Item missing'**
  String get refundReasonMissingItem;

  /// No description provided for @refundReasonWrongItem.
  ///
  /// In en, this message translates to:
  /// **'Wrong item'**
  String get refundReasonWrongItem;

  /// No description provided for @refundReasonQuality.
  ///
  /// In en, this message translates to:
  /// **'Quality problem'**
  String get refundReasonQuality;

  /// No description provided for @refundReasonLate.
  ///
  /// In en, this message translates to:
  /// **'Arrived too late'**
  String get refundReasonLate;

  /// No description provided for @refundReasonDamaged.
  ///
  /// In en, this message translates to:
  /// **'Damaged'**
  String get refundReasonDamaged;

  /// No description provided for @refundReasonOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get refundReasonOther;

  /// No description provided for @refundDetailsHint.
  ///
  /// In en, this message translates to:
  /// **'Tell us what happened (optional)'**
  String get refundDetailsHint;

  /// No description provided for @refundSubmit.
  ///
  /// In en, this message translates to:
  /// **'Send request'**
  String get refundSubmit;

  /// No description provided for @refundRequestSent.
  ///
  /// In en, this message translates to:
  /// **'Refund request sent'**
  String get refundRequestSent;

  /// No description provided for @refundStatusPending.
  ///
  /// In en, this message translates to:
  /// **'Refund request under review'**
  String get refundStatusPending;

  /// No description provided for @refundStatusApproved.
  ///
  /// In en, this message translates to:
  /// **'Refund added to your wallet:'**
  String get refundStatusApproved;

  /// No description provided for @refundStatusRejected.
  ///
  /// In en, this message translates to:
  /// **'Refund request rejected'**
  String get refundStatusRejected;

  /// No description provided for @refundErrorAlready.
  ///
  /// In en, this message translates to:
  /// **'A refund request already exists for this order.'**
  String get refundErrorAlready;

  /// No description provided for @refundErrorWindow.
  ///
  /// In en, this message translates to:
  /// **'The 14-day refund window has passed.'**
  String get refundErrorWindow;

  /// No description provided for @refundErrorNotEligible.
  ///
  /// In en, this message translates to:
  /// **'This order is not eligible for a refund.'**
  String get refundErrorNotEligible;

  /// No description provided for @refundErrorGeneric.
  ///
  /// In en, this message translates to:
  /// **'Could not send the refund request. Try again.'**
  String get refundErrorGeneric;

  /// No description provided for @returnRequestTitle.
  ///
  /// In en, this message translates to:
  /// **'Request a return'**
  String get returnRequestTitle;

  /// No description provided for @returnPolicyWarning.
  ///
  /// In en, this message translates to:
  /// **'Cash is refunded only by returning the order. The goods must be in good condition and must not be food or drink. You bear both delivery costs: the original delivery and the return delivery.'**
  String get returnPolicyWarning;

  /// No description provided for @returnCashBackHint.
  ///
  /// In en, this message translates to:
  /// **'Goods price: {goods} EGP. The original delivery ({delivery} EGP) is not refunded; the return delivery is deducted from the refund.'**
  String returnCashBackHint(String goods, String delivery);

  /// No description provided for @returnFoodNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'Food and drink can\'t be returned.'**
  String get returnFoodNotAllowed;

  /// No description provided for @returnUseReturn.
  ///
  /// In en, this message translates to:
  /// **'Cash orders are refunded only by return.'**
  String get returnUseReturn;

  /// No description provided for @returnRequestSent.
  ///
  /// In en, this message translates to:
  /// **'Return request sent'**
  String get returnRequestSent;

  /// No description provided for @returnStatusPending.
  ///
  /// In en, this message translates to:
  /// **'Return request under review'**
  String get returnStatusPending;

  /// No description provided for @returnStatusApproved.
  ///
  /// In en, this message translates to:
  /// **'Return approved — cash back:'**
  String get returnStatusApproved;

  /// No description provided for @returnAwaitingHandover.
  ///
  /// In en, this message translates to:
  /// **'Cash will be handed to you when the return is collected.'**
  String get returnAwaitingHandover;

  /// No description provided for @returnHanded.
  ///
  /// In en, this message translates to:
  /// **'Cash handed back.'**
  String get returnHanded;

  /// No description provided for @adminReturnKind.
  ///
  /// In en, this message translates to:
  /// **'Return (cash)'**
  String get adminReturnKind;

  /// No description provided for @adminRefundKind.
  ///
  /// In en, this message translates to:
  /// **'Refund (wallet)'**
  String get adminRefundKind;

  /// No description provided for @adminReturnCondition.
  ///
  /// In en, this message translates to:
  /// **'Goods are in good condition'**
  String get adminReturnCondition;

  /// No description provided for @adminReturnConditionRequired.
  ///
  /// In en, this message translates to:
  /// **'Confirm the goods are in good condition first'**
  String get adminReturnConditionRequired;

  /// No description provided for @adminReturnFeeHint.
  ///
  /// In en, this message translates to:
  /// **'Return delivery fee (EGP)'**
  String get adminReturnFeeHint;

  /// No description provided for @adminReturnFeeRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter the return delivery fee'**
  String get adminReturnFeeRequired;

  /// No description provided for @adminReturnApproveBody.
  ///
  /// In en, this message translates to:
  /// **'Cash back to the customer (goods minus return delivery):'**
  String get adminReturnApproveBody;

  /// No description provided for @adminReturnConfirmHanded.
  ///
  /// In en, this message translates to:
  /// **'Confirm cash handed'**
  String get adminReturnConfirmHanded;

  /// No description provided for @adminReturnHanded.
  ///
  /// In en, this message translates to:
  /// **'Cash handover recorded'**
  String get adminReturnHanded;

  /// No description provided for @adminRefundRequests.
  ///
  /// In en, this message translates to:
  /// **'Refund requests'**
  String get adminRefundRequests;

  /// No description provided for @adminRefundNone.
  ///
  /// In en, this message translates to:
  /// **'No pending refund requests'**
  String get adminRefundNone;

  /// No description provided for @adminRefundApproveBody.
  ///
  /// In en, this message translates to:
  /// **'Credit this amount to the customer\'s wallet:'**
  String get adminRefundApproveBody;

  /// No description provided for @adminRefundRejectHint.
  ///
  /// In en, this message translates to:
  /// **'Reason shown to the customer'**
  String get adminRefundRejectHint;

  /// No description provided for @adminRefundNoteRequired.
  ///
  /// In en, this message translates to:
  /// **'A reason is required to reject'**
  String get adminRefundNoteRequired;

  /// No description provided for @adminRefundApproved.
  ///
  /// In en, this message translates to:
  /// **'Refund approved and credited'**
  String get adminRefundApproved;

  /// No description provided for @adminRefundRejected.
  ///
  /// In en, this message translates to:
  /// **'Refund request rejected'**
  String get adminRefundRejected;

  /// No description provided for @merchantPayouts.
  ///
  /// In en, this message translates to:
  /// **'Payouts and ledger'**
  String get merchantPayouts;

  /// No description provided for @payoutRequest.
  ///
  /// In en, this message translates to:
  /// **'Request payout'**
  String get payoutRequest;

  /// No description provided for @payoutRequested.
  ///
  /// In en, this message translates to:
  /// **'Payout request sent'**
  String get payoutRequested;

  /// No description provided for @payoutRequestsTitle.
  ///
  /// In en, this message translates to:
  /// **'Payout requests'**
  String get payoutRequestsTitle;

  /// No description provided for @payoutLedgerTitle.
  ///
  /// In en, this message translates to:
  /// **'Ledger'**
  String get payoutLedgerTitle;

  /// No description provided for @payoutLedgerEmpty.
  ///
  /// In en, this message translates to:
  /// **'No ledger entries yet'**
  String get payoutLedgerEmpty;

  /// No description provided for @payoutStatusApproved.
  ///
  /// In en, this message translates to:
  /// **'Approved'**
  String get payoutStatusApproved;

  /// No description provided for @payoutErrorBalance.
  ///
  /// In en, this message translates to:
  /// **'The amount is more than your available balance.'**
  String get payoutErrorBalance;

  /// No description provided for @payoutErrorPending.
  ///
  /// In en, this message translates to:
  /// **'You already have a pending payout request.'**
  String get payoutErrorPending;

  /// No description provided for @payoutErrorAmount.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid amount (up to 2 decimals).'**
  String get payoutErrorAmount;

  /// No description provided for @payoutErrorGeneric.
  ///
  /// In en, this message translates to:
  /// **'Could not complete the payout action. Try again.'**
  String get payoutErrorGeneric;

  /// No description provided for @payoutErrorForbidden.
  ///
  /// In en, this message translates to:
  /// **'You don\'t have permission to do this.'**
  String get payoutErrorForbidden;

  /// No description provided for @adminPayoutRequests.
  ///
  /// In en, this message translates to:
  /// **'Payout requests'**
  String get adminPayoutRequests;

  /// No description provided for @adminPayoutNone.
  ///
  /// In en, this message translates to:
  /// **'No pending payout requests'**
  String get adminPayoutNone;

  /// No description provided for @adminPayoutApproveBody.
  ///
  /// In en, this message translates to:
  /// **'Approve and debit the merchant ledger by:'**
  String get adminPayoutApproveBody;

  /// No description provided for @adminPayoutApproved.
  ///
  /// In en, this message translates to:
  /// **'Payout approved'**
  String get adminPayoutApproved;

  /// No description provided for @adminPayoutRejected.
  ///
  /// In en, this message translates to:
  /// **'Payout rejected'**
  String get adminPayoutRejected;

  /// No description provided for @payoutErrorMerchantUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Payouts are not supported yet for accounts with more than one shop, or without a shop.'**
  String get payoutErrorMerchantUnsupported;

  /// No description provided for @adminPayoutManualNote.
  ///
  /// In en, this message translates to:
  /// **'Approving only records the debit in the merchant ledger. The actual transfer (InstaPay, Vodafone Cash or cash) is done manually by staff.'**
  String get adminPayoutManualNote;

  /// No description provided for @adminWithdrawalApproveBody.
  ///
  /// In en, this message translates to:
  /// **'Approve this withdrawal. The amount was already held from the driver\'s balance when the request was created.'**
  String get adminWithdrawalApproveBody;

  /// No description provided for @adminWithdrawalApproved.
  ///
  /// In en, this message translates to:
  /// **'Withdrawal approved'**
  String get adminWithdrawalApproved;

  /// No description provided for @adminWithdrawalRejected.
  ///
  /// In en, this message translates to:
  /// **'Withdrawal rejected — the held amount was returned to the driver'**
  String get adminWithdrawalRejected;

  /// No description provided for @adminWithdrawalMarkedPaid.
  ///
  /// In en, this message translates to:
  /// **'Withdrawal marked as paid'**
  String get adminWithdrawalMarkedPaid;

  /// No description provided for @adminWithdrawalMarkPaid.
  ///
  /// In en, this message translates to:
  /// **'Mark paid'**
  String get adminWithdrawalMarkPaid;

  /// No description provided for @adminWithdrawalMarkPaidBody.
  ///
  /// In en, this message translates to:
  /// **'Record that the bank transfer for this withdrawal was sent?'**
  String get adminWithdrawalMarkPaidBody;

  /// No description provided for @adminWithdrawalManualNote.
  ///
  /// In en, this message translates to:
  /// **'Approving only authorizes the transfer. The amount was already held from the driver\'s balance at request time; marking paid only records that the bank transfer was sent.'**
  String get adminWithdrawalManualNote;

  /// No description provided for @adminWithdrawalRejectHint.
  ///
  /// In en, this message translates to:
  /// **'Reason shown to the driver'**
  String get adminWithdrawalRejectHint;

  /// No description provided for @adminWithdrawalNone.
  ///
  /// In en, this message translates to:
  /// **'No withdrawal requests'**
  String get adminWithdrawalNone;

  /// No description provided for @adminPayoutReverse.
  ///
  /// In en, this message translates to:
  /// **'Reverse payout'**
  String get adminPayoutReverse;

  /// No description provided for @adminPayoutReverseHint.
  ///
  /// In en, this message translates to:
  /// **'Reason shown to the merchant'**
  String get adminPayoutReverseHint;

  /// No description provided for @adminPayoutReversed.
  ///
  /// In en, this message translates to:
  /// **'Payout reversed'**
  String get adminPayoutReversed;

  /// No description provided for @adminPayoutMarkedPaid.
  ///
  /// In en, this message translates to:
  /// **'Payout marked as paid'**
  String get adminPayoutMarkedPaid;

  /// No description provided for @adminPayoutMarkPaid.
  ///
  /// In en, this message translates to:
  /// **'Mark paid'**
  String get adminPayoutMarkPaid;

  /// No description provided for @adminPayoutMarkPaidBody.
  ///
  /// In en, this message translates to:
  /// **'Record that the bank transfer for this payout was sent?'**
  String get adminPayoutMarkPaidBody;

  /// No description provided for @payoutStatusReversed.
  ///
  /// In en, this message translates to:
  /// **'Reversed'**
  String get payoutStatusReversed;

  /// No description provided for @cartConflictTitle.
  ///
  /// In en, this message translates to:
  /// **'Items from another store'**
  String get cartConflictTitle;

  /// No description provided for @cartConflictMessage.
  ///
  /// In en, this message translates to:
  /// **'Your cart has items from {merchantName}. Adding this item will clear them and start a new cart from this store.'**
  String cartConflictMessage(String merchantName);

  /// No description provided for @cartConflictStartNew.
  ///
  /// In en, this message translates to:
  /// **'Start new cart'**
  String get cartConflictStartNew;

  /// No description provided for @cartConflictMultiTitle.
  ///
  /// In en, this message translates to:
  /// **'Add from another store?'**
  String get cartConflictMultiTitle;

  /// No description provided for @cartConflictMultiMessage.
  ///
  /// In en, this message translates to:
  /// **'Your cart has items from {merchantName}. You can add from this store too - only 5 EGP extra delivery for the extra store.'**
  String cartConflictMultiMessage(String merchantName);

  /// No description provided for @cartConflictMultiAdd.
  ///
  /// In en, this message translates to:
  /// **'Add from another store (+5 EGP)'**
  String get cartConflictMultiAdd;

  /// No description provided for @cartMultiStoreFeeNote.
  ///
  /// In en, this message translates to:
  /// **'+5 EGP delivery for every extra store'**
  String get cartMultiStoreFeeNote;

  /// No description provided for @cartOtherStoresLabel.
  ///
  /// In en, this message translates to:
  /// **'Your cart has items from other stores'**
  String get cartOtherStoresLabel;

  /// No description provided for @checkoutOrdersPartialFailure.
  ///
  /// In en, this message translates to:
  /// **'Orders from {count} stores went through, but the rest hit a problem. The placed ones are in My Orders.'**
  String checkoutOrdersPartialFailure(int count);

  /// No description provided for @checkoutOrdersAlreadyPlaced.
  ///
  /// In en, this message translates to:
  /// **'These orders were already placed. You\'ll find them in My Orders.'**
  String get checkoutOrdersAlreadyPlaced;

  /// No description provided for @fulfillmentTypeLabel.
  ///
  /// In en, this message translates to:
  /// **'Fulfillment type'**
  String get fulfillmentTypeLabel;

  /// No description provided for @fulfillmentTypeDelivery.
  ///
  /// In en, this message translates to:
  /// **'Delivery'**
  String get fulfillmentTypeDelivery;

  /// No description provided for @fulfillmentTypeShipping.
  ///
  /// In en, this message translates to:
  /// **'Shipping'**
  String get fulfillmentTypeShipping;

  /// No description provided for @fulfillmentTypeHelper.
  ///
  /// In en, this message translates to:
  /// **'A store that ships to governorates never shares a cart with other stores.'**
  String get fulfillmentTypeHelper;

  /// No description provided for @appSection.
  ///
  /// In en, this message translates to:
  /// **'App'**
  String get appSection;

  /// No description provided for @chooseAppLanguage.
  ///
  /// In en, this message translates to:
  /// **'Choose the app language'**
  String get chooseAppLanguage;

  /// No description provided for @languageChangeAnytime.
  ///
  /// In en, this message translates to:
  /// **'You can change the app language at any time.'**
  String get languageChangeAnytime;

  /// No description provided for @contactUs.
  ///
  /// In en, this message translates to:
  /// **'Contact us'**
  String get contactUs;

  /// No description provided for @adminDeliveryPricing.
  ///
  /// In en, this message translates to:
  /// **'Delivery pricing'**
  String get adminDeliveryPricing;

  /// No description provided for @adminDeliveryPricingNote.
  ///
  /// In en, this message translates to:
  /// **'Changes apply to new delivery requests only. Rides already requested keep their price.'**
  String get adminDeliveryPricingNote;

  /// No description provided for @adminPricingBaseFee.
  ///
  /// In en, this message translates to:
  /// **'Base fee'**
  String get adminPricingBaseFee;

  /// No description provided for @adminPricingPerKm.
  ///
  /// In en, this message translates to:
  /// **'Per km'**
  String get adminPricingPerKm;

  /// No description provided for @adminPricingPerKg.
  ///
  /// In en, this message translates to:
  /// **'Per kg'**
  String get adminPricingPerKg;

  /// No description provided for @adminPricingMinFee.
  ///
  /// In en, this message translates to:
  /// **'Minimum fee'**
  String get adminPricingMinFee;

  /// No description provided for @adminPricingPriorityX.
  ///
  /// In en, this message translates to:
  /// **'Priority multiplier'**
  String get adminPricingPriorityX;

  /// No description provided for @adminPricingExpressX.
  ///
  /// In en, this message translates to:
  /// **'Express multiplier'**
  String get adminPricingExpressX;

  /// No description provided for @adminPricingActive.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get adminPricingActive;

  /// No description provided for @adminPricingInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter valid numbers. Fees: base and minimum up to 500, per km and per kg up to 50. Multipliers between 1 and 3.'**
  String get adminPricingInvalid;

  /// No description provided for @adminPricingNotSaved.
  ///
  /// In en, this message translates to:
  /// **'Not saved. You do not have permission to change delivery pricing.'**
  String get adminPricingNotSaved;

  /// No description provided for @adminPricingDisableWarning.
  ///
  /// In en, this message translates to:
  /// **'Turning this off blocks new requests of this service type until it is turned on again.'**
  String get adminPricingDisableWarning;

  /// No description provided for @adminPricingConfirmSample.
  ///
  /// In en, this message translates to:
  /// **'Sample fare for 5 km, 1 kg, standard: {fare}'**
  String adminPricingConfirmSample(String fare);

  /// No description provided for @adminPricingConfirmOff.
  ///
  /// In en, this message translates to:
  /// **'This service will be turned off. New requests will be blocked.'**
  String get adminPricingConfirmOff;

  /// No description provided for @permShopTypesManage.
  ///
  /// In en, this message translates to:
  /// **'Manage shop types'**
  String get permShopTypesManage;

  /// No description provided for @adminPricingSaved.
  ///
  /// In en, this message translates to:
  /// **'Pricing saved'**
  String get adminPricingSaved;

  /// No description provided for @adminPricingReadOnly.
  ///
  /// In en, this message translates to:
  /// **'Only country-level admins and the owner can edit prices. You can view them here.'**
  String get adminPricingReadOnly;

  /// No description provided for @adminPricingConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Save pricing for {service}?'**
  String adminPricingConfirmTitle(String service);

  /// No description provided for @adminPricingConfirmNewOnly.
  ///
  /// In en, this message translates to:
  /// **'Applies to new requests only.'**
  String get adminPricingConfirmNewOnly;

  /// No description provided for @loginSecurityTitle.
  ///
  /// In en, this message translates to:
  /// **'Login and security'**
  String get loginSecurityTitle;

  /// No description provided for @showSavedPassword.
  ///
  /// In en, this message translates to:
  /// **'Show my saved password'**
  String get showSavedPassword;

  /// No description provided for @savedPasswordTitle.
  ///
  /// In en, this message translates to:
  /// **'Saved password'**
  String get savedPasswordTitle;

  /// No description provided for @noSavedPassword.
  ///
  /// In en, this message translates to:
  /// **'No password is saved on this device. Turn on fingerprint login to save it here.'**
  String get noSavedPassword;

  /// No description provided for @deviceLockReason.
  ///
  /// In en, this message translates to:
  /// **'Confirm it is you with your fingerprint or phone lock'**
  String get deviceLockReason;

  /// No description provided for @deviceLockFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not confirm your identity. Nothing was changed.'**
  String get deviceLockFailed;

  /// No description provided for @setLoginPassword.
  ///
  /// In en, this message translates to:
  /// **'Set or change login password'**
  String get setLoginPassword;

  /// No description provided for @setLoginPasswordHint.
  ///
  /// In en, this message translates to:
  /// **'Use this password with your email or username to sign in.'**
  String get setLoginPasswordHint;

  /// No description provided for @loginPasswordSaved.
  ///
  /// In en, this message translates to:
  /// **'Password saved. You can sign in with it now.'**
  String get loginPasswordSaved;

  /// No description provided for @changeEmail.
  ///
  /// In en, this message translates to:
  /// **'Change email'**
  String get changeEmail;

  /// No description provided for @changeEmailHint.
  ///
  /// In en, this message translates to:
  /// **'We send a confirmation link to the new address. Your email only changes after you open it.'**
  String get changeEmailHint;

  /// No description provided for @newEmailLabel.
  ///
  /// In en, this message translates to:
  /// **'New email'**
  String get newEmailLabel;

  /// No description provided for @emailChangeSent.
  ///
  /// In en, this message translates to:
  /// **'Check your new email and open the link to confirm the change.'**
  String get emailChangeSent;

  /// No description provided for @adminWorkRequests.
  ///
  /// In en, this message translates to:
  /// **'Work requests'**
  String get adminWorkRequests;

  /// No description provided for @workRequestsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No pending work requests'**
  String get workRequestsEmpty;

  /// No description provided for @workRequestsEmptyApproved.
  ///
  /// In en, this message translates to:
  /// **'No approved applications'**
  String get workRequestsEmptyApproved;

  /// No description provided for @workRequestsEmptyRejected.
  ///
  /// In en, this message translates to:
  /// **'No rejected applications'**
  String get workRequestsEmptyRejected;

  /// No description provided for @workRequestsEmptyAll.
  ///
  /// In en, this message translates to:
  /// **'No applications yet'**
  String get workRequestsEmptyAll;

  /// No description provided for @workRequestsOwnerOnly.
  ///
  /// In en, this message translates to:
  /// **'Only the owner can review work requests'**
  String get workRequestsOwnerOnly;

  /// No description provided for @workRequestDetails.
  ///
  /// In en, this message translates to:
  /// **'Application details'**
  String get workRequestDetails;

  /// No description provided for @workRequestViewDetails.
  ///
  /// In en, this message translates to:
  /// **'View details'**
  String get workRequestViewDetails;

  /// No description provided for @workRequestSubmittedAt.
  ///
  /// In en, this message translates to:
  /// **'Submitted'**
  String get workRequestSubmittedAt;

  /// No description provided for @workRequestsTitleShort.
  ///
  /// In en, this message translates to:
  /// **'Applications'**
  String get workRequestsTitleShort;

  /// No description provided for @workRequestFilterType.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get workRequestFilterType;

  /// No description provided for @workRequestRejectTitle.
  ///
  /// In en, this message translates to:
  /// **'Reject application'**
  String get workRequestRejectTitle;

  /// No description provided for @workRequestReasonRequired.
  ///
  /// In en, this message translates to:
  /// **'Rejection reason required'**
  String get workRequestReasonRequired;

  /// No description provided for @workRequestNoDocuments.
  ///
  /// In en, this message translates to:
  /// **'No documents attached'**
  String get workRequestNoDocuments;

  /// No description provided for @workRequestTypeAreaAdmin.
  ///
  /// In en, this message translates to:
  /// **'Area admin'**
  String get workRequestTypeAreaAdmin;

  /// No description provided for @workRequestFieldFullName.
  ///
  /// In en, this message translates to:
  /// **'Full name'**
  String get workRequestFieldFullName;

  /// No description provided for @workRequestFieldService.
  ///
  /// In en, this message translates to:
  /// **'Service'**
  String get workRequestFieldService;

  /// No description provided for @workRequestFieldWhy.
  ///
  /// In en, this message translates to:
  /// **'Why they want to work with us'**
  String get workRequestFieldWhy;

  /// No description provided for @workRequestDocuments.
  ///
  /// In en, this message translates to:
  /// **'Documents'**
  String get workRequestDocuments;

  /// No description provided for @adminUrgentInbox.
  ///
  /// In en, this message translates to:
  /// **'Needs attention now'**
  String get adminUrgentInbox;

  /// No description provided for @workRequestTypeMerchant.
  ///
  /// In en, this message translates to:
  /// **'Merchant'**
  String get workRequestTypeMerchant;

  /// No description provided for @workRequestTypeProvider.
  ///
  /// In en, this message translates to:
  /// **'Merchant (services)'**
  String get workRequestTypeProvider;

  /// No description provided for @workRequestTypeDriver.
  ///
  /// In en, this message translates to:
  /// **'Delivery captain'**
  String get workRequestTypeDriver;

  /// No description provided for @workRequestIdCard.
  ///
  /// In en, this message translates to:
  /// **'National ID photo'**
  String get workRequestIdCard;

  /// No description provided for @workRequestViewIdCard.
  ///
  /// In en, this message translates to:
  /// **'View national ID photo'**
  String get workRequestViewIdCard;

  /// No description provided for @workRequestNoIdCard.
  ///
  /// In en, this message translates to:
  /// **'No ID photo (not required for merchants)'**
  String get workRequestNoIdCard;

  /// No description provided for @workRequestOptionalDocs.
  ///
  /// In en, this message translates to:
  /// **'Optional documents sent'**
  String get workRequestOptionalDocs;

  /// No description provided for @workRequestDrivingLicense.
  ///
  /// In en, this message translates to:
  /// **'Driving licence'**
  String get workRequestDrivingLicense;

  /// No description provided for @workRequestTradeLicense.
  ///
  /// In en, this message translates to:
  /// **'Trade licence'**
  String get workRequestTradeLicense;

  /// No description provided for @workRequestCommercialRegister.
  ///
  /// In en, this message translates to:
  /// **'Commercial register'**
  String get workRequestCommercialRegister;

  /// No description provided for @workRequestConfirmApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve this request? The member becomes this account type and is invited to download the matching app.'**
  String get workRequestConfirmApprove;

  /// No description provided for @authOr.
  ///
  /// In en, this message translates to:
  /// **'or'**
  String get authOr;

  /// No description provided for @authContinueWithGoogle.
  ///
  /// In en, this message translates to:
  /// **'Continue with Google'**
  String get authContinueWithGoogle;

  /// No description provided for @authContinueWithFacebook.
  ///
  /// In en, this message translates to:
  /// **'Continue with Facebook'**
  String get authContinueWithFacebook;

  /// No description provided for @authLoginIdentifierHint.
  ///
  /// In en, this message translates to:
  /// **'Mobile, username or email'**
  String get authLoginIdentifierHint;

  /// No description provided for @forgotPasswordIntro.
  ///
  /// In en, this message translates to:
  /// **'No worries! Enter your email and we will send you a reset link.'**
  String get forgotPasswordIntro;

  /// No description provided for @forgotPasswordSendLink.
  ///
  /// In en, this message translates to:
  /// **'Send link'**
  String get forgotPasswordSendLink;

  /// No description provided for @forgotPasswordSent.
  ///
  /// In en, this message translates to:
  /// **'If this email is registered with us, a reset link will reach you in a few minutes. Check your spam folder too.'**
  String get forgotPasswordSent;

  /// No description provided for @forgotPasswordEmailInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter the email address of your account.'**
  String get forgotPasswordEmailInvalid;

  /// No description provided for @biometricSignInFirst.
  ///
  /// In en, this message translates to:
  /// **'Sign in once first with your password. After that, fingerprint login works.'**
  String get biometricSignInFirst;

  /// No description provided for @forgotPasswordResendIn.
  ///
  /// In en, this message translates to:
  /// **'Resend in {seconds}s'**
  String forgotPasswordResendIn(int seconds);

  /// No description provided for @authFullNameHint.
  ///
  /// In en, this message translates to:
  /// **'Full name'**
  String get authFullNameHint;

  /// No description provided for @authMobileHint.
  ///
  /// In en, this message translates to:
  /// **'Mobile number'**
  String get authMobileHint;

  /// No description provided for @authAgreeTo.
  ///
  /// In en, this message translates to:
  /// **'I agree to the'**
  String get authAgreeTo;

  /// No description provided for @authTermsLink.
  ///
  /// In en, this message translates to:
  /// **'Terms and Conditions'**
  String get authTermsLink;

  /// No description provided for @authTermsRequired.
  ///
  /// In en, this message translates to:
  /// **'You need to accept the terms to continue.'**
  String get authTermsRequired;

  /// No description provided for @authHaveAccount.
  ///
  /// In en, this message translates to:
  /// **'Already have an account?'**
  String get authHaveAccount;

  /// No description provided for @authSessionExpired.
  ///
  /// In en, this message translates to:
  /// **'Your session ended. Please sign in again.'**
  String get authSessionExpired;

  /// No description provided for @authInvalidCredentials.
  ///
  /// In en, this message translates to:
  /// **'Wrong login details or password.'**
  String get authInvalidCredentials;

  /// No description provided for @authTooManyAttempts.
  ///
  /// In en, this message translates to:
  /// **'Too many attempts. Please try again in a little while.'**
  String get authTooManyAttempts;

  /// No description provided for @authSignupFailed.
  ///
  /// In en, this message translates to:
  /// **'We could not create your account right now. Please try again later.'**
  String get authSignupFailed;

  /// No description provided for @authApplicantHint.
  ///
  /// In en, this message translates to:
  /// **'New here? Create a customer account first, then tap \"Work with us\" in your profile to apply.'**
  String get authApplicantHint;

  /// No description provided for @resetPasswordTitle.
  ///
  /// In en, this message translates to:
  /// **'Set a new password'**
  String get resetPasswordTitle;

  /// No description provided for @resetPasswordIntro.
  ///
  /// In en, this message translates to:
  /// **'Choose a new password for your account.'**
  String get resetPasswordIntro;

  /// No description provided for @resetPasswordSave.
  ///
  /// In en, this message translates to:
  /// **'Save password'**
  String get resetPasswordSave;

  /// No description provided for @resetPasswordDone.
  ///
  /// In en, this message translates to:
  /// **'Password changed. Sign in with your new password.'**
  String get resetPasswordDone;

  /// No description provided for @resetPasswordFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not change the password. The link may have expired. Request a new one.'**
  String get resetPasswordFailed;

  /// No description provided for @workSvcMotorcycle.
  ///
  /// In en, this message translates to:
  /// **'Motorcycle'**
  String get workSvcMotorcycle;

  /// No description provided for @workSvcTukTuk.
  ///
  /// In en, this message translates to:
  /// **'Tuk-tuk'**
  String get workSvcTukTuk;

  /// No description provided for @workSvcTricycle.
  ///
  /// In en, this message translates to:
  /// **'Tricycle'**
  String get workSvcTricycle;

  /// No description provided for @workSvcCar.
  ///
  /// In en, this message translates to:
  /// **'Car'**
  String get workSvcCar;

  /// No description provided for @workSvcRestaurant.
  ///
  /// In en, this message translates to:
  /// **'Restaurant'**
  String get workSvcRestaurant;

  /// No description provided for @workSvcCafe.
  ///
  /// In en, this message translates to:
  /// **'Cafe'**
  String get workSvcCafe;

  /// No description provided for @workSvcBakery.
  ///
  /// In en, this message translates to:
  /// **'Bakery'**
  String get workSvcBakery;

  /// No description provided for @workSvcSweets.
  ///
  /// In en, this message translates to:
  /// **'Sweets'**
  String get workSvcSweets;

  /// No description provided for @workSvcGrocery.
  ///
  /// In en, this message translates to:
  /// **'Grocery'**
  String get workSvcGrocery;

  /// No description provided for @workSvcSupermarket.
  ///
  /// In en, this message translates to:
  /// **'Supermarket'**
  String get workSvcSupermarket;

  /// No description provided for @workSvcFashion.
  ///
  /// In en, this message translates to:
  /// **'Fashion'**
  String get workSvcFashion;

  /// No description provided for @workSvcElectronics.
  ///
  /// In en, this message translates to:
  /// **'Electronics'**
  String get workSvcElectronics;

  /// No description provided for @workSvcGeneral.
  ///
  /// In en, this message translates to:
  /// **'General store'**
  String get workSvcGeneral;

  /// No description provided for @workSvcPlumbing.
  ///
  /// In en, this message translates to:
  /// **'Plumbing'**
  String get workSvcPlumbing;

  /// No description provided for @workSvcElectrical.
  ///
  /// In en, this message translates to:
  /// **'Electrical'**
  String get workSvcElectrical;

  /// No description provided for @workSvcCleaning.
  ///
  /// In en, this message translates to:
  /// **'Cleaning'**
  String get workSvcCleaning;

  /// No description provided for @workSvcHandyman.
  ///
  /// In en, this message translates to:
  /// **'Handyman'**
  String get workSvcHandyman;

  /// No description provided for @workSvcCarpentry.
  ///
  /// In en, this message translates to:
  /// **'Carpentry'**
  String get workSvcCarpentry;

  /// No description provided for @workSvcAcMaintenance.
  ///
  /// In en, this message translates to:
  /// **'AC maintenance'**
  String get workSvcAcMaintenance;

  /// No description provided for @workSvcPainting.
  ///
  /// In en, this message translates to:
  /// **'Painting'**
  String get workSvcPainting;

  /// No description provided for @workSvcPestControl.
  ///
  /// In en, this message translates to:
  /// **'Pest control'**
  String get workSvcPestControl;

  /// No description provided for @workSvcApplianceRepair.
  ///
  /// In en, this message translates to:
  /// **'Appliance repair'**
  String get workSvcApplianceRepair;

  /// No description provided for @workSvcDoctor.
  ///
  /// In en, this message translates to:
  /// **'Doctor'**
  String get workSvcDoctor;

  /// No description provided for @workSvcClinic.
  ///
  /// In en, this message translates to:
  /// **'Clinic'**
  String get workSvcClinic;

  /// No description provided for @workSvcHomeServices.
  ///
  /// In en, this message translates to:
  /// **'Home services'**
  String get workSvcHomeServices;

  /// No description provided for @workSvcAdvertising.
  ///
  /// In en, this message translates to:
  /// **'Advertising & Promotion'**
  String get workSvcAdvertising;

  /// No description provided for @workSvcOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get workSvcOther;

  /// No description provided for @workWithUsTitle.
  ///
  /// In en, this message translates to:
  /// **'Work with us'**
  String get workWithUsTitle;

  /// No description provided for @workWithUsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Choose the account type and send your request'**
  String get workWithUsSubtitle;

  /// No description provided for @workWithUsChooseService.
  ///
  /// In en, this message translates to:
  /// **'Choose the service'**
  String get workWithUsChooseService;

  /// No description provided for @workWithUsChooseVehicle.
  ///
  /// In en, this message translates to:
  /// **'Choose the vehicle'**
  String get workWithUsChooseVehicle;

  /// No description provided for @workWithUsBusinessName.
  ///
  /// In en, this message translates to:
  /// **'Business name'**
  String get workWithUsBusinessName;

  /// No description provided for @workWithUsFullName.
  ///
  /// In en, this message translates to:
  /// **'Full name'**
  String get workWithUsFullName;

  /// No description provided for @workWithUsIdPhoto.
  ///
  /// In en, this message translates to:
  /// **'ID photo'**
  String get workWithUsIdPhoto;

  /// No description provided for @workWithUsRequired.
  ///
  /// In en, this message translates to:
  /// **'Required'**
  String get workWithUsRequired;

  /// No description provided for @workWithUsOptional.
  ///
  /// In en, this message translates to:
  /// **'Optional'**
  String get workWithUsOptional;

  /// No description provided for @workWithUsDrivingLicense.
  ///
  /// In en, this message translates to:
  /// **'Vehicle licence'**
  String get workWithUsDrivingLicense;

  /// No description provided for @workWithUsTradeLicense.
  ///
  /// In en, this message translates to:
  /// **'Trade licence / tax card'**
  String get workWithUsTradeLicense;

  /// No description provided for @workWithUsCommercialRegister.
  ///
  /// In en, this message translates to:
  /// **'Commercial register'**
  String get workWithUsCommercialRegister;

  /// No description provided for @workWithUsOptionalNote.
  ///
  /// In en, this message translates to:
  /// **'Optional documents are not required now and can be added later.'**
  String get workWithUsOptionalNote;

  /// No description provided for @workWithUsSubmit.
  ///
  /// In en, this message translates to:
  /// **'Send request'**
  String get workWithUsSubmit;

  /// No description provided for @workWithUsReviewNote.
  ///
  /// In en, this message translates to:
  /// **'Your request will be reviewed by the administration before activation.'**
  String get workWithUsReviewNote;

  /// No description provided for @workWithUsAttached.
  ///
  /// In en, this message translates to:
  /// **'Attached'**
  String get workWithUsAttached;

  /// No description provided for @workWithUsPendingTitle.
  ///
  /// In en, this message translates to:
  /// **'Your request is under review'**
  String get workWithUsPendingTitle;

  /// No description provided for @workWithUsPendingBody.
  ///
  /// In en, this message translates to:
  /// **'We will notify you as soon as the administration decides.'**
  String get workWithUsPendingBody;

  /// No description provided for @workWithUsCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel request'**
  String get workWithUsCancel;

  /// No description provided for @workWithUsCancelled.
  ///
  /// In en, this message translates to:
  /// **'Request cancelled.'**
  String get workWithUsCancelled;

  /// No description provided for @workWithUsRejectedTitle.
  ///
  /// In en, this message translates to:
  /// **'Your last request was not approved'**
  String get workWithUsRejectedTitle;

  /// No description provided for @workWithUsSent.
  ///
  /// In en, this message translates to:
  /// **'Request sent. We will notify you after the review.'**
  String get workWithUsSent;

  /// No description provided for @workWithUsIdRequired.
  ///
  /// In en, this message translates to:
  /// **'The ID photo is required.'**
  String get workWithUsIdRequired;

  /// No description provided for @workWithUsNameRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter the business name.'**
  String get workWithUsNameRequired;

  /// No description provided for @workWithUsFullNameRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter your full name.'**
  String get workWithUsFullNameRequired;

  /// No description provided for @workWithUsServiceRequired.
  ///
  /// In en, this message translates to:
  /// **'Choose an option first.'**
  String get workWithUsServiceRequired;

  /// No description provided for @workWithUsErrPending.
  ///
  /// In en, this message translates to:
  /// **'You already have a request under review.'**
  String get workWithUsErrPending;

  /// No description provided for @workWithUsErrRate.
  ///
  /// In en, this message translates to:
  /// **'Too many requests today. Try again tomorrow.'**
  String get workWithUsErrRate;

  /// No description provided for @workWithUsErrUpload.
  ///
  /// In en, this message translates to:
  /// **'Could not upload the file. Try again.'**
  String get workWithUsErrUpload;

  /// No description provided for @workWithUsErrNotEligible.
  ///
  /// In en, this message translates to:
  /// **'Only active customer accounts can send this request.'**
  String get workWithUsErrNotEligible;

  /// No description provided for @workWithUsAreaAdminRole.
  ///
  /// In en, this message translates to:
  /// **'Area admin: you look after a whole area - visit shops, sign them up, show them how to use the app, and raise any problem in your area. The request goes to the office, and they contact you directly.'**
  String get workWithUsAreaAdminRole;

  /// No description provided for @workWithUsAreaAdminRegion.
  ///
  /// In en, this message translates to:
  /// **'The area you will look after'**
  String get workWithUsAreaAdminRegion;

  /// No description provided for @workWithUsAreaAdminWhy.
  ///
  /// In en, this message translates to:
  /// **'Why do you want to work with us?'**
  String get workWithUsAreaAdminWhy;

  /// No description provided for @workWithUsAreaAdminWhyRequired.
  ///
  /// In en, this message translates to:
  /// **'Say why you are applying.'**
  String get workWithUsAreaAdminWhyRequired;

  /// No description provided for @workWithUsAreaAdminTermsAccept.
  ///
  /// In en, this message translates to:
  /// **'I accept the role terms'**
  String get workWithUsAreaAdminTermsAccept;

  /// No description provided for @workWithUsAreaAdminTermsRequired.
  ///
  /// In en, this message translates to:
  /// **'Accept the terms first.'**
  String get workWithUsAreaAdminTermsRequired;

  /// No description provided for @workWithUsAreaAdminTermsClosed.
  ///
  /// In en, this message translates to:
  /// **'Applications for the area-admin role are not open right now. Try again soon.'**
  String get workWithUsAreaAdminTermsClosed;

  /// No description provided for @workWithUsAreaAdminRegionRequired.
  ///
  /// In en, this message translates to:
  /// **'Choose the area first.'**
  String get workWithUsAreaAdminRegionRequired;

  /// No description provided for @workWithUsAreaAdminAlready.
  ///
  /// In en, this message translates to:
  /// **'You are already an area admin.'**
  String get workWithUsAreaAdminAlready;

  /// No description provided for @workWithUsRejectedReason.
  ///
  /// In en, this message translates to:
  /// **'Reason: {reason}'**
  String workWithUsRejectedReason(String reason);

  /// No description provided for @workApprovedTitle.
  ///
  /// In en, this message translates to:
  /// **'Congratulations! Your request was approved'**
  String get workApprovedTitle;

  /// No description provided for @workApprovedBody.
  ///
  /// In en, this message translates to:
  /// **'Your account is active. Download the matching app and sign in with the same details.'**
  String get workApprovedBody;

  /// No description provided for @workApprovedDownload.
  ///
  /// In en, this message translates to:
  /// **'Download the app'**
  String get workApprovedDownload;

  /// No description provided for @workApprovedLater.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get workApprovedLater;

  /// No description provided for @authSignupClosedTitle.
  ///
  /// In en, this message translates to:
  /// **'New sign-ups open soon'**
  String get authSignupClosedTitle;

  /// No description provided for @authSignupClosedBody.
  ///
  /// In en, this message translates to:
  /// **'We are getting ready to welcome new members. If you already have an account, sign in below.'**
  String get authSignupClosedBody;

  /// No description provided for @authSignupClosedGoogle.
  ///
  /// In en, this message translates to:
  /// **'You can also continue with Google from the sign-in screen.'**
  String get authSignupClosedGoogle;

  /// No description provided for @authSignupBusy.
  ///
  /// In en, this message translates to:
  /// **'Many people are signing up right now. Please try again in a few minutes.'**
  String get authSignupBusy;

  /// No description provided for @authSignupWait.
  ///
  /// In en, this message translates to:
  /// **'Please wait a minute, then try again.'**
  String get authSignupWait;

  /// No description provided for @linkExpiredTitle.
  ///
  /// In en, this message translates to:
  /// **'This link can no longer be used'**
  String get linkExpiredTitle;

  /// No description provided for @linkExpiredBody.
  ///
  /// In en, this message translates to:
  /// **'The link expired or was already used. If your account is not active yet, sign in and we will offer to send a new activation email. For a password reset, request a new reset link.'**
  String get linkExpiredBody;

  /// No description provided for @verifiedBadgeTitle.
  ///
  /// In en, this message translates to:
  /// **'Verified badge'**
  String get verifiedBadgeTitle;

  /// No description provided for @verifiedBadgeGranted.
  ///
  /// In en, this message translates to:
  /// **'Account is verified'**
  String get verifiedBadgeGranted;

  /// No description provided for @verifiedBadgeNotGranted.
  ///
  /// In en, this message translates to:
  /// **'Account is not verified'**
  String get verifiedBadgeNotGranted;

  /// No description provided for @verifiedBadgeGrant.
  ///
  /// In en, this message translates to:
  /// **'Grant verified badge'**
  String get verifiedBadgeGrant;

  /// No description provided for @verifiedBadgeRevoke.
  ///
  /// In en, this message translates to:
  /// **'Remove verified badge'**
  String get verifiedBadgeRevoke;

  /// No description provided for @verifiedBadgeDone.
  ///
  /// In en, this message translates to:
  /// **'Verified badge updated'**
  String get verifiedBadgeDone;

  /// No description provided for @verifiedBadgeDocsMissing.
  ///
  /// In en, this message translates to:
  /// **'Required documents are not complete'**
  String get verifiedBadgeDocsMissing;

  /// No description provided for @verifiedBadgeReviewIncomplete.
  ///
  /// In en, this message translates to:
  /// **'The account review is not complete yet'**
  String get verifiedBadgeReviewIncomplete;

  /// No description provided for @verifiedBadgeNoPermission.
  ///
  /// In en, this message translates to:
  /// **'You do not have permission to grant verification'**
  String get verifiedBadgeNoPermission;

  /// No description provided for @verifiedBadgeOwnerOnly.
  ///
  /// In en, this message translates to:
  /// **'Only the owner, or an admin the owner allowed, can grant verification'**
  String get verifiedBadgeOwnerOnly;

  /// No description provided for @verifiedBadgeDocIdCard.
  ///
  /// In en, this message translates to:
  /// **'National ID card'**
  String get verifiedBadgeDocIdCard;

  /// No description provided for @verifiedBadgeDocDrivingLicense.
  ///
  /// In en, this message translates to:
  /// **'Driving licence'**
  String get verifiedBadgeDocDrivingLicense;

  /// No description provided for @verifiedBadgeDocTradeLicense.
  ///
  /// In en, this message translates to:
  /// **'Trade licence'**
  String get verifiedBadgeDocTradeLicense;

  /// No description provided for @verifiedBadgeDocCommercialRegister.
  ///
  /// In en, this message translates to:
  /// **'Commercial register'**
  String get verifiedBadgeDocCommercialRegister;

  /// No description provided for @verifiedBadgeMissingDocs.
  ///
  /// In en, this message translates to:
  /// **'Missing documents: {docs}'**
  String verifiedBadgeMissingDocs(String docs);

  /// No description provided for @workApprovedRibbon.
  ///
  /// In en, this message translates to:
  /// **'Congratulations!'**
  String get workApprovedRibbon;

  /// No description provided for @workApprovedLine.
  ///
  /// In en, this message translates to:
  /// **'Your request was approved.'**
  String get workApprovedLine;

  /// No description provided for @workApprovedAs.
  ///
  /// In en, this message translates to:
  /// **'You can now work with us as {role}.'**
  String workApprovedAs(String role);

  /// No description provided for @workRoleDriver.
  ///
  /// In en, this message translates to:
  /// **'a delivery captain'**
  String get workRoleDriver;

  /// No description provided for @workRoleMerchant.
  ///
  /// In en, this message translates to:
  /// **'a merchant'**
  String get workRoleMerchant;

  /// No description provided for @workRoleProvider.
  ///
  /// In en, this message translates to:
  /// **'a merchant'**
  String get workRoleProvider;

  /// No description provided for @workApprovedDownloadDriver.
  ///
  /// In en, this message translates to:
  /// **'Download the captain app'**
  String get workApprovedDownloadDriver;

  /// No description provided for @workApprovedDownloadMerchant.
  ///
  /// In en, this message translates to:
  /// **'Download the merchant app'**
  String get workApprovedDownloadMerchant;

  /// No description provided for @workApprovedDownloadProvider.
  ///
  /// In en, this message translates to:
  /// **'Download the merchant app'**
  String get workApprovedDownloadProvider;

  /// No description provided for @saveAccountPromptTitle.
  ///
  /// In en, this message translates to:
  /// **'Save this account on this device?'**
  String get saveAccountPromptTitle;

  /// No description provided for @saveAccountPromptMessage.
  ///
  /// In en, this message translates to:
  /// **'Saving also asks for your fingerprint or device lock each time you open the app. Next time you can sign in from the saved accounts button. Your password stays encrypted on this device only.'**
  String get saveAccountPromptMessage;

  /// No description provided for @saveAccountNoThanks.
  ///
  /// In en, this message translates to:
  /// **'No thanks'**
  String get saveAccountNoThanks;

  /// No description provided for @verifiedCelebrationLine.
  ///
  /// In en, this message translates to:
  /// **'Your account is verified.'**
  String get verifiedCelebrationLine;

  /// No description provided for @verifiedCelebrationAs.
  ///
  /// In en, this message translates to:
  /// **'Your account is now verified as {role}.'**
  String verifiedCelebrationAs(String role);

  /// No description provided for @verifiedCelebrationBodyGeneric.
  ///
  /// In en, this message translates to:
  /// **'Your account is now verified.'**
  String get verifiedCelebrationBodyGeneric;

  /// No description provided for @verifiedCelebrationGreat.
  ///
  /// In en, this message translates to:
  /// **'Great'**
  String get verifiedCelebrationGreat;

  /// No description provided for @activatedCelebrationLine.
  ///
  /// In en, this message translates to:
  /// **'Your account is active.'**
  String get activatedCelebrationLine;

  /// No description provided for @activatedCelebrationBody.
  ///
  /// In en, this message translates to:
  /// **'Your email is confirmed. Welcome to Delwaqty!'**
  String get activatedCelebrationBody;

  /// No description provided for @activatedCelebrationContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get activatedCelebrationContinue;

  /// No description provided for @biometricNeedsPassword.
  ///
  /// In en, this message translates to:
  /// **'Fingerprint login needs a password. Your account signed in with Google or Facebook and has none yet: use Forgot password on the login screen to set one, then come back.'**
  String get biometricNeedsPassword;

  /// No description provided for @biometricNeedsIdentifier.
  ///
  /// In en, this message translates to:
  /// **'Add a username or phone number to your profile first, then turn on fingerprint login.'**
  String get biometricNeedsIdentifier;

  /// No description provided for @adminHeroGmv.
  ///
  /// In en, this message translates to:
  /// **'Total sales (GMV)'**
  String get adminHeroGmv;

  /// No description provided for @adminHeroAccrued.
  ///
  /// In en, this message translates to:
  /// **'Accrued (not earned)'**
  String get adminHeroAccrued;

  /// No description provided for @adminAllActions.
  ///
  /// In en, this message translates to:
  /// **'All actions'**
  String get adminAllActions;

  /// No description provided for @adminHeroDelivered.
  ///
  /// In en, this message translates to:
  /// **'delivered orders'**
  String get adminHeroDelivered;

  /// No description provided for @adminHeroAllTime.
  ///
  /// In en, this message translates to:
  /// **'All time'**
  String get adminHeroAllTime;

  /// No description provided for @opProofVisible.
  ///
  /// In en, this message translates to:
  /// **'The merchant will see the proof image you attach.'**
  String get opProofVisible;

  /// No description provided for @opOwnerOnly.
  ///
  /// In en, this message translates to:
  /// **'Only the merchant owner can manage payments.'**
  String get opOwnerOnly;

  /// No description provided for @adminNotifUnreadTab.
  ///
  /// In en, this message translates to:
  /// **'Unread'**
  String get adminNotifUnreadTab;

  /// No description provided for @adminNotifUnreadCount.
  ///
  /// In en, this message translates to:
  /// **'{count} unread'**
  String adminNotifUnreadCount(int count);

  /// No description provided for @adminNotifAllRead.
  ///
  /// In en, this message translates to:
  /// **'All caught up'**
  String get adminNotifAllRead;

  /// No description provided for @adminNavFinance.
  ///
  /// In en, this message translates to:
  /// **'Finance'**
  String get adminNavFinance;

  /// No description provided for @adminNavMembers.
  ///
  /// In en, this message translates to:
  /// **'Members'**
  String get adminNavMembers;

  /// No description provided for @adminNavMore.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get adminNavMore;

  /// No description provided for @savedAccountsTitle.
  ///
  /// In en, this message translates to:
  /// **'Saved accounts'**
  String get savedAccountsTitle;

  /// No description provided for @savedAccountNeedsPassword.
  ///
  /// In en, this message translates to:
  /// **'Sign in with your password'**
  String get savedAccountNeedsPassword;

  /// No description provided for @saveAccountOffNotice.
  ///
  /// In en, this message translates to:
  /// **'Fingerprint save is off on this phone. Turn it back on from the switch on the sign-in form.'**
  String get saveAccountOffNotice;

  /// No description provided for @chooseSavedAccount.
  ///
  /// In en, this message translates to:
  /// **'Choose an account'**
  String get chooseSavedAccount;

  /// No description provided for @saveAccountPromptMessageV2.
  ///
  /// In en, this message translates to:
  /// **'Your login is kept encrypted on this phone and opened with your fingerprint. When you log out, this account stays signed in on this phone until you remove it.'**
  String get saveAccountPromptMessageV2;

  /// No description provided for @saveAccountSwitchLabel.
  ///
  /// In en, this message translates to:
  /// **'Save this account (fingerprint sign-in)'**
  String get saveAccountSwitchLabel;

  /// No description provided for @savedAccountStaysSignedIn.
  ///
  /// In en, this message translates to:
  /// **'This account stays signed in on this phone. Remove it from the saved accounts to sign it out.'**
  String get savedAccountStaysSignedIn;

  /// No description provided for @accountRemovedPendingRevoke.
  ///
  /// In en, this message translates to:
  /// **'Removed from this phone. It will be signed out on the server when you are back online.'**
  String get accountRemovedPendingRevoke;

  /// No description provided for @fingerprintSavedAccountsOff.
  ///
  /// In en, this message translates to:
  /// **'Saved accounts need a fingerprint set up on this phone.'**
  String get fingerprintSavedAccountsOff;

  /// No description provided for @setPasswordPromptTitle.
  ///
  /// In en, this message translates to:
  /// **'Set a password'**
  String get setPasswordPromptTitle;

  /// No description provided for @setPasswordPromptMessage.
  ///
  /// In en, this message translates to:
  /// **'You signed in with Google. Add a password so you can also sign in with your username or phone number.'**
  String get setPasswordPromptMessage;

  /// No description provided for @setPasswordLater.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get setPasswordLater;

  /// No description provided for @setPasswordNow.
  ///
  /// In en, this message translates to:
  /// **'Set password'**
  String get setPasswordNow;

  /// No description provided for @signOutAllDevices.
  ///
  /// In en, this message translates to:
  /// **'Sign out of all devices'**
  String get signOutAllDevices;

  /// No description provided for @signOutAllDevicesConfirm.
  ///
  /// In en, this message translates to:
  /// **'This signs your account out everywhere, including this phone. Continue?'**
  String get signOutAllDevicesConfirm;

  /// No description provided for @passwordSetOthersSignedOut.
  ///
  /// In en, this message translates to:
  /// **'Password set. Other devices were signed out.'**
  String get passwordSetOthersSignedOut;

  /// No description provided for @welcomeBackLabel.
  ///
  /// In en, this message translates to:
  /// **'Welcome back,'**
  String get welcomeBackLabel;

  /// No description provided for @signInWithFingerprint.
  ///
  /// In en, this message translates to:
  /// **'Sign in with fingerprint'**
  String get signInWithFingerprint;

  /// No description provided for @usePasswordInstead.
  ///
  /// In en, this message translates to:
  /// **'Use password instead'**
  String get usePasswordInstead;

  /// No description provided for @switchAccount.
  ///
  /// In en, this message translates to:
  /// **'Switch account'**
  String get switchAccount;

  /// No description provided for @addAnotherAccount.
  ///
  /// In en, this message translates to:
  /// **'Add another account'**
  String get addAnotherAccount;

  /// No description provided for @removeFromThisPhone.
  ///
  /// In en, this message translates to:
  /// **'Remove this account from this phone'**
  String get removeFromThisPhone;

  /// No description provided for @turnOnFingerprintTitle.
  ///
  /// In en, this message translates to:
  /// **'Turn on fingerprint login?'**
  String get turnOnFingerprintTitle;

  /// No description provided for @turnOnFingerprintYes.
  ///
  /// In en, this message translates to:
  /// **'Yes, turn on'**
  String get turnOnFingerprintYes;

  /// No description provided for @turnOnFingerprintNotNow.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get turnOnFingerprintNotNow;

  /// No description provided for @removeSessionConfirm.
  ///
  /// In en, this message translates to:
  /// **'Remove {name} from this phone? It will be signed out on this phone and on all your other devices, and fingerprint login for it will be turned off.'**
  String removeSessionConfirm(String name);

  /// No description provided for @accountRemovedNotRevoked.
  ///
  /// In en, this message translates to:
  /// **'Removed from this phone, but it could not be signed out on the server. To end its sessions on other devices, sign in and use Sign out of all devices.'**
  String get accountRemovedNotRevoked;

  /// No description provided for @fingerprintLoginToggleTitle.
  ///
  /// In en, this message translates to:
  /// **'Fingerprint login'**
  String get fingerprintLoginToggleTitle;

  /// No description provided for @fingerprintLoginToggleSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in to this account on this phone with your fingerprint.'**
  String get fingerprintLoginToggleSubtitle;

  /// No description provided for @fingerprintLoginTurnedOff.
  ///
  /// In en, this message translates to:
  /// **'Fingerprint login is off. This phone stays signed in until you log out.'**
  String get fingerprintLoginTurnedOff;

  /// No description provided for @adminFinanceTools.
  ///
  /// In en, this message translates to:
  /// **'Financial tools'**
  String get adminFinanceTools;

  /// No description provided for @financeMerchantCommission.
  ///
  /// In en, this message translates to:
  /// **'Merchant commission'**
  String get financeMerchantCommission;

  /// No description provided for @commissionSpecificAccount.
  ///
  /// In en, this message translates to:
  /// **'Specific account'**
  String get commissionSpecificAccount;

  /// No description provided for @markDelivering.
  ///
  /// In en, this message translates to:
  /// **'Mark Delivering'**
  String get markDelivering;

  /// No description provided for @adminOrdersToday.
  ///
  /// In en, this message translates to:
  /// **'Orders today: {count}'**
  String adminOrdersToday(int count);

  /// No description provided for @adminOrderStatusUpdated.
  ///
  /// In en, this message translates to:
  /// **'Order status updated'**
  String get adminOrderStatusUpdated;

  /// No description provided for @adminOrderMsgUnauthenticated.
  ///
  /// In en, this message translates to:
  /// **'Please sign in again.'**
  String get adminOrderMsgUnauthenticated;

  /// No description provided for @adminOrderMsgNotFound.
  ///
  /// In en, this message translates to:
  /// **'Order not found.'**
  String get adminOrderMsgNotFound;

  /// No description provided for @adminOrderMsgForbidden.
  ///
  /// In en, this message translates to:
  /// **'You do not have permission to change this order.'**
  String get adminOrderMsgForbidden;

  /// No description provided for @adminOrderMsgInvalidStatus.
  ///
  /// In en, this message translates to:
  /// **'This status is not valid.'**
  String get adminOrderMsgInvalidStatus;

  /// No description provided for @adminOrderMsgTerminal.
  ///
  /// In en, this message translates to:
  /// **'This order is already closed.'**
  String get adminOrderMsgTerminal;

  /// No description provided for @adminOrderMsgCompletionFlow.
  ///
  /// In en, this message translates to:
  /// **'Delivery is completed by the merchant or the driver, not from here.'**
  String get adminOrderMsgCompletionFlow;

  /// No description provided for @adminOrderMsgInvalidTransition.
  ///
  /// In en, this message translates to:
  /// **'This order cannot move to that status yet.'**
  String get adminOrderMsgInvalidTransition;

  /// No description provided for @adminOrderMsgDriverRequired.
  ///
  /// In en, this message translates to:
  /// **'Assign a driver first.'**
  String get adminOrderMsgDriverRequired;

  /// No description provided for @adminOrderMsgAssignedFlow.
  ///
  /// In en, this message translates to:
  /// **'This order is managed through its linked delivery.'**
  String get adminOrderMsgAssignedFlow;

  /// No description provided for @adminDeliveryCancelTitle.
  ///
  /// In en, this message translates to:
  /// **'Cancel delivery'**
  String get adminDeliveryCancelTitle;

  /// No description provided for @adminOrderMsgReasonRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter a reason first.'**
  String get adminOrderMsgReasonRequired;

  /// No description provided for @adminDeliveryMsgLinkedToOrder.
  ///
  /// In en, this message translates to:
  /// **'This delivery belongs to an order. Change it from the order.'**
  String get adminDeliveryMsgLinkedToOrder;

  /// No description provided for @adminDeliveryMsgNotDelivery.
  ///
  /// In en, this message translates to:
  /// **'This is not a delivery.'**
  String get adminDeliveryMsgNotDelivery;

  /// No description provided for @adminDeliveryMsgProofRequired.
  ///
  /// In en, this message translates to:
  /// **'Delivery needs a proof photo or collected cash first.'**
  String get adminDeliveryMsgProofRequired;

  /// No description provided for @adminDeliveryMsgPaymentSettled.
  ///
  /// In en, this message translates to:
  /// **'This delivery is already paid. Cancel it from the order so it is refunded.'**
  String get adminDeliveryMsgPaymentSettled;

  /// No description provided for @adminDeliveryMsgInCustody.
  ///
  /// In en, this message translates to:
  /// **'Goods are with the driver. This is an incident, not a cancel.'**
  String get adminDeliveryMsgInCustody;

  /// No description provided for @adminOrderMsgNotCancellable.
  ///
  /// In en, this message translates to:
  /// **'This order can no longer be cancelled.'**
  String get adminOrderMsgNotCancellable;

  /// No description provided for @adminOrderMsgOutForDelivery.
  ///
  /// In en, this message translates to:
  /// **'The order is out for delivery and cannot be cancelled.'**
  String get adminOrderMsgOutForDelivery;

  /// No description provided for @adminOrderCancelConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Cancel this order?'**
  String get adminOrderCancelConfirmTitle;

  /// No description provided for @adminOrderCancelConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'If the customer already paid, the amount is returned to their wallet. Stock is released. This cannot be undone.'**
  String get adminOrderCancelConfirmBody;

  /// No description provided for @adminOrderKeepOrder.
  ///
  /// In en, this message translates to:
  /// **'Keep order'**
  String get adminOrderKeepOrder;

  /// No description provided for @adminActiveOrdersBadge.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No active orders} one{1 active order} other{{count} active orders}}'**
  String adminActiveOrdersBadge(int count);

  /// No description provided for @adminPendingMerchantsBadge.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No pending merchants} one{1 pending merchant} other{{count} pending merchants}}'**
  String adminPendingMerchantsBadge(int count);

  /// No description provided for @homeSearchPill.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get homeSearchPill;

  /// No description provided for @homeSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search food, markets...'**
  String get homeSearchHint;

  /// No description provided for @homeSearchRecentTitle.
  ///
  /// In en, this message translates to:
  /// **'Recently searched'**
  String get homeSearchRecentTitle;

  /// No description provided for @homeSearchRecentClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get homeSearchRecentClear;

  /// No description provided for @homeSearchSuggestTitle.
  ///
  /// In en, this message translates to:
  /// **'Suggestions'**
  String get homeSearchSuggestTitle;

  /// No description provided for @homeSearchSectionCategories.
  ///
  /// In en, this message translates to:
  /// **'Categories'**
  String get homeSearchSectionCategories;

  /// No description provided for @homeSearchSectionMerchants.
  ///
  /// In en, this message translates to:
  /// **'Stores & services'**
  String get homeSearchSectionMerchants;

  /// No description provided for @homeSearchRemoveRecent.
  ///
  /// In en, this message translates to:
  /// **'Remove from history'**
  String get homeSearchRemoveRecent;

  /// No description provided for @homeLocationCollapse.
  ///
  /// In en, this message translates to:
  /// **'Hide location'**
  String get homeLocationCollapse;

  /// No description provided for @homeLocationShow.
  ///
  /// In en, this message translates to:
  /// **'Show my location'**
  String get homeLocationShow;

  /// No description provided for @homeSuggestRestaurants.
  ///
  /// In en, this message translates to:
  /// **'Restaurants near you'**
  String get homeSuggestRestaurants;

  /// No description provided for @homeSuggestSupermarkets.
  ///
  /// In en, this message translates to:
  /// **'Supermarkets'**
  String get homeSuggestSupermarkets;

  /// No description provided for @homeSuggestFruitVeg.
  ///
  /// In en, this message translates to:
  /// **'Fruit & veg'**
  String get homeSuggestFruitVeg;

  /// No description provided for @homeAreYouIn.
  ///
  /// In en, this message translates to:
  /// **'Are you in {village}?'**
  String homeAreYouIn(String village);

  /// No description provided for @homeAreaSaved.
  ///
  /// In en, this message translates to:
  /// **'Your area is saved'**
  String get homeAreaSaved;

  /// No description provided for @homeChange.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get homeChange;

  /// No description provided for @homeChooseAnotherArea.
  ///
  /// In en, this message translates to:
  /// **'Choose another area'**
  String get homeChooseAnotherArea;

  /// No description provided for @homeDismiss.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get homeDismiss;

  /// No description provided for @homeCloseSearch.
  ///
  /// In en, this message translates to:
  /// **'Close search'**
  String get homeCloseSearch;

  /// No description provided for @homeYourLocation.
  ///
  /// In en, this message translates to:
  /// **'Your location'**
  String get homeYourLocation;

  /// No description provided for @homeSearchSeeAll.
  ///
  /// In en, this message translates to:
  /// **'See all results'**
  String get homeSearchSeeAll;

  /// No description provided for @orderChatWithStore.
  ///
  /// In en, this message translates to:
  /// **'Chat with the store'**
  String get orderChatWithStore;

  /// No description provided for @orderChatWithDriver.
  ///
  /// In en, this message translates to:
  /// **'Chat with the driver'**
  String get orderChatWithDriver;

  /// No description provided for @orderChatClosedMerchant.
  ///
  /// In en, this message translates to:
  /// **'The store closed this chat. You can still read it.'**
  String get orderChatClosedMerchant;

  /// No description provided for @orderChatClosedDriver.
  ///
  /// In en, this message translates to:
  /// **'The driver closed this chat. You can still read it.'**
  String get orderChatClosedDriver;

  /// No description provided for @orderChatClosedAdmin.
  ///
  /// In en, this message translates to:
  /// **'Support closed this chat. You can still read it.'**
  String get orderChatClosedAdmin;

  /// No description provided for @orderChatClosedRated.
  ///
  /// In en, this message translates to:
  /// **'Chat closed: the order was delivered and rated.'**
  String get orderChatClosedRated;

  /// No description provided for @orderChatClosedAuto.
  ///
  /// In en, this message translates to:
  /// **'Chat closed automatically after one day.'**
  String get orderChatClosedAuto;

  /// No description provided for @orderChatClosedCancelled.
  ///
  /// In en, this message translates to:
  /// **'Chat closed because the order was cancelled.'**
  String get orderChatClosedCancelled;

  /// No description provided for @orderChatRate.
  ///
  /// In en, this message translates to:
  /// **'Rate this chat'**
  String get orderChatRate;

  /// No description provided for @orderChatRatedThanks.
  ///
  /// In en, this message translates to:
  /// **'Thanks for your rating.'**
  String get orderChatRatedThanks;

  /// No description provided for @orderChatComplain.
  ///
  /// In en, this message translates to:
  /// **'Report a problem'**
  String get orderChatComplain;

  /// No description provided for @orderChatComplainSent.
  ///
  /// In en, this message translates to:
  /// **'Your report was sent to the team.'**
  String get orderChatComplainSent;

  /// No description provided for @orderChatCategoryConduct.
  ///
  /// In en, this message translates to:
  /// **'Inappropriate behaviour in the chat'**
  String get orderChatCategoryConduct;

  /// No description provided for @orderChatCategoryNotAsExpected.
  ///
  /// In en, this message translates to:
  /// **'Order not as expected'**
  String get orderChatCategoryNotAsExpected;

  /// No description provided for @orderChatErrNotActive.
  ///
  /// In en, this message translates to:
  /// **'The chat opens once the store confirms your order.'**
  String get orderChatErrNotActive;

  /// No description provided for @orderChatErrClosed.
  ///
  /// In en, this message translates to:
  /// **'This chat is closed.'**
  String get orderChatErrClosed;

  /// No description provided for @orderChatErrForbidden.
  ///
  /// In en, this message translates to:
  /// **'You are not allowed to use this chat.'**
  String get orderChatErrForbidden;

  /// No description provided for @orderChatErrNoDriver.
  ///
  /// In en, this message translates to:
  /// **'No driver is assigned to this order yet.'**
  String get orderChatErrNoDriver;

  /// No description provided for @orderChatErrAlreadyClosed.
  ///
  /// In en, this message translates to:
  /// **'This chat is already closed.'**
  String get orderChatErrAlreadyClosed;

  /// No description provided for @orderChatErrAlreadyComplained.
  ///
  /// In en, this message translates to:
  /// **'You already reported this chat.'**
  String get orderChatErrAlreadyComplained;

  /// No description provided for @orderChatErrInvalidCategory.
  ///
  /// In en, this message translates to:
  /// **'Please choose a valid report type.'**
  String get orderChatErrInvalidCategory;

  /// No description provided for @orderChatErrInvalidRating.
  ///
  /// In en, this message translates to:
  /// **'Please choose 1 to 5 stars.'**
  String get orderChatErrInvalidRating;

  /// No description provided for @orderChatErrNotRateable.
  ///
  /// In en, this message translates to:
  /// **'You can rate the chat after the order is delivered.'**
  String get orderChatErrNotRateable;

  /// No description provided for @orderChatCloseConfirm.
  ///
  /// In en, this message translates to:
  /// **'Close this chat? No new messages can be sent, but everyone can still read it.'**
  String get orderChatCloseConfirm;

  /// No description provided for @checkoutPinHint.
  ///
  /// In en, this message translates to:
  /// **'The delivery pin stays at the map point. Use the map button to move it.'**
  String get checkoutPinHint;

  /// No description provided for @quickRateTitle.
  ///
  /// In en, this message translates to:
  /// **'How was your last order?'**
  String get quickRateTitle;

  /// No description provided for @quickRateLater.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get quickRateLater;

  /// Tooltip and screen-reader label of one rating star
  ///
  /// In en, this message translates to:
  /// **'{n} of 5 stars'**
  String quickRateStarLabel(int n);

  /// No description provided for @orderChatClose.
  ///
  /// In en, this message translates to:
  /// **'Close chat'**
  String get orderChatClose;

  /// No description provided for @orderChatWithCustomer.
  ///
  /// In en, this message translates to:
  /// **'Chat with the customer'**
  String get orderChatWithCustomer;

  /// No description provided for @earningsToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get earningsToday;

  /// No description provided for @dailyTargetSet.
  ///
  /// In en, this message translates to:
  /// **'Set a target'**
  String get dailyTargetSet;

  /// No description provided for @dailyTargetEditButton.
  ///
  /// In en, this message translates to:
  /// **'Edit target'**
  String get dailyTargetEditButton;

  /// No description provided for @dailyTargetEdit.
  ///
  /// In en, this message translates to:
  /// **'Daily target'**
  String get dailyTargetEdit;

  /// No description provided for @dailyTargetReached.
  ///
  /// In en, this message translates to:
  /// **'Target reached. Great work!'**
  String get dailyTargetReached;

  /// No description provided for @dailyTargetProgress.
  ///
  /// In en, this message translates to:
  /// **'{earned} of {target}'**
  String dailyTargetProgress(String earned, String target);

  /// No description provided for @problemRadarTitle.
  ///
  /// In en, this message translates to:
  /// **'Problem radar'**
  String get problemRadarTitle;

  /// No description provided for @problemRadarOwnerOnly.
  ///
  /// In en, this message translates to:
  /// **'This screen is for the owner only.'**
  String get problemRadarOwnerOnly;

  /// No description provided for @problemRadarAllClear.
  ///
  /// In en, this message translates to:
  /// **'All clear'**
  String get problemRadarAllClear;

  /// No description provided for @problemRadarOverallGreen.
  ///
  /// In en, this message translates to:
  /// **'Everything looks fine'**
  String get problemRadarOverallGreen;

  /// No description provided for @problemRadarOverallAmber.
  ///
  /// In en, this message translates to:
  /// **'Needs attention'**
  String get problemRadarOverallAmber;

  /// No description provided for @problemRadarOverallRed.
  ///
  /// In en, this message translates to:
  /// **'Something is broken'**
  String get problemRadarOverallRed;

  /// No description provided for @problemRadarLevelGreen.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get problemRadarLevelGreen;

  /// No description provided for @problemRadarLevelAmber.
  ///
  /// In en, this message translates to:
  /// **'Watch'**
  String get problemRadarLevelAmber;

  /// No description provided for @problemRadarLevelRed.
  ///
  /// In en, this message translates to:
  /// **'Problem'**
  String get problemRadarLevelRed;

  /// No description provided for @problemRadarWindow15.
  ///
  /// In en, this message translates to:
  /// **'15 min'**
  String get problemRadarWindow15;

  /// No description provided for @problemRadarWindow60.
  ///
  /// In en, this message translates to:
  /// **'1 hour'**
  String get problemRadarWindow60;

  /// No description provided for @problemRadarWindow1440.
  ///
  /// In en, this message translates to:
  /// **'24 hours'**
  String get problemRadarWindow1440;

  /// No description provided for @problemRadarFilterAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get problemRadarFilterAll;

  /// No description provided for @problemRadarClassCode.
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get problemRadarClassCode;

  /// No description provided for @problemRadarClassOps.
  ///
  /// In en, this message translates to:
  /// **'Operations'**
  String get problemRadarClassOps;

  /// No description provided for @problemRadarClassUx.
  ///
  /// In en, this message translates to:
  /// **'Design'**
  String get problemRadarClassUx;

  /// No description provided for @problemRadarWhere.
  ///
  /// In en, this message translates to:
  /// **'Where: {where}'**
  String problemRadarWhere(String where);

  /// No description provided for @problemRadarSuggested.
  ///
  /// In en, this message translates to:
  /// **'Suggested action'**
  String get problemRadarSuggested;

  /// No description provided for @problemRadarTrend.
  ///
  /// In en, this message translates to:
  /// **'{delta} vs previous period'**
  String problemRadarTrend(String delta);

  /// No description provided for @problemRadarDetailsTitle.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get problemRadarDetailsTitle;

  /// No description provided for @problemRadarAgeMinutes.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 minute} other{{n} minutes}}'**
  String problemRadarAgeMinutes(int n);

  /// No description provided for @problemRadarAgeHours.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 hour} other{{n} hours}}'**
  String problemRadarAgeHours(int n);

  /// No description provided for @problemRadarAgeDays.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 day} other{{n} days}}'**
  String problemRadarAgeDays(int n);

  /// No description provided for @problemRadarStatusPending.
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get problemRadarStatusPending;

  /// No description provided for @problemRadarStatusConfirmed.
  ///
  /// In en, this message translates to:
  /// **'Confirmed'**
  String get problemRadarStatusConfirmed;

  /// No description provided for @problemRadarStatusPreparing.
  ///
  /// In en, this message translates to:
  /// **'Preparing'**
  String get problemRadarStatusPreparing;

  /// No description provided for @problemRadarStatusReady.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get problemRadarStatusReady;

  /// No description provided for @problemRadarStatusDelivering.
  ///
  /// In en, this message translates to:
  /// **'On the way'**
  String get problemRadarStatusDelivering;

  /// No description provided for @problemRadarStatusDelivered.
  ///
  /// In en, this message translates to:
  /// **'Delivered'**
  String get problemRadarStatusDelivered;

  /// No description provided for @problemRadarStatusFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get problemRadarStatusFailed;

  /// No description provided for @problemRadarStatusSent.
  ///
  /// In en, this message translates to:
  /// **'Sent'**
  String get problemRadarStatusSent;

  /// No description provided for @problemRadarStatusLocked.
  ///
  /// In en, this message translates to:
  /// **'Locked'**
  String get problemRadarStatusLocked;

  /// No description provided for @problemRadarStatusExpired.
  ///
  /// In en, this message translates to:
  /// **'Expired'**
  String get problemRadarStatusExpired;

  /// No description provided for @problemRadarStatusWithinAllowance.
  ///
  /// In en, this message translates to:
  /// **'Within allowance'**
  String get problemRadarStatusWithinAllowance;

  /// No description provided for @problemRadarStatusOverAllowance.
  ///
  /// In en, this message translates to:
  /// **'Over allowance'**
  String get problemRadarStatusOverAllowance;

  /// No description provided for @problemRadarWhereMerchantConfirm.
  ///
  /// In en, this message translates to:
  /// **'Orders: waiting for the merchant to confirm'**
  String get problemRadarWhereMerchantConfirm;

  /// No description provided for @problemRadarWhereDispatch.
  ///
  /// In en, this message translates to:
  /// **'Dispatch: finding a driver'**
  String get problemRadarWhereDispatch;

  /// No description provided for @problemRadarWhereRedispatch.
  ///
  /// In en, this message translates to:
  /// **'Dispatch: sending again'**
  String get problemRadarWhereRedispatch;

  /// No description provided for @problemRadarWherePreparing.
  ///
  /// In en, this message translates to:
  /// **'Orders: preparing'**
  String get problemRadarWherePreparing;

  /// No description provided for @problemRadarWhereInTransit.
  ///
  /// In en, this message translates to:
  /// **'Delivery: on the way'**
  String get problemRadarWhereInTransit;

  /// No description provided for @problemRadarWhereCashCollection.
  ///
  /// In en, this message translates to:
  /// **'Delivery: cash collection'**
  String get problemRadarWhereCashCollection;

  /// No description provided for @problemRadarWhereTopupReview.
  ///
  /// In en, this message translates to:
  /// **'Wallet: top-up review'**
  String get problemRadarWhereTopupReview;

  /// No description provided for @problemRadarWhereDriverDelay.
  ///
  /// In en, this message translates to:
  /// **'Delivery: driver delay'**
  String get problemRadarWhereDriverDelay;

  /// No description provided for @problemRadarWherePush.
  ///
  /// In en, this message translates to:
  /// **'Notifications: push'**
  String get problemRadarWherePush;

  /// No description provided for @problemRadarWherePayment.
  ///
  /// In en, this message translates to:
  /// **'Checkout: payment'**
  String get problemRadarWherePayment;

  /// No description provided for @problemRadarWhereVerifyOtp.
  ///
  /// In en, this message translates to:
  /// **'Login: code check'**
  String get problemRadarWhereVerifyOtp;

  /// No description provided for @problemRadarWhereOtpSent.
  ///
  /// In en, this message translates to:
  /// **'Login: code sent'**
  String get problemRadarWhereOtpSent;

  /// No description provided for @problemRadarNoRows.
  ///
  /// In en, this message translates to:
  /// **'Nothing to show for this signal.'**
  String get problemRadarNoRows;

  /// No description provided for @problemRadarRef.
  ///
  /// In en, this message translates to:
  /// **'#{ref}'**
  String problemRadarRef(String ref);

  /// No description provided for @problemRadarRules.
  ///
  /// In en, this message translates to:
  /// **'Rules and thresholds'**
  String get problemRadarRules;

  /// No description provided for @problemRadarThresholdAmber.
  ///
  /// In en, this message translates to:
  /// **'Amber from'**
  String get problemRadarThresholdAmber;

  /// No description provided for @problemRadarThresholdRed.
  ///
  /// In en, this message translates to:
  /// **'Red from'**
  String get problemRadarThresholdRed;

  /// No description provided for @problemRadarRuleEnabled.
  ///
  /// In en, this message translates to:
  /// **'Show this signal'**
  String get problemRadarRuleEnabled;

  /// No description provided for @problemRadarClassLabel.
  ///
  /// In en, this message translates to:
  /// **'Class'**
  String get problemRadarClassLabel;

  /// No description provided for @problemRadarActionEn.
  ///
  /// In en, this message translates to:
  /// **'Suggested action (English)'**
  String get problemRadarActionEn;

  /// No description provided for @problemRadarActionAr.
  ///
  /// In en, this message translates to:
  /// **'Suggested action (Arabic)'**
  String get problemRadarActionAr;

  /// No description provided for @problemRadarSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get problemRadarSaved;

  /// No description provided for @problemRadarInvalidThreshold.
  ///
  /// In en, this message translates to:
  /// **'Red must be at least the amber value.'**
  String get problemRadarInvalidThreshold;

  /// No description provided for @problemRadarSignalOrderPendingUnconfirmed.
  ///
  /// In en, this message translates to:
  /// **'Orders waiting for the merchant'**
  String get problemRadarSignalOrderPendingUnconfirmed;

  /// No description provided for @problemRadarSignalOrderReadyNoDriver.
  ///
  /// In en, this message translates to:
  /// **'Ready orders without a driver'**
  String get problemRadarSignalOrderReadyNoDriver;

  /// No description provided for @problemRadarSignalOrderDispatchFailed.
  ///
  /// In en, this message translates to:
  /// **'Dispatch failed'**
  String get problemRadarSignalOrderDispatchFailed;

  /// No description provided for @problemRadarSignalOrderPrepLate.
  ///
  /// In en, this message translates to:
  /// **'Late preparation'**
  String get problemRadarSignalOrderPrepLate;

  /// No description provided for @problemRadarSignalOrderDeliveryLate.
  ///
  /// In en, this message translates to:
  /// **'Late deliveries'**
  String get problemRadarSignalOrderDeliveryLate;

  /// No description provided for @problemRadarSignalMerchantUnanswered.
  ///
  /// In en, this message translates to:
  /// **'Merchants not answering'**
  String get problemRadarSignalMerchantUnanswered;

  /// No description provided for @problemRadarSignalCashNotCollected.
  ///
  /// In en, this message translates to:
  /// **'Cash not collected'**
  String get problemRadarSignalCashNotCollected;

  /// No description provided for @problemRadarSignalTopupPendingLong.
  ///
  /// In en, this message translates to:
  /// **'Top-ups waiting for review'**
  String get problemRadarSignalTopupPendingLong;

  /// No description provided for @problemRadarSignalDriverDelays.
  ///
  /// In en, this message translates to:
  /// **'Driver delay reports'**
  String get problemRadarSignalDriverDelays;

  /// No description provided for @problemRadarSignalPushFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed notifications'**
  String get problemRadarSignalPushFailed;

  /// No description provided for @problemRadarSignalPaymentFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed payments'**
  String get problemRadarSignalPaymentFailed;

  /// No description provided for @problemRadarSignalOtpLockouts.
  ///
  /// In en, this message translates to:
  /// **'Phones locked out of OTP'**
  String get problemRadarSignalOtpLockouts;

  /// No description provided for @problemRadarSignalOtpExpiredUnverified.
  ///
  /// In en, this message translates to:
  /// **'Codes expired unused'**
  String get problemRadarSignalOtpExpiredUnverified;

  /// No description provided for @orderAgain.
  ///
  /// In en, this message translates to:
  /// **'Order again'**
  String get orderAgain;

  /// No description provided for @orderAgainClosed.
  ///
  /// In en, this message translates to:
  /// **'This store is closed right now. Try again when it opens.'**
  String get orderAgainClosed;

  /// No description provided for @orderAgainNoneAvailable.
  ///
  /// In en, this message translates to:
  /// **'Those items are not available right now.'**
  String get orderAgainNoneAvailable;

  /// No description provided for @orderAgainSomeUnavailable.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 item was left out: it is not available or needs choices on its own page.} other{{count} items were left out: they are not available or need choices on their own page.}}'**
  String orderAgainSomeUnavailable(int count);

  /// No description provided for @directTitle.
  ///
  /// In en, this message translates to:
  /// **'Direct transfer'**
  String get directTitle;

  /// No description provided for @directMethods.
  ///
  /// In en, this message translates to:
  /// **'Customer payment methods'**
  String get directMethods;

  /// No description provided for @directEnable.
  ///
  /// In en, this message translates to:
  /// **'Accept direct transfers'**
  String get directEnable;

  /// No description provided for @directExplain.
  ///
  /// In en, this message translates to:
  /// **'Customers pay your store directly. You owe the platform the full delivery fee, settled monthly after owner confirmation. These are not balance top-up details.'**
  String get directExplain;

  /// No description provided for @directAdd.
  ///
  /// In en, this message translates to:
  /// **'Add payment method'**
  String get directAdd;

  /// No description provided for @directPayee.
  ///
  /// In en, this message translates to:
  /// **'Receiving number or InstaPay address'**
  String get directPayee;

  /// No description provided for @directLabel.
  ///
  /// In en, this message translates to:
  /// **'Label (optional)'**
  String get directLabel;

  /// No description provided for @directWallet.
  ///
  /// In en, this message translates to:
  /// **'Mobile wallet'**
  String get directWallet;

  /// No description provided for @directInsta.
  ///
  /// In en, this message translates to:
  /// **'InstaPay'**
  String get directInsta;

  /// No description provided for @directEmpty.
  ///
  /// In en, this message translates to:
  /// **'No payment methods yet'**
  String get directEmpty;

  /// No description provided for @directEmptyHelp.
  ///
  /// In en, this message translates to:
  /// **'Add up to 3 methods, then turn on direct transfers when the platform makes them available.'**
  String get directEmptyHelp;

  /// No description provided for @directError.
  ///
  /// In en, this message translates to:
  /// **'This action could not be completed. Refresh and try again.'**
  String get directError;

  /// No description provided for @directNotLive.
  ///
  /// In en, this message translates to:
  /// **'Direct transfers are not available yet. Your payment methods are saved.'**
  String get directNotLive;

  /// No description provided for @directNeedMethod.
  ///
  /// In en, this message translates to:
  /// **'Add a payment method first.'**
  String get directNeedMethod;

  /// No description provided for @directInvalid.
  ///
  /// In en, this message translates to:
  /// **'Check the details. Use 3–80 Latin letters, numbers, spaces or @ . _ + - for the receiving address.'**
  String get directInvalid;

  /// No description provided for @directLimit.
  ///
  /// In en, this message translates to:
  /// **'You can save up to 3 payment methods.'**
  String get directLimit;

  /// No description provided for @directRate.
  ///
  /// In en, this message translates to:
  /// **'Too many changes. Try again later.'**
  String get directRate;

  /// No description provided for @directDuplicate.
  ///
  /// In en, this message translates to:
  /// **'This payment method is already saved.'**
  String get directDuplicate;

  /// No description provided for @directSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get directSaved;

  /// No description provided for @directRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove payment method?'**
  String get directRemove;

  /// No description provided for @directRemoveHelp.
  ///
  /// In en, this message translates to:
  /// **'Existing orders keep their original receiving details.'**
  String get directRemoveHelp;

  /// No description provided for @directDues.
  ///
  /// In en, this message translates to:
  /// **'Delivery fees owed'**
  String get directDues;

  /// No description provided for @directDuesHelp.
  ///
  /// In en, this message translates to:
  /// **'Full delivery fees for completed direct-transfer orders. Marking a payment does not settle it until the owner confirms. Latest 200 entries.'**
  String get directDuesHelp;

  /// No description provided for @directDuesEmpty.
  ///
  /// In en, this message translates to:
  /// **'No delivery fees owed yet'**
  String get directDuesEmpty;

  /// No description provided for @directDueOpen.
  ///
  /// In en, this message translates to:
  /// **'Payment due'**
  String get directDueOpen;

  /// No description provided for @directDueMarked.
  ///
  /// In en, this message translates to:
  /// **'Waiting for owner confirmation'**
  String get directDueMarked;

  /// No description provided for @directDueSettled.
  ///
  /// In en, this message translates to:
  /// **'Settled'**
  String get directDueSettled;

  /// No description provided for @directDueWaived.
  ///
  /// In en, this message translates to:
  /// **'Waived'**
  String get directDueWaived;

  /// No description provided for @directDisputed.
  ///
  /// In en, this message translates to:
  /// **'Owner review'**
  String get directDisputed;

  /// No description provided for @directDueDate.
  ///
  /// In en, this message translates to:
  /// **'Due date'**
  String get directDueDate;

  /// No description provided for @directMarkDue.
  ///
  /// In en, this message translates to:
  /// **'I paid the platform'**
  String get directMarkDue;

  /// No description provided for @directMarkDueConfirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm only after you have paid the platform. The owner will verify the transfer.'**
  String get directMarkDueConfirm;

  /// No description provided for @directAwaitQuote.
  ///
  /// In en, this message translates to:
  /// **'Waiting for a delivery fee'**
  String get directAwaitQuote;

  /// No description provided for @directAwaitDriver.
  ///
  /// In en, this message translates to:
  /// **'Waiting for the driver to accept'**
  String get directAwaitDriver;

  /// No description provided for @directAcceptTotal.
  ///
  /// In en, this message translates to:
  /// **'Accept delivery fee and total'**
  String get directAcceptTotal;

  /// No description provided for @directPay.
  ///
  /// In en, this message translates to:
  /// **'Transfer to the store'**
  String get directPay;

  /// No description provided for @directMarkPaid.
  ///
  /// In en, this message translates to:
  /// **'I transferred the full amount'**
  String get directMarkPaid;

  /// No description provided for @directMarkPaidHelp.
  ///
  /// In en, this message translates to:
  /// **'Only confirm after the transfer succeeds in your payment app. This does not make a transfer for you.'**
  String get directMarkPaidHelp;

  /// No description provided for @directPaidMarked.
  ///
  /// In en, this message translates to:
  /// **'Transfer reported. Waiting for the store to confirm receipt.'**
  String get directPaidMarked;

  /// No description provided for @directConfirmed.
  ///
  /// In en, this message translates to:
  /// **'The store confirmed receipt'**
  String get directConfirmed;

  /// No description provided for @directClosed.
  ///
  /// In en, this message translates to:
  /// **'Closed without confirmed payment'**
  String get directClosed;

  /// No description provided for @directCancelledPaid.
  ///
  /// In en, this message translates to:
  /// **'Order cancelled. If you transferred any amount, contact the store for a direct refund.'**
  String get directCancelledPaid;

  /// No description provided for @directFee.
  ///
  /// In en, this message translates to:
  /// **'Delivery fee'**
  String get directFee;

  /// No description provided for @directPropose.
  ///
  /// In en, this message translates to:
  /// **'Propose delivery fee'**
  String get directPropose;

  /// No description provided for @directReceived.
  ///
  /// In en, this message translates to:
  /// **'I received the full amount'**
  String get directReceived;

  /// No description provided for @directNotReceived.
  ///
  /// In en, this message translates to:
  /// **'Payment not received'**
  String get directNotReceived;

  /// No description provided for @directNotReceivedHelp.
  ///
  /// In en, this message translates to:
  /// **'This opens a dispute for the owner. It does not apply a penalty.'**
  String get directNotReceivedHelp;

  /// No description provided for @directQuoteExpiry.
  ///
  /// In en, this message translates to:
  /// **'Offer expires'**
  String get directQuoteExpiry;

  /// No description provided for @directConfirmDeadline.
  ///
  /// In en, this message translates to:
  /// **'Receipt confirmation deadline'**
  String get directConfirmDeadline;

  /// No description provided for @directExpired.
  ///
  /// In en, this message translates to:
  /// **'The offer expired or changed. Refresh before continuing.'**
  String get directExpired;

  /// No description provided for @directDecline.
  ///
  /// In en, this message translates to:
  /// **'Decline offer'**
  String get directDecline;

  /// No description provided for @directAcceptFee.
  ///
  /// In en, this message translates to:
  /// **'Accept delivery fee'**
  String get directAcceptFee;

  /// No description provided for @directInactive.
  ///
  /// In en, this message translates to:
  /// **'No direct-transfer flow for this order'**
  String get directInactive;

  /// No description provided for @directUnknown.
  ///
  /// In en, this message translates to:
  /// **'Payment status unavailable. Refresh before taking action.'**
  String get directUnknown;

  /// No description provided for @directNoOffers.
  ///
  /// In en, this message translates to:
  /// **'No direct-transfer orders waiting'**
  String get directNoOffers;

  /// No description provided for @directDriverQueue.
  ///
  /// In en, this message translates to:
  /// **'Store delivery fee offers'**
  String get directDriverQueue;

  /// No description provided for @directReceivedHelp.
  ///
  /// In en, this message translates to:
  /// **'Confirm only after the full transfer appears in your own account. A customer report is not proof of receipt.'**
  String get directReceivedHelp;

  /// No description provided for @directAcceptHelp.
  ///
  /// In en, this message translates to:
  /// **'This locks the displayed delivery fee and total. Transfer only after accepting.'**
  String get directAcceptHelp;

  /// No description provided for @directDriverHelp.
  ///
  /// In en, this message translates to:
  /// **'Accepting fixes this delivery fee. The merchant owes the platform the full delivery fee on direct-transfer orders.'**
  String get directDriverHelp;

  /// No description provided for @directFeeInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a non-negative amount with up to 2 decimals. The server checks the owner limits.'**
  String get directFeeInvalid;

  /// No description provided for @directWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for the next step'**
  String get directWaiting;

  /// No description provided for @directCancelled.
  ///
  /// In en, this message translates to:
  /// **'Direct transfer closed because the order was cancelled.'**
  String get directCancelled;

  /// No description provided for @directFeeBounds.
  ///
  /// In en, this message translates to:
  /// **'The delivery fee is outside the owner limits. Ask support for the allowed range.'**
  String get directFeeBounds;

  /// No description provided for @directNoDriver.
  ///
  /// In en, this message translates to:
  /// **'A driver must be assigned before proposing a fee.'**
  String get directNoDriver;

  /// No description provided for @directLimitsMissing.
  ///
  /// In en, this message translates to:
  /// **'The owner has not set delivery fee limits yet.'**
  String get directLimitsMissing;

  /// No description provided for @directExpiresIn.
  ///
  /// In en, this message translates to:
  /// **'Expires in {time} min'**
  String directExpiresIn(String time);

  /// No description provided for @directDeadlineIn.
  ///
  /// In en, this message translates to:
  /// **'Confirm receipt within {time} h'**
  String directDeadlineIn(String time);

  /// No description provided for @directTimeExpired.
  ///
  /// In en, this message translates to:
  /// **'Expired. Refresh for the latest status.'**
  String get directTimeExpired;

  /// No description provided for @directDriverOffer.
  ///
  /// In en, this message translates to:
  /// **'The store offers this delivery fee'**
  String get directDriverOffer;

  /// No description provided for @directDuesShort.
  ///
  /// In en, this message translates to:
  /// **'Fees owed'**
  String get directDuesShort;

  /// No description provided for @directCustomerExplain.
  ///
  /// In en, this message translates to:
  /// **'You pay the store directly after accepting the delivery fee and total. No money is transferred automatically.'**
  String get directCustomerExplain;

  /// No description provided for @directOffersShort.
  ///
  /// In en, this message translates to:
  /// **'Delivery offers'**
  String get directOffersShort;

  /// No description provided for @podTitle.
  ///
  /// In en, this message translates to:
  /// **'Delivery proof'**
  String get podTitle;

  /// No description provided for @podNoCode.
  ///
  /// In en, this message translates to:
  /// **'Cannot use the delivery code?'**
  String get podNoCode;

  /// No description provided for @podPhoto.
  ///
  /// In en, this message translates to:
  /// **'Take a delivery photo'**
  String get podPhoto;

  /// No description provided for @podPhotoHint.
  ///
  /// In en, this message translates to:
  /// **'Photograph the parcel at the delivery point. Avoid faces, IDs and private documents.'**
  String get podPhotoHint;

  /// No description provided for @podReason.
  ///
  /// In en, this message translates to:
  /// **'Why was no code used?'**
  String get podReason;

  /// No description provided for @podAbsent.
  ///
  /// In en, this message translates to:
  /// **'Customer absent'**
  String get podAbsent;

  /// No description provided for @podCodeFailed.
  ///
  /// In en, this message translates to:
  /// **'Code not working'**
  String get podCodeFailed;

  /// No description provided for @podOther.
  ///
  /// In en, this message translates to:
  /// **'Other reason'**
  String get podOther;

  /// No description provided for @podReasonText.
  ///
  /// In en, this message translates to:
  /// **'Short explanation'**
  String get podReasonText;

  /// No description provided for @podFlag.
  ///
  /// In en, this message translates to:
  /// **'This completion will be flagged for review. Cash collection remains a separate step.'**
  String get podFlag;

  /// No description provided for @podSubmit.
  ///
  /// In en, this message translates to:
  /// **'Complete with photo'**
  String get podSubmit;

  /// No description provided for @podRetryPhoto.
  ///
  /// In en, this message translates to:
  /// **'Retake photo'**
  String get podRetryPhoto;

  /// No description provided for @podReady.
  ///
  /// In en, this message translates to:
  /// **'Photo ready'**
  String get podReady;

  /// No description provided for @podError.
  ///
  /// In en, this message translates to:
  /// **'Could not save delivery proof. Your delivery has not been confirmed. Try again.'**
  String get podError;

  /// No description provided for @podInvalidPhoto.
  ///
  /// In en, this message translates to:
  /// **'Use a JPEG, PNG or WebP image under 10 MB.'**
  String get podInvalidPhoto;

  /// No description provided for @podReasonRequired.
  ///
  /// In en, this message translates to:
  /// **'Choose a reason, or write 3–300 characters.'**
  String get podReasonRequired;

  /// No description provided for @podCode.
  ///
  /// In en, this message translates to:
  /// **'Completed with verified code'**
  String get podCode;

  /// No description provided for @podFallback.
  ///
  /// In en, this message translates to:
  /// **'Photo completion without code. Needs review.'**
  String get podFallback;

  /// No description provided for @podUnknown.
  ///
  /// In en, this message translates to:
  /// **'No verified proof recorded'**
  String get podUnknown;

  /// No description provided for @podViewPhoto.
  ///
  /// In en, this message translates to:
  /// **'View delivery photo'**
  String get podViewPhoto;

  /// No description provided for @podReadError.
  ///
  /// In en, this message translates to:
  /// **'Delivery proof is unavailable. Retry.'**
  String get podReadError;

  /// No description provided for @podPhotoError.
  ///
  /// In en, this message translates to:
  /// **'Could not load the photo. Close and open it again.'**
  String get podPhotoError;

  /// No description provided for @podCustomerDone.
  ///
  /// In en, this message translates to:
  /// **'Delivered with a confirmation photo'**
  String get podCustomerDone;

  /// No description provided for @podCameraDenied.
  ///
  /// In en, this message translates to:
  /// **'Allow camera access in your device settings, then try again.'**
  String get podCameraDenied;

  /// No description provided for @podWrongState.
  ///
  /// In en, this message translates to:
  /// **'This delivery is no longer in progress. Go back and refresh.'**
  String get podWrongState;

  /// No description provided for @podNotAssigned.
  ///
  /// In en, this message translates to:
  /// **'This delivery is not assigned to you. Go back and refresh.'**
  String get podNotAssigned;

  /// No description provided for @podDisabledHint.
  ///
  /// In en, this message translates to:
  /// **'Take a photo and choose a reason to enable completion.'**
  String get podDisabledHint;

  /// No description provided for @adminOwnerOnly.
  ///
  /// In en, this message translates to:
  /// **'Only the account owner can do this for now.'**
  String get adminOwnerOnly;

  /// No description provided for @walletTitle.
  ///
  /// In en, this message translates to:
  /// **'Commission'**
  String get walletTitle;

  /// No description provided for @walletOwed.
  ///
  /// In en, this message translates to:
  /// **'You owe the platform'**
  String get walletOwed;

  /// No description provided for @walletAvailable.
  ///
  /// In en, this message translates to:
  /// **'Available'**
  String get walletAvailable;

  /// No description provided for @walletAvailableUnknown.
  ///
  /// In en, this message translates to:
  /// **'Not available yet'**
  String get walletAvailableUnknown;

  /// No description provided for @walletDues.
  ///
  /// In en, this message translates to:
  /// **'You owe'**
  String get walletDues;

  /// No description provided for @walletDuesLine.
  ///
  /// In en, this message translates to:
  /// **'You owe {amount}'**
  String walletDuesLine(String amount);

  /// No description provided for @walletDuesUnknown.
  ///
  /// In en, this message translates to:
  /// **'Not final yet'**
  String get walletDuesUnknown;

  /// No description provided for @walletCompensations.
  ///
  /// In en, this message translates to:
  /// **'Compensations'**
  String get walletCompensations;

  /// No description provided for @walletPrepaidCredit.
  ///
  /// In en, this message translates to:
  /// **'Prepaid credit'**
  String get walletPrepaidCredit;

  /// No description provided for @walletCredit.
  ///
  /// In en, this message translates to:
  /// **'Your credit'**
  String get walletCredit;

  /// No description provided for @walletSettled.
  ///
  /// In en, this message translates to:
  /// **'Account is clear'**
  String get walletSettled;

  /// No description provided for @walletStateGrace.
  ///
  /// In en, this message translates to:
  /// **'Pay within the grace period to keep taking orders.'**
  String get walletStateGrace;

  /// No description provided for @walletStateWarning.
  ///
  /// In en, this message translates to:
  /// **'Your shop will close soon unless you top up.'**
  String get walletStateWarning;

  /// No description provided for @walletStateLocked.
  ///
  /// In en, this message translates to:
  /// **'Your shop is closed to new orders until you top up. Orders already in progress will still finish.'**
  String get walletStateLocked;

  /// No description provided for @walletGraceEnds.
  ///
  /// In en, this message translates to:
  /// **'Pay before {date}'**
  String walletGraceEnds(String date);

  /// No description provided for @walletDebtCap.
  ///
  /// In en, this message translates to:
  /// **'Closes automatically at {amount} owed'**
  String walletDebtCap(String amount);

  /// No description provided for @walletTopupAction.
  ///
  /// In en, this message translates to:
  /// **'I sent a top-up'**
  String get walletTopupAction;

  /// No description provided for @walletTopupHelp.
  ///
  /// In en, this message translates to:
  /// **'Send the amount to the platform, then tell us the amount and your transfer reference. The platform checks it and credits your account.'**
  String get walletTopupHelp;

  /// No description provided for @walletTopupHelpNoDestination.
  ///
  /// In en, this message translates to:
  /// **'Already sent a top-up? Tell us the amount and your transfer reference here. The platform checks it and credits your account. Send new top-ups only after the payment details show.'**
  String get walletTopupHelpNoDestination;

  /// No description provided for @walletTopupAmount.
  ///
  /// In en, this message translates to:
  /// **'Amount'**
  String get walletTopupAmount;

  /// No description provided for @walletTopupRef.
  ///
  /// In en, this message translates to:
  /// **'Transfer reference'**
  String get walletTopupRef;

  /// No description provided for @walletTopupSent.
  ///
  /// In en, this message translates to:
  /// **'Top-up request sent. It will be credited after review.'**
  String get walletTopupSent;

  /// No description provided for @walletTopupPending.
  ///
  /// In en, this message translates to:
  /// **'Waiting for review'**
  String get walletTopupPending;

  /// No description provided for @walletTopupApproved.
  ///
  /// In en, this message translates to:
  /// **'Credited'**
  String get walletTopupApproved;

  /// No description provided for @walletTopupRejected.
  ///
  /// In en, this message translates to:
  /// **'Rejected'**
  String get walletTopupRejected;

  /// No description provided for @commissionTopupsTitle.
  ///
  /// In en, this message translates to:
  /// **'Commission top-ups'**
  String get commissionTopupsTitle;

  /// No description provided for @commissionTopupsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No commission top-ups here'**
  String get commissionTopupsEmpty;

  /// No description provided for @commissionTopupApproveTitle.
  ///
  /// In en, this message translates to:
  /// **'Approve top-up'**
  String get commissionTopupApproveTitle;

  /// No description provided for @commissionTopupRejectTitle.
  ///
  /// In en, this message translates to:
  /// **'Reject top-up'**
  String get commissionTopupRejectTitle;

  /// No description provided for @commissionTopupRequestedLine.
  ///
  /// In en, this message translates to:
  /// **'Requested: {amount} {symbol}'**
  String commissionTopupRequestedLine(Object amount, Object symbol);

  /// No description provided for @commissionTopupCreditedAmount.
  ///
  /// In en, this message translates to:
  /// **'Credited amount'**
  String get commissionTopupCreditedAmount;

  /// No description provided for @commissionTopupReason.
  ///
  /// In en, this message translates to:
  /// **'Reason'**
  String get commissionTopupReason;

  /// No description provided for @commissionTopupReasonHint.
  ///
  /// In en, this message translates to:
  /// **'Required when crediting less or rejecting'**
  String get commissionTopupReasonHint;

  /// No description provided for @commissionTopupReasonRequired.
  ///
  /// In en, this message translates to:
  /// **'Add a reason when crediting less or rejecting'**
  String get commissionTopupReasonRequired;

  /// No description provided for @commissionTopupReasonLine.
  ///
  /// In en, this message translates to:
  /// **'Note: {reason}'**
  String commissionTopupReasonLine(Object reason);

  /// No description provided for @commissionTopupReplyAttach.
  ///
  /// In en, this message translates to:
  /// **'Attach a reply screenshot (optional)'**
  String get commissionTopupReplyAttach;

  /// No description provided for @commissionTopupReplyChange.
  ///
  /// In en, this message translates to:
  /// **'Change the reply screenshot'**
  String get commissionTopupReplyChange;

  /// No description provided for @commissionTopupCreditedOf.
  ///
  /// In en, this message translates to:
  /// **'Credited {credited} of {requested} {symbol}'**
  String commissionTopupCreditedOf(
    Object credited,
    Object requested,
    Object symbol,
  );

  /// No description provided for @commissionTopupPriorClaims.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{The same reference was used in 1 earlier reviewed request} other{The same reference was used in {count} earlier reviewed requests}}'**
  String commissionTopupPriorClaims(num count);

  /// No description provided for @commissionTopupProofView.
  ///
  /// In en, this message translates to:
  /// **'View proof'**
  String get commissionTopupProofView;

  /// No description provided for @commissionTopupProofTitle.
  ///
  /// In en, this message translates to:
  /// **'Proof'**
  String get commissionTopupProofTitle;

  /// No description provided for @commissionTopupCreditScale.
  ///
  /// In en, this message translates to:
  /// **'Use at most 2 decimals.'**
  String get commissionTopupCreditScale;

  /// No description provided for @commissionTopupCreditTooHigh.
  ///
  /// In en, this message translates to:
  /// **'The credit can\'t be more than the requested amount.'**
  String get commissionTopupCreditTooHigh;

  /// No description provided for @commissionTopupErrInvalidAmount.
  ///
  /// In en, this message translates to:
  /// **'That amount isn\'t valid. Check it and try again.'**
  String get commissionTopupErrInvalidAmount;

  /// No description provided for @commissionTopupErrReasonRequired.
  ///
  /// In en, this message translates to:
  /// **'Add a reason first.'**
  String get commissionTopupErrReasonRequired;

  /// No description provided for @commissionTopupErrInvalidProof.
  ///
  /// In en, this message translates to:
  /// **'The reply screenshot couldn\'t be verified. Attach it again.'**
  String get commissionTopupErrInvalidProof;

  /// No description provided for @commissionTopupErrForbidden.
  ///
  /// In en, this message translates to:
  /// **'You can\'t review this request.'**
  String get commissionTopupErrForbidden;

  /// No description provided for @commissionTopupReplyView.
  ///
  /// In en, this message translates to:
  /// **'View reply'**
  String get commissionTopupReplyView;

  /// No description provided for @commissionTopupSaved.
  ///
  /// In en, this message translates to:
  /// **'Review saved'**
  String get commissionTopupSaved;

  /// No description provided for @commissionTopupConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm the review'**
  String get commissionTopupConfirmTitle;

  /// No description provided for @commissionTopupConfirmShop.
  ///
  /// In en, this message translates to:
  /// **'Store: {name}'**
  String commissionTopupConfirmShop(Object name);

  /// No description provided for @commissionTopupConfirmRef.
  ///
  /// In en, this message translates to:
  /// **'Reference: {reference}'**
  String commissionTopupConfirmRef(Object reference);

  /// No description provided for @commissionTopupConfirmRequested.
  ///
  /// In en, this message translates to:
  /// **'Requested: {requested} {symbol}'**
  String commissionTopupConfirmRequested(Object requested, Object symbol);

  /// No description provided for @commissionTopupConfirmCredit.
  ///
  /// In en, this message translates to:
  /// **'Credit to the store: {credited} {symbol}'**
  String commissionTopupConfirmCredit(Object credited, Object symbol);

  /// No description provided for @commissionTopupConfirmCreditLower.
  ///
  /// In en, this message translates to:
  /// **'Credit to the store: {credited} {symbol} (less than requested)'**
  String commissionTopupConfirmCreditLower(Object credited, Object symbol);

  /// No description provided for @commissionTopupConfirmRejectNote.
  ///
  /// In en, this message translates to:
  /// **'This top-up will be rejected'**
  String get commissionTopupConfirmRejectNote;

  /// No description provided for @commissionTopupProofFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open the proof. Try again.'**
  String get commissionTopupProofFailed;

  /// No description provided for @commissionTopupFailed.
  ///
  /// In en, this message translates to:
  /// **'Review failed ({code})'**
  String commissionTopupFailed(Object code);

  /// No description provided for @walletTopupsTitle.
  ///
  /// In en, this message translates to:
  /// **'Top-up requests'**
  String get walletTopupsTitle;

  /// No description provided for @walletTopupCreditedOf.
  ///
  /// In en, this message translates to:
  /// **'Credited {credited} of the requested {requested}'**
  String walletTopupCreditedOf(Object credited, Object requested);

  /// No description provided for @walletTopupReason.
  ///
  /// In en, this message translates to:
  /// **'Note: {reason}'**
  String walletTopupReason(Object reason);

  /// No description provided for @walletTopupViewReply.
  ///
  /// In en, this message translates to:
  /// **'View the reply'**
  String get walletTopupViewReply;

  /// No description provided for @walletTopupReplyUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Could not open the reply'**
  String get walletTopupReplyUnavailable;

  /// No description provided for @walletLedgerTitle.
  ///
  /// In en, this message translates to:
  /// **'Account history'**
  String get walletLedgerTitle;

  /// No description provided for @walletLedgerEmpty.
  ///
  /// In en, this message translates to:
  /// **'No entries yet'**
  String get walletLedgerEmpty;

  /// No description provided for @walletKindTopup.
  ///
  /// In en, this message translates to:
  /// **'Top-up'**
  String get walletKindTopup;

  /// No description provided for @walletKindCommission.
  ///
  /// In en, this message translates to:
  /// **'Order commission'**
  String get walletKindCommission;

  /// No description provided for @walletKindDelivery.
  ///
  /// In en, this message translates to:
  /// **'Delivery commission'**
  String get walletKindDelivery;

  /// No description provided for @walletKindReversal.
  ///
  /// In en, this message translates to:
  /// **'Commission returned'**
  String get walletKindReversal;

  /// No description provided for @walletKindAdjust.
  ///
  /// In en, this message translates to:
  /// **'Adjustment'**
  String get walletKindAdjust;

  /// No description provided for @walletLocked.
  ///
  /// In en, this message translates to:
  /// **'Your shop is locked because the commission account is overdue.'**
  String get walletLocked;

  /// No description provided for @walletDebt.
  ///
  /// In en, this message translates to:
  /// **'Clear your commission account before changing this.'**
  String get walletDebt;

  /// No description provided for @handoffConfirm.
  ///
  /// In en, this message translates to:
  /// **'I handed over the delivery fee'**
  String get handoffConfirm;

  /// No description provided for @handoffConfirmDriver.
  ///
  /// In en, this message translates to:
  /// **'I received the delivery fee'**
  String get handoffConfirmDriver;

  /// No description provided for @handoffConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Confirm only when the money changed hands.'**
  String get handoffConfirmBody;

  /// No description provided for @handoffComplain.
  ///
  /// In en, this message translates to:
  /// **'Report a problem'**
  String get handoffComplain;

  /// No description provided for @handoffReasonHint.
  ///
  /// In en, this message translates to:
  /// **'What went wrong?'**
  String get handoffReasonHint;

  /// No description provided for @handoffDone.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get handoffDone;

  /// No description provided for @handoffComplaintSent.
  ///
  /// In en, this message translates to:
  /// **'Report sent to the platform.'**
  String get handoffComplaintSent;

  /// No description provided for @handoffUnderReview.
  ///
  /// In en, this message translates to:
  /// **'Report sent. The platform is reviewing it.'**
  String get handoffUnderReview;

  /// No description provided for @handoffWaitingOther.
  ///
  /// In en, this message translates to:
  /// **'You confirmed. Waiting for the other side to confirm.'**
  String get handoffWaitingOther;

  /// No description provided for @handoffAwaitDriver.
  ///
  /// In en, this message translates to:
  /// **'Waiting for you: confirm once the merchant paid you the delivery fee.'**
  String get handoffAwaitDriver;

  /// No description provided for @handoffAwaitMerchant.
  ///
  /// In en, this message translates to:
  /// **'Waiting for you: confirm once you paid the driver the delivery fee.'**
  String get handoffAwaitMerchant;

  /// No description provided for @handoffLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load delivery fee confirmations.'**
  String get handoffLoadFailed;

  /// No description provided for @handoffErrNotFound.
  ///
  /// In en, this message translates to:
  /// **'This delivery fee record was not found.'**
  String get handoffErrNotFound;

  /// No description provided for @handoffErrState.
  ///
  /// In en, this message translates to:
  /// **'This delivery fee record already changed. Showing the latest state.'**
  String get handoffErrState;

  /// No description provided for @handoffReasonShort.
  ///
  /// In en, this message translates to:
  /// **'At least 3 characters.'**
  String get handoffReasonShort;

  /// No description provided for @handoffShopLabel.
  ///
  /// In en, this message translates to:
  /// **'Shop: {shop}'**
  String handoffShopLabel(String shop);

  /// No description provided for @handoffScopeUnknown.
  ///
  /// In en, this message translates to:
  /// **'Delivery fee confirmations are being updated. Retry in a moment.'**
  String get handoffScopeUnknown;

  /// No description provided for @walletAmountInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter an amount above zero, such as 200 or 150.50.'**
  String get walletAmountInvalid;

  /// No description provided for @walletErrPending.
  ///
  /// In en, this message translates to:
  /// **'You already have several top-up requests waiting. Wait for review first.'**
  String get walletErrPending;

  /// No description provided for @walletErrProof.
  ///
  /// In en, this message translates to:
  /// **'The attached proof is not valid.'**
  String get walletErrProof;

  /// No description provided for @walletErrNoMerchant.
  ///
  /// In en, this message translates to:
  /// **'No shop found for this account.'**
  String get walletErrNoMerchant;

  /// No description provided for @walletAccountInstapay.
  ///
  /// In en, this message translates to:
  /// **'InstaPay'**
  String get walletAccountInstapay;

  /// No description provided for @walletAccountVodafone.
  ///
  /// In en, this message translates to:
  /// **'Vodafone Cash'**
  String get walletAccountVodafone;

  /// No description provided for @walletAccountsUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Payment details unavailable. Pull to refresh.'**
  String get walletAccountsUnavailable;

  /// No description provided for @walletErrKeyStore.
  ///
  /// In en, this message translates to:
  /// **'Could not save this request safely on this device, so nothing was sent. Free some storage and try again.'**
  String get walletErrKeyStore;

  /// No description provided for @walletPayeeCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get walletPayeeCopy;

  /// No description provided for @walletPayeeCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get walletPayeeCopied;

  /// No description provided for @walletGraceNeutral.
  ///
  /// In en, this message translates to:
  /// **'Pay the amount you owe to keep your shop open.'**
  String get walletGraceNeutral;

  /// No description provided for @merchantRemoved.
  ///
  /// In en, this message translates to:
  /// **'Merchant removed'**
  String get merchantRemoved;

  /// No description provided for @complaintDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete complaint'**
  String get complaintDelete;

  /// No description provided for @complaintDeleteConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete this complaint?'**
  String get complaintDeleteConfirmTitle;

  /// No description provided for @complaintDeleteConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'The complaint and its notifications will be removed for good. A linked chat or sanction stays, but is no longer linked to it.'**
  String get complaintDeleteConfirmBody;

  /// No description provided for @complaintDeleted.
  ///
  /// In en, this message translates to:
  /// **'Complaint deleted'**
  String get complaintDeleted;

  /// No description provided for @complaintDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not delete the complaint. Please try again.'**
  String get complaintDeleteFailed;

  /// No description provided for @complaintStatusSaved.
  ///
  /// In en, this message translates to:
  /// **'Status updated'**
  String get complaintStatusSaved;

  /// No description provided for @complaintNoteAdded.
  ///
  /// In en, this message translates to:
  /// **'Note added'**
  String get complaintNoteAdded;

  /// No description provided for @complaintDeleteNoPermission.
  ///
  /// In en, this message translates to:
  /// **'You do not have permission to delete this complaint.'**
  String get complaintDeleteNoPermission;

  /// No description provided for @complaintDecisionLabel.
  ///
  /// In en, this message translates to:
  /// **'Decision for the customer'**
  String get complaintDecisionLabel;

  /// No description provided for @complaintDecisionHint.
  ///
  /// In en, this message translates to:
  /// **'The customer sees this text. Internal admin notes stay private.'**
  String get complaintDecisionHint;

  /// No description provided for @complaintResolutionNote.
  ///
  /// In en, this message translates to:
  /// **'Resolution'**
  String get complaintResolutionNote;

  /// No description provided for @complaintUnderReview.
  ///
  /// In en, this message translates to:
  /// **'Under review'**
  String get complaintUnderReview;

  /// No description provided for @myRolesTitle.
  ///
  /// In en, this message translates to:
  /// **'Your accounts'**
  String get myRolesTitle;

  /// No description provided for @myRolesExplain.
  ///
  /// In en, this message translates to:
  /// **'You can use Delwaqty in more than one way with the same login. To switch, open the other Delwaqty app and sign in with the same account.'**
  String get myRolesExplain;

  /// No description provided for @myRolesSignInWith.
  ///
  /// In en, this message translates to:
  /// **'Sign in with:'**
  String get myRolesSignInWith;

  /// No description provided for @myRolesMainAccount.
  ///
  /// In en, this message translates to:
  /// **'This is your main account'**
  String get myRolesMainAccount;

  /// No description provided for @myRolesOpenApp.
  ///
  /// In en, this message translates to:
  /// **'Open the {app} app'**
  String myRolesOpenApp(String app);

  /// No description provided for @myRolesAppCustomer.
  ///
  /// In en, this message translates to:
  /// **'Delwaqty'**
  String get myRolesAppCustomer;

  /// No description provided for @myRolesAppDriver.
  ///
  /// In en, this message translates to:
  /// **'Delwaqty Delivery'**
  String get myRolesAppDriver;

  /// No description provided for @myRolesAppProvider.
  ///
  /// In en, this message translates to:
  /// **'Delwaqty Merchant'**
  String get myRolesAppProvider;

  /// No description provided for @myRolesOpenAppStore.
  ///
  /// In en, this message translates to:
  /// **'Open the {app} app. Your store dashboard is there.'**
  String myRolesOpenAppStore(String app);

  /// No description provided for @permMemberView.
  ///
  /// In en, this message translates to:
  /// **'See members'**
  String get permMemberView;

  /// No description provided for @permMemberViewTimeline.
  ///
  /// In en, this message translates to:
  /// **'See a member\'s history'**
  String get permMemberViewTimeline;

  /// No description provided for @permMemberViewComplaints.
  ///
  /// In en, this message translates to:
  /// **'See a member\'s complaints'**
  String get permMemberViewComplaints;

  /// No description provided for @permMemberViewDocuments.
  ///
  /// In en, this message translates to:
  /// **'See a member\'s documents'**
  String get permMemberViewDocuments;

  /// No description provided for @permMemberViewLocation.
  ///
  /// In en, this message translates to:
  /// **'See a member\'s location'**
  String get permMemberViewLocation;

  /// No description provided for @permMemberViewChatHistory.
  ///
  /// In en, this message translates to:
  /// **'Read a member\'s chats'**
  String get permMemberViewChatHistory;

  /// No description provided for @permMemberWarn.
  ///
  /// In en, this message translates to:
  /// **'Warn members'**
  String get permMemberWarn;

  /// No description provided for @permMemberRestrict.
  ///
  /// In en, this message translates to:
  /// **'Restrict members'**
  String get permMemberRestrict;

  /// No description provided for @permMemberSuspend.
  ///
  /// In en, this message translates to:
  /// **'Suspend members'**
  String get permMemberSuspend;

  /// No description provided for @permMemberModerate.
  ///
  /// In en, this message translates to:
  /// **'Review member requests'**
  String get permMemberModerate;

  /// No description provided for @permMemberBan.
  ///
  /// In en, this message translates to:
  /// **'Ban members'**
  String get permMemberBan;

  /// No description provided for @permMemberDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete members'**
  String get permMemberDelete;

  /// No description provided for @permOrderView.
  ///
  /// In en, this message translates to:
  /// **'See orders'**
  String get permOrderView;

  /// No description provided for @permOrderManage.
  ///
  /// In en, this message translates to:
  /// **'Manage orders'**
  String get permOrderManage;

  /// No description provided for @permOrderDispatch.
  ///
  /// In en, this message translates to:
  /// **'Send orders to drivers'**
  String get permOrderDispatch;

  /// No description provided for @permOrderCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel orders'**
  String get permOrderCancel;

  /// No description provided for @permMerchantView.
  ///
  /// In en, this message translates to:
  /// **'See merchants'**
  String get permMerchantView;

  /// No description provided for @permMerchantEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit merchants'**
  String get permMerchantEdit;

  /// No description provided for @permMerchantApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve merchants'**
  String get permMerchantApprove;

  /// No description provided for @permMerchantSuspend.
  ///
  /// In en, this message translates to:
  /// **'Suspend merchants'**
  String get permMerchantSuspend;

  /// No description provided for @permPharmacyLicenseApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve pharmacy licenses'**
  String get permPharmacyLicenseApprove;

  /// No description provided for @permDriverView.
  ///
  /// In en, this message translates to:
  /// **'See drivers'**
  String get permDriverView;

  /// No description provided for @permDriverApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve drivers'**
  String get permDriverApprove;

  /// No description provided for @permDriverVerify.
  ///
  /// In en, this message translates to:
  /// **'Verify drivers'**
  String get permDriverVerify;

  /// No description provided for @permDriverSuspend.
  ///
  /// In en, this message translates to:
  /// **'Suspend drivers'**
  String get permDriverSuspend;

  /// No description provided for @permOfferCreate.
  ///
  /// In en, this message translates to:
  /// **'Create offers'**
  String get permOfferCreate;

  /// No description provided for @permOfferReview.
  ///
  /// In en, this message translates to:
  /// **'Review offers'**
  String get permOfferReview;

  /// No description provided for @permOfferApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve offers'**
  String get permOfferApprove;

  /// No description provided for @permOfferPublish.
  ///
  /// In en, this message translates to:
  /// **'Publish offers'**
  String get permOfferPublish;

  /// No description provided for @permFinancialView.
  ///
  /// In en, this message translates to:
  /// **'See the money screens'**
  String get permFinancialView;

  /// No description provided for @permFinancialSettlementApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve settlements'**
  String get permFinancialSettlementApprove;

  /// No description provided for @permFinancialTopupApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve top-ups'**
  String get permFinancialTopupApprove;

  /// No description provided for @permFinancialWalletManage.
  ///
  /// In en, this message translates to:
  /// **'Manage wallets'**
  String get permFinancialWalletManage;

  /// No description provided for @permFinancialCollect.
  ///
  /// In en, this message translates to:
  /// **'Collect cash'**
  String get permFinancialCollect;

  /// No description provided for @permPlatformRevenue.
  ///
  /// In en, this message translates to:
  /// **'See platform revenue'**
  String get permPlatformRevenue;

  /// No description provided for @permEscalationView.
  ///
  /// In en, this message translates to:
  /// **'See escalated cases'**
  String get permEscalationView;

  /// No description provided for @permEscalationResolve.
  ///
  /// In en, this message translates to:
  /// **'Resolve escalated cases'**
  String get permEscalationResolve;

  /// No description provided for @permEmergencyView.
  ///
  /// In en, this message translates to:
  /// **'See emergencies'**
  String get permEmergencyView;

  /// No description provided for @permEmergencyAudio.
  ///
  /// In en, this message translates to:
  /// **'Listen to emergency audio'**
  String get permEmergencyAudio;

  /// No description provided for @permAdminCreate.
  ///
  /// In en, this message translates to:
  /// **'Create admins'**
  String get permAdminCreate;

  /// No description provided for @permAdminAssign.
  ///
  /// In en, this message translates to:
  /// **'Assign admins'**
  String get permAdminAssign;

  /// No description provided for @permAdminRoleAssign.
  ///
  /// In en, this message translates to:
  /// **'Change admin roles'**
  String get permAdminRoleAssign;

  /// No description provided for @permAdminRegionAssign.
  ///
  /// In en, this message translates to:
  /// **'Set admin areas'**
  String get permAdminRegionAssign;

  /// No description provided for @permAdminSupervisorAssign.
  ///
  /// In en, this message translates to:
  /// **'Set who an admin reports to'**
  String get permAdminSupervisorAssign;

  /// No description provided for @permAdminSuspend.
  ///
  /// In en, this message translates to:
  /// **'Suspend admins'**
  String get permAdminSuspend;

  /// No description provided for @permAnalyticsView.
  ///
  /// In en, this message translates to:
  /// **'See reports'**
  String get permAnalyticsView;

  /// No description provided for @permAuditLogView.
  ///
  /// In en, this message translates to:
  /// **'See the activity log'**
  String get permAuditLogView;

  /// No description provided for @permSettingsView.
  ///
  /// In en, this message translates to:
  /// **'See settings'**
  String get permSettingsView;

  /// No description provided for @permSettingsEdit.
  ///
  /// In en, this message translates to:
  /// **'Change settings'**
  String get permSettingsEdit;

  /// No description provided for @permVerificationGrant.
  ///
  /// In en, this message translates to:
  /// **'Give the verified badge'**
  String get permVerificationGrant;

  /// No description provided for @permGroupMembers.
  ///
  /// In en, this message translates to:
  /// **'Members'**
  String get permGroupMembers;

  /// No description provided for @permGroupOrders.
  ///
  /// In en, this message translates to:
  /// **'Orders'**
  String get permGroupOrders;

  /// No description provided for @permGroupMerchants.
  ///
  /// In en, this message translates to:
  /// **'Merchants'**
  String get permGroupMerchants;

  /// No description provided for @permGroupDrivers.
  ///
  /// In en, this message translates to:
  /// **'Drivers'**
  String get permGroupDrivers;

  /// No description provided for @permGroupOffers.
  ///
  /// In en, this message translates to:
  /// **'Offers'**
  String get permGroupOffers;

  /// No description provided for @permGroupFinance.
  ///
  /// In en, this message translates to:
  /// **'Money'**
  String get permGroupFinance;

  /// No description provided for @permGroupSupport.
  ///
  /// In en, this message translates to:
  /// **'Support and emergencies'**
  String get permGroupSupport;

  /// No description provided for @permGroupAdmins.
  ///
  /// In en, this message translates to:
  /// **'Admins'**
  String get permGroupAdmins;

  /// No description provided for @permGroupPlatform.
  ///
  /// In en, this message translates to:
  /// **'Reports and settings'**
  String get permGroupPlatform;

  /// No description provided for @permGroupCount.
  ///
  /// In en, this message translates to:
  /// **'{granted} of {total} on'**
  String permGroupCount(int granted, int total);

  /// No description provided for @permOwnerOnlyHint.
  ///
  /// In en, this message translates to:
  /// **'Some permissions (money, bans, deleting, admin management and others) can only be changed by the account owner.'**
  String get permOwnerOnlyHint;

  /// No description provided for @permNeedAreaFirst.
  ///
  /// In en, this message translates to:
  /// **'Choose this admin\'s area first, then try again.'**
  String get permNeedAreaFirst;

  /// No description provided for @permNothingToRevoke.
  ///
  /// In en, this message translates to:
  /// **'You can\'t remove this permission. The owner set it, or it is outside your area.'**
  String get permNothingToRevoke;

  /// No description provided for @permNotHeld.
  ///
  /// In en, this message translates to:
  /// **'You can only give permissions you have yourself.'**
  String get permNotHeld;

  /// No description provided for @permAreaOutOfScope.
  ///
  /// In en, this message translates to:
  /// **'That area is outside your area.'**
  String get permAreaOutOfScope;

  /// No description provided for @permNotYourAdmin.
  ///
  /// In en, this message translates to:
  /// **'This admin is not under you.'**
  String get permNotYourAdmin;

  /// No description provided for @permPartialFail.
  ///
  /// In en, this message translates to:
  /// **'The role was saved, but {count} permission changes did not go through: {names}.'**
  String permPartialFail(int count, String names);

  /// No description provided for @permGroupCountLocked.
  ///
  /// In en, this message translates to:
  /// **'{granted} of {total} on · {locked} owner only'**
  String permGroupCountLocked(int granted, int total, int locked);

  /// No description provided for @permStateOn.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get permStateOn;

  /// No description provided for @permStateOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get permStateOff;

  /// No description provided for @permStateOwnerOnly.
  ///
  /// In en, this message translates to:
  /// **'Owner only'**
  String get permStateOwnerOnly;

  /// No description provided for @permLockedReason.
  ///
  /// In en, this message translates to:
  /// **'Only the account owner can change this permission.'**
  String get permLockedReason;

  /// No description provided for @permSearchEmpty.
  ///
  /// In en, this message translates to:
  /// **'No permission matches your search.'**
  String get permSearchEmpty;

  /// No description provided for @permConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Give this permission?'**
  String get permConfirmTitle;

  /// No description provided for @permConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'\"{name}\" gives access to money or to managing other admins. Are you sure?'**
  String permConfirmBody(String name);

  /// No description provided for @permConfirmYes.
  ///
  /// In en, this message translates to:
  /// **'Yes, give it'**
  String get permConfirmYes;

  /// No description provided for @permGroupAllLocked.
  ///
  /// In en, this message translates to:
  /// **'{locked} owner only'**
  String permGroupAllLocked(int locked);

  /// No description provided for @permDifferentScope.
  ///
  /// In en, this message translates to:
  /// **'This permission already exists for this admin in a different area. Remove it there first.'**
  String get permDifferentScope;

  /// No description provided for @permStateOnOwnerOnly.
  ///
  /// In en, this message translates to:
  /// **'On · owner only'**
  String get permStateOnOwnerOnly;

  /// No description provided for @idVerificationTitle.
  ///
  /// In en, this message translates to:
  /// **'ID verification'**
  String get idVerificationTitle;

  /// No description provided for @idVerificationNone.
  ///
  /// In en, this message translates to:
  /// **'Not submitted'**
  String get idVerificationNone;

  /// No description provided for @idVerificationNoneSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Take a photo of your ID and send it'**
  String get idVerificationNoneSubtitle;

  /// No description provided for @idVerificationPending.
  ///
  /// In en, this message translates to:
  /// **'Under review'**
  String get idVerificationPending;

  /// No description provided for @idVerificationPendingSubtitle.
  ///
  /// In en, this message translates to:
  /// **'We\'re reviewing your request'**
  String get idVerificationPendingSubtitle;

  /// No description provided for @idVerificationVerified.
  ///
  /// In en, this message translates to:
  /// **'Verified'**
  String get idVerificationVerified;

  /// No description provided for @idVerificationVerifiedSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Your account is verified'**
  String get idVerificationVerifiedSubtitle;

  /// No description provided for @idVerificationRejected.
  ///
  /// In en, this message translates to:
  /// **'Rejected'**
  String get idVerificationRejected;

  /// No description provided for @idVerificationRejectedReason.
  ///
  /// In en, this message translates to:
  /// **'Rejected: {reason}'**
  String idVerificationRejectedReason(String reason);

  /// No description provided for @idVerificationSheetIntro.
  ///
  /// In en, this message translates to:
  /// **'Take a photo of your national ID and your account gets verified'**
  String get idVerificationSheetIntro;

  /// No description provided for @idVerificationPickPhoto.
  ///
  /// In en, this message translates to:
  /// **'Photograph the ID'**
  String get idVerificationPickPhoto;

  /// No description provided for @idVerificationRetakePhoto.
  ///
  /// In en, this message translates to:
  /// **'Retake the photo'**
  String get idVerificationRetakePhoto;

  /// No description provided for @idVerificationPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Only the admin team can see the photo'**
  String get idVerificationPrivacy;

  /// No description provided for @idVerificationSubmit.
  ///
  /// In en, this message translates to:
  /// **'Send request'**
  String get idVerificationSubmit;

  /// No description provided for @idVerificationSuccessTitle.
  ///
  /// In en, this message translates to:
  /// **'Request received'**
  String get idVerificationSuccessTitle;

  /// No description provided for @idVerificationSuccessBody.
  ///
  /// In en, this message translates to:
  /// **'We\'ll review the photo and get back to you soon'**
  String get idVerificationSuccessBody;

  /// No description provided for @idVerificationAlreadyPending.
  ///
  /// In en, this message translates to:
  /// **'You already have a request under review'**
  String get idVerificationAlreadyPending;

  /// No description provided for @idVerificationAlreadyVerified.
  ///
  /// In en, this message translates to:
  /// **'Your account is already verified'**
  String get idVerificationAlreadyVerified;

  /// No description provided for @idVerificationSubmitFailed.
  ///
  /// In en, this message translates to:
  /// **'The request didn\'t go through. Try again'**
  String get idVerificationSubmitFailed;

  /// No description provided for @idVerificationUnsupportedType.
  ///
  /// In en, this message translates to:
  /// **'This file type isn\'t supported. Choose a photo'**
  String get idVerificationUnsupportedType;

  /// No description provided for @idVerificationTooLarge.
  ///
  /// In en, this message translates to:
  /// **'The file is too big. It must be 10 MB or less'**
  String get idVerificationTooLarge;

  /// No description provided for @workRequestsTabApplications.
  ///
  /// In en, this message translates to:
  /// **'Applications'**
  String get workRequestsTabApplications;

  /// No description provided for @workRequestsTabIdVerifications.
  ///
  /// In en, this message translates to:
  /// **'ID verification'**
  String get workRequestsTabIdVerifications;

  /// No description provided for @idVerificationsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No verification requests here'**
  String get idVerificationsEmpty;

  /// No description provided for @idVerificationRejectReasonHint.
  ///
  /// In en, this message translates to:
  /// **'Write the rejection reason here'**
  String get idVerificationRejectReasonHint;

  /// No description provided for @idVerificationReasonShownToCustomer.
  ///
  /// In en, this message translates to:
  /// **'The customer will see this reason'**
  String get idVerificationReasonShownToCustomer;

  /// Shown to a captain whose account is suspended or deactivated when a delivery-lifecycle RPC returns driver_not_operational.
  ///
  /// In en, this message translates to:
  /// **'Your account cannot make deliveries right now. Contact support.'**
  String get driverNotOperational;

  /// Admin web roles and permissions page / extra roles card.
  ///
  /// In en, this message translates to:
  /// **'Roles and permissions'**
  String get rolesMatrixTitle;

  /// Admin web roles and permissions page / extra roles card.
  ///
  /// In en, this message translates to:
  /// **'The owner holds every permission. Other admins hold the default set for their own level inside their own region and branch, plus whatever the owner or their supervisor grants. The defaults differ by level: a village admin gets orders in his village, a center or governorate admin the operating set, so the default column is the one for your own level. An owner denial removes a permission even when the default would give it, and a grant does not clear a denial. The server enforces all of this; this page only shows it.'**
  String get rolesMatrixIntro;

  /// Admin web roles and permissions page / extra roles card.
  ///
  /// In en, this message translates to:
  /// **'Permission'**
  String get rolesMatrixColPermission;

  /// Admin web roles and permissions page / extra roles card.
  ///
  /// In en, this message translates to:
  /// **'Owner'**
  String get rolesMatrixColOwner;

  /// Admin web roles and permissions page / extra roles card.
  ///
  /// In en, this message translates to:
  /// **'Default for your level'**
  String get rolesMatrixColAdmin;

  /// Admin web roles and permissions page / extra roles card.
  ///
  /// In en, this message translates to:
  /// **'Who can grant it'**
  String get rolesMatrixColGrant;

  /// No description provided for @rolesMatrixColYouHold.
  ///
  /// In en, this message translates to:
  /// **'You hold'**
  String get rolesMatrixColYouHold;

  /// No description provided for @rolesMatrixYouHoldYes.
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get rolesMatrixYouHoldYes;

  /// No description provided for @rolesMatrixYouHoldNo.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get rolesMatrixYouHoldNo;

  /// Shown on the roles matrix when get_admin_permissions fails for the reader; the table still renders without the You hold column, and this offers a retry.
  ///
  /// In en, this message translates to:
  /// **'Your own permissions could not be read, so the column showing what you hold is hidden.'**
  String get rolesMatrixYouHoldFailed;

  /// Shown when the member drawer moved to another admin while a grant or revoke dialog was open; the write is abandoned rather than landing on the wrong member.
  ///
  /// In en, this message translates to:
  /// **'The member changed while this was open, so nothing was changed. Open it again for the member you meant.'**
  String get permissionReachMemberChanged;

  /// Confirmation before replacing an all-Egypt grant with a region-scoped one; the revoke clears every row of the code (610 L9), so the act is a replacement, not an addition.
  ///
  /// In en, this message translates to:
  /// **'This permission currently applies everywhere. Adding a region replaces that: the admin keeps it in that region only, not everywhere.'**
  String get permissionReachReplaceEverywhere;

  /// The compensation succeeded after a failed replacement; the admin still holds what they held before.
  ///
  /// In en, this message translates to:
  /// **'The region grant failed, so the everywhere grant was put back. Nothing changed.'**
  String get permissionReachReplaceFailedRestored;

  /// The compensation also failed: the admin holds nothing for that code and the owner has to act.
  ///
  /// In en, this message translates to:
  /// **'The region grant failed and the everywhere grant could not be put back. This admin has lost the permission; give it again.'**
  String get permissionReachReplaceFailedLost;

  /// Shown when the grant rows moved between the confirmation being built and the revoke being committed; the write is refused rather than deleting rows the owner never saw.
  ///
  /// In en, this message translates to:
  /// **'These grants changed while you were confirming, so nothing was removed. Check the list and confirm again.'**
  String get permissionReachChanged;

  /// Admin web roles and permissions page / extra roles card.
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get rolesMatrixYes;

  /// Admin web roles and permissions page / extra roles card.
  ///
  /// In en, this message translates to:
  /// **'Only if granted'**
  String get rolesMatrixIfGranted;

  /// Admin web roles and permissions page / extra roles card.
  ///
  /// In en, this message translates to:
  /// **'Owner only'**
  String get rolesMatrixOwnerOnly;

  /// Admin web roles and permissions page / extra roles card.
  ///
  /// In en, this message translates to:
  /// **'Owner or supervisor'**
  String get rolesMatrixOwnerOrSupervisor;

  /// Admin web roles and permissions page / extra roles card.
  ///
  /// In en, this message translates to:
  /// **'Could not load the permissions table. Try again.'**
  String get rolesMatrixLoadFailed;

  /// Admin web roles and permissions page / extra roles card.
  ///
  /// In en, this message translates to:
  /// **'Extra app roles'**
  String get extraRolesTitle;

  /// Admin web roles and permissions page / extra roles card.
  ///
  /// In en, this message translates to:
  /// **'Merchant'**
  String get extraRoleMerchant;

  /// Admin web roles and permissions page / extra roles card.
  ///
  /// In en, this message translates to:
  /// **'Driver'**
  String get extraRoleDriver;

  /// Admin web roles and permissions page / extra roles card.
  ///
  /// In en, this message translates to:
  /// **'Delivery captain'**
  String get extraRoleDelivery;

  /// Admin web roles and permissions page / extra roles card.
  ///
  /// In en, this message translates to:
  /// **'Merchant (services)'**
  String get extraRoleProvider;

  /// Admin web roles and permissions page / extra roles card.
  ///
  /// In en, this message translates to:
  /// **'Remove this role?'**
  String get extraRoleRemoveTitle;

  /// Admin web roles and permissions page / extra roles card.
  ///
  /// In en, this message translates to:
  /// **'The member will no longer be able to switch to this app.'**
  String get extraRoleRemoveBody;

  /// Admin web roles and permissions page / extra roles card.
  ///
  /// In en, this message translates to:
  /// **'Role added'**
  String get extraRoleAdded;

  /// Admin web roles and permissions page / extra roles card.
  ///
  /// In en, this message translates to:
  /// **'Role removed'**
  String get extraRoleRemoved;

  /// Confirm button when removing an extra app role.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get extraRoleRemoveConfirm;

  /// Shown when creating or promoting an admin is refused because ADMIN_CREATE was not granted (649).
  ///
  /// In en, this message translates to:
  /// **'You need the owner to give you the permission to create admins first.'**
  String get permAdminCreateNotGranted;

  /// No description provided for @capEditorOpen.
  ///
  /// In en, this message translates to:
  /// **'Roles and capabilities'**
  String get capEditorOpen;

  /// No description provided for @capEditorTitle.
  ///
  /// In en, this message translates to:
  /// **'Roles and capabilities'**
  String get capEditorTitle;

  /// No description provided for @capEditorRolesTitle.
  ///
  /// In en, this message translates to:
  /// **'Roles'**
  String get capEditorRolesTitle;

  /// No description provided for @capEditorCapsTitle.
  ///
  /// In en, this message translates to:
  /// **'Capabilities'**
  String get capEditorCapsTitle;

  /// No description provided for @capEditorDefaultNote.
  ///
  /// In en, this message translates to:
  /// **'Capabilities that come with the admin role by default are shown as on and can\'t be switched off here.'**
  String get capEditorDefaultNote;

  /// No description provided for @capEditorNotAdmin.
  ///
  /// In en, this message translates to:
  /// **'This member is not an admin yet. Make them an admin first, then grant capabilities.'**
  String get capEditorNotAdmin;

  /// No description provided for @capEditorNoAccess.
  ///
  /// In en, this message translates to:
  /// **'You can\'t view this member\'s capabilities.'**
  String get capEditorNoAccess;

  /// No description provided for @capEditorLoadFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load capabilities'**
  String get capEditorLoadFailedTitle;

  /// No description provided for @capEditorLoadFailedBody.
  ///
  /// In en, this message translates to:
  /// **'Check your connection and try again.'**
  String get capEditorLoadFailedBody;

  /// No description provided for @capEditorScopeArea.
  ///
  /// In en, this message translates to:
  /// **'Changes apply to: {area}'**
  String capEditorScopeArea(String area);

  /// No description provided for @capEditorScopeAll.
  ///
  /// In en, this message translates to:
  /// **'Changes apply everywhere'**
  String get capEditorScopeAll;

  /// No description provided for @capEditorSave.
  ///
  /// In en, this message translates to:
  /// **'Save changes ({count})'**
  String capEditorSave(int count);

  /// No description provided for @capEditorSaveNone.
  ///
  /// In en, this message translates to:
  /// **'No changes'**
  String get capEditorSaveNone;

  /// No description provided for @capEditorDiscard.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get capEditorDiscard;

  /// No description provided for @capEditorSaved.
  ///
  /// In en, this message translates to:
  /// **'Capabilities updated'**
  String get capEditorSaved;

  /// No description provided for @capEditorPartial.
  ///
  /// In en, this message translates to:
  /// **'{failed} of {total} changes were refused. The rest were saved.'**
  String capEditorPartial(int failed, int total);

  /// No description provided for @capEditorPending.
  ///
  /// In en, this message translates to:
  /// **'{count} unsaved'**
  String capEditorPending(int count);

  /// No description provided for @capEditorLeaveTitle.
  ///
  /// In en, this message translates to:
  /// **'Leave without saving?'**
  String get capEditorLeaveTitle;

  /// No description provided for @capEditorLeaveBody.
  ///
  /// In en, this message translates to:
  /// **'Your unsaved changes will be lost.'**
  String get capEditorLeaveBody;

  /// No description provided for @capEditorLeaveYes.
  ///
  /// In en, this message translates to:
  /// **'Leave'**
  String get capEditorLeaveYes;

  /// No description provided for @capEditorStateDefault.
  ///
  /// In en, this message translates to:
  /// **'On by default'**
  String get capEditorStateDefault;

  /// No description provided for @storeShareTitle.
  ///
  /// In en, this message translates to:
  /// **'Share the store'**
  String get storeShareTitle;

  /// No description provided for @storeShareScan.
  ///
  /// In en, this message translates to:
  /// **'Scan the code to open the store in Delwaqty'**
  String get storeShareScan;

  /// No description provided for @storeShareCopyLink.
  ///
  /// In en, this message translates to:
  /// **'Copy link'**
  String get storeShareCopyLink;

  /// No description provided for @storeShareCopied.
  ///
  /// In en, this message translates to:
  /// **'Link copied'**
  String get storeShareCopied;

  /// No description provided for @acceptDeliveries.
  ///
  /// In en, this message translates to:
  /// **'Accept deliveries'**
  String get acceptDeliveries;

  /// No description provided for @acceptingDeliveries.
  ///
  /// In en, this message translates to:
  /// **'You accept new deliveries'**
  String get acceptingDeliveries;

  /// No description provided for @notAcceptingDeliveries.
  ///
  /// In en, this message translates to:
  /// **'You don\'t accept new deliveries'**
  String get notAcceptingDeliveries;

  /// No description provided for @driverApplicationTitle.
  ///
  /// In en, this message translates to:
  /// **'Driver application'**
  String get driverApplicationTitle;

  /// No description provided for @plateOnRegistration.
  ///
  /// In en, this message translates to:
  /// **'Plate on the registration'**
  String get plateOnRegistration;

  /// No description provided for @plateOnProfile.
  ///
  /// In en, this message translates to:
  /// **'Plate on the profile'**
  String get plateOnProfile;

  /// No description provided for @plateMismatch.
  ///
  /// In en, this message translates to:
  /// **'The plate on the profile does not match the registration photo'**
  String get plateMismatch;

  /// No description provided for @duplicateIdentityBanner.
  ///
  /// In en, this message translates to:
  /// **'Possible duplicate captain'**
  String get duplicateIdentityBanner;

  /// No description provided for @duplicatePhoneMatches.
  ///
  /// In en, this message translates to:
  /// **'Another captain has the same phone number'**
  String get duplicatePhoneMatches;

  /// No description provided for @duplicateNationalIdMatches.
  ///
  /// In en, this message translates to:
  /// **'Another captain has the same national ID'**
  String get duplicateNationalIdMatches;

  /// No description provided for @identityReviewTitle.
  ///
  /// In en, this message translates to:
  /// **'Review identity'**
  String get identityReviewTitle;

  /// No description provided for @nationalIdHint.
  ///
  /// In en, this message translates to:
  /// **'14 digits, typed from the photo'**
  String get nationalIdHint;

  /// No description provided for @nationalIdInvalid.
  ///
  /// In en, this message translates to:
  /// **'The national ID must be 14 digits'**
  String get nationalIdInvalid;

  /// No description provided for @nationalIdRequired.
  ///
  /// In en, this message translates to:
  /// **'Record the national ID number before approving'**
  String get nationalIdRequired;

  /// No description provided for @identityDocumentMissing.
  ///
  /// In en, this message translates to:
  /// **'No identity document on file'**
  String get identityDocumentMissing;

  /// No description provided for @duplicateNationalId.
  ///
  /// In en, this message translates to:
  /// **'This national ID already belongs to another captain'**
  String get duplicateNationalId;

  /// No description provided for @duplicateIdentity.
  ///
  /// In en, this message translates to:
  /// **'Another captain already has this phone or national ID'**
  String get duplicateIdentity;

  /// No description provided for @identityOnFile.
  ///
  /// In en, this message translates to:
  /// **'Identity document'**
  String get identityOnFile;

  /// No description provided for @identityGraceUntil.
  ///
  /// In en, this message translates to:
  /// **'Identity grace until'**
  String get identityGraceUntil;

  /// No description provided for @identitySuspended.
  ///
  /// In en, this message translates to:
  /// **'New offers are stopped until the identity is approved'**
  String get identitySuspended;

  /// No description provided for @backgroundCheckTitle.
  ///
  /// In en, this message translates to:
  /// **'Background check'**
  String get backgroundCheckTitle;

  /// No description provided for @backgroundCheckNotChecked.
  ///
  /// In en, this message translates to:
  /// **'Not checked'**
  String get backgroundCheckNotChecked;

  /// No description provided for @backgroundCheckInProgress.
  ///
  /// In en, this message translates to:
  /// **'In progress'**
  String get backgroundCheckInProgress;

  /// No description provided for @backgroundCheckClean.
  ///
  /// In en, this message translates to:
  /// **'Checked - clear'**
  String get backgroundCheckClean;

  /// No description provided for @backgroundCheckNotClean.
  ///
  /// In en, this message translates to:
  /// **'Checked - not clear'**
  String get backgroundCheckNotClean;

  /// No description provided for @backgroundCheckRecord.
  ///
  /// In en, this message translates to:
  /// **'Record background check'**
  String get backgroundCheckRecord;

  /// No description provided for @backgroundCheckStatus.
  ///
  /// In en, this message translates to:
  /// **'Result'**
  String get backgroundCheckStatus;

  /// No description provided for @backgroundCheckNote.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get backgroundCheckNote;

  /// No description provided for @backgroundNoteMissing.
  ///
  /// In en, this message translates to:
  /// **'A note is required for a background check'**
  String get backgroundNoteMissing;

  /// No description provided for @rejectReasonMissing.
  ///
  /// In en, this message translates to:
  /// **'A reason is required to reject'**
  String get rejectReasonMissing;

  /// No description provided for @insuranceExpires.
  ///
  /// In en, this message translates to:
  /// **'Expires'**
  String get insuranceExpires;

  /// No description provided for @insuranceExpired.
  ///
  /// In en, this message translates to:
  /// **'Insurance expired'**
  String get insuranceExpired;

  /// No description provided for @readyToApproveHint.
  ///
  /// In en, this message translates to:
  /// **'The application is missing required documents'**
  String get readyToApproveHint;

  /// No description provided for @activeVehicleRequired.
  ///
  /// In en, this message translates to:
  /// **'An active vehicle is required'**
  String get activeVehicleRequired;

  /// No description provided for @driverNotFound.
  ///
  /// In en, this message translates to:
  /// **'Captain not found'**
  String get driverNotFound;

  /// No description provided for @noPermission.
  ///
  /// In en, this message translates to:
  /// **'You do not have permission for this'**
  String get noPermission;

  /// No description provided for @backgroundStatusInvalid.
  ///
  /// In en, this message translates to:
  /// **'Pick a valid background check result'**
  String get backgroundStatusInvalid;

  /// No description provided for @notRecorded.
  ///
  /// In en, this message translates to:
  /// **'Not recorded'**
  String get notRecorded;

  /// No description provided for @rereviewRequired.
  ///
  /// In en, this message translates to:
  /// **'Needs re-review'**
  String get rereviewRequired;

  /// No description provided for @expiryRequired.
  ///
  /// In en, this message translates to:
  /// **'Set the document expiry before approving'**
  String get expiryRequired;

  /// No description provided for @plateShared.
  ///
  /// In en, this message translates to:
  /// **'This plate is also on another captain\'s vehicle'**
  String get plateShared;

  /// No description provided for @documentExpiryMissing.
  ///
  /// In en, this message translates to:
  /// **'No expiry set'**
  String get documentExpiryMissing;

  /// No description provided for @offersOnHold.
  ///
  /// In en, this message translates to:
  /// **'Add a phone number or renew your document to turn offers back on'**
  String get offersOnHold;

  /// No description provided for @addPhoneNumber.
  ///
  /// In en, this message translates to:
  /// **'Add phone number'**
  String get addPhoneNumber;

  /// No description provided for @renewDocument.
  ///
  /// In en, this message translates to:
  /// **'Renew document'**
  String get renewDocument;

  /// No description provided for @setExpiryDate.
  ///
  /// In en, this message translates to:
  /// **'Set expiry'**
  String get setExpiryDate;

  /// No description provided for @missingDocuments.
  ///
  /// In en, this message translates to:
  /// **'Missing documents'**
  String get missingDocuments;

  /// No description provided for @homeMoreCategories.
  ///
  /// In en, this message translates to:
  /// **'+{count}'**
  String homeMoreCategories(int count);

  /// No description provided for @customerRefusedAction.
  ///
  /// In en, this message translates to:
  /// **'Customer refused the delivery'**
  String get customerRefusedAction;

  /// No description provided for @customerRefusedTitle.
  ///
  /// In en, this message translates to:
  /// **'Customer refused the delivery'**
  String get customerRefusedTitle;

  /// No description provided for @customerRefusedBody.
  ///
  /// In en, this message translates to:
  /// **'The customer will not take the order. The delivery fee stays with them, the rest is refunded, and the platform pays you the delivery fee.'**
  String get customerRefusedBody;

  /// No description provided for @customerRefusedNoteHint.
  ///
  /// In en, this message translates to:
  /// **'Note (optional, up to 300 characters)'**
  String get customerRefusedNoteHint;

  /// No description provided for @customerRefusedRecorded.
  ///
  /// In en, this message translates to:
  /// **'Recorded. The delivery fee is counted for you and the platform pays it.'**
  String get customerRefusedRecorded;

  /// No description provided for @customerRefusedAlready.
  ///
  /// In en, this message translates to:
  /// **'This refusal was already reported. Nothing else was done.'**
  String get customerRefusedAlready;

  /// No description provided for @customerRefusedFeeHeld.
  ///
  /// In en, this message translates to:
  /// **'Reported. Your delivery fee is held pending a decision, so it is not counted for you yet.'**
  String get customerRefusedFeeHeld;

  /// No description provided for @customerRefusedDeliveryProven.
  ///
  /// In en, this message translates to:
  /// **'The customer scanned the delivery code, so the order counts as delivered. A refusal cannot be reported.'**
  String get customerRefusedDeliveryProven;

  /// No description provided for @customerRefusedFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not record the refusal. Try again.'**
  String get customerRefusedFailed;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Insurance is stopped right now.'**
  String get insInsuranceIsStoppedRightNow;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'The amount is not valid.'**
  String get insTheAmountIsNotValid;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Add the transfer screenshot first.'**
  String get insAddTheTransferScreenshotFirst;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'The transfer image was not accepted. Upload it again.'**
  String get insTheTransferImageWasNot;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'The amount is below the minimum insurance.'**
  String get insTheAmountIsBelowThe;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'You have too many top-up requests still under review. Wait until they finish.'**
  String get insYouHaveTooManyTop;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'There is no free balance to settle.'**
  String get insThereIsNoFreeBalance;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'You already have a settlement request under review.'**
  String get insYouAlreadyHaveASettlement;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Enter the account number the money should go to.'**
  String get insEnterTheAccountNumberThe;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'The time you picked has already passed.'**
  String get insTheTimeYouPickedHas;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'The half hour for editing is over.'**
  String get insTheHalfHourForEditing;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'This order has no captain yet.'**
  String get insThisOrderHasNoCaptain;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'This order is inside a batch. Accept it from the batch screen.'**
  String get insThisOrderIsInsideA;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'This account is not a merchant.'**
  String get insNotAMerchant;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'This account is not a captain.'**
  String get insNotACaptain;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'The order changed. Refresh the screen.'**
  String get insTheOrderChangedRefreshThe;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Try again.'**
  String get insSomethingWentWrongTryAgain;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Captain'**
  String get insCaptain;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Merchant'**
  String get insMerchant;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get insCancel;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get insConfirm;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Insurance management'**
  String get insInsuranceManagement;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get insTryAgain;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Insurance is on'**
  String get insInsuranceIsOn;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Insurance is stopped (balances can still be withdrawn through settlement)'**
  String get insStoppedBalancesStillOut;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Captains\' money: {p1} EGP · Merchants\' money: {p2} EGP'**
  String insCaptainsMoneyEgpMerchantsMoney(String p1, String p2);

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Top-up requests'**
  String get insTopUpRequests;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Only the owner can approve top-ups.'**
  String get insOnlyTheOwnerCanApprove;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'{p1}: {p2} · {p3} EGP'**
  String insPartyLine(String p1, String p2, String p3);

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Reference number: {p1}'**
  String insReferenceNumber(String p1);

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Top-up approved.'**
  String get insTopUpApproved;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Reject top-up'**
  String get insRejectTopUp;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Reason'**
  String get insReason;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Top-up rejected.'**
  String get insTopUpRejected;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Settlement requests'**
  String get insSettlementRequests;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Account: {p1}\nRequested time: {p2}'**
  String insAccountRequestedTime(String p1, String p2);

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Approve settlement'**
  String get insApproveSettlement;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Transfer time (for example: today after the afternoon prayer)'**
  String get insTransferTimeForExampleToday;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Settlement approved.'**
  String get insSettlementApproved;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Postpone settlement'**
  String get insPostponeSettlement;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Reason for postponing'**
  String get insReasonForPostponing;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Settlement postponed.'**
  String get insSettlementPostponed;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Transfers waiting'**
  String get insTransfersWaiting;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Account: {p1}\nPromised time: {p2}'**
  String insAccountPromisedTime(String p1, String p2);

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Transfer recorded.'**
  String get insTransferRecorded;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Reject transfer'**
  String get insRejectTransfer;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Transfer rejected.'**
  String get insTransferRejected;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Orders without full cover (14 days)'**
  String get insOrdersWithoutFullCover14;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'{p1} orders · short by {p2} EGP'**
  String insOrdersShortByEgp(String p1, String p2);

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Captain insurance'**
  String get insCaptainInsurance;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Shop insurance'**
  String get insShopInsurance;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Insurance'**
  String get insInsurance;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Balance {p1} EGP'**
  String insBalanceEgp(String p1);

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Stopped. Your balance is {p1} EGP and you can withdraw it'**
  String insStoppedYourBalanceIsEgp(String p1);

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'{p1} EGP'**
  String insMoneyEgp(String p1);

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Top-up'**
  String get insTopUp;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Withdrawal'**
  String get insWithdrawal;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Held for an order'**
  String get insHeldForAnOrder;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Hold released'**
  String get insHoldReleased;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Guarantee paid to the merchant'**
  String get insGuaranteePaidToTheMerchant;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Refund to a customer'**
  String get insRefundToACustomer;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Settlement'**
  String get insSettlement;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Under review'**
  String get insUnderReview;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Approved'**
  String get insApproved;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Rejected'**
  String get insRejected;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Transferred'**
  String get insTransferred;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Postponed'**
  String get insPostponed;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Enter a valid amount.'**
  String get insEnterAValidAmount;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Attach the transfer image first.'**
  String get insAttachTheTransferImageFirst;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'The top-up request was sent. After review the balance goes up.'**
  String get insTheTopUpRequestWas;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Settlement request'**
  String get insSettlementRequestTitle;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Amount: {p1}'**
  String insAmountLine(String p1);

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Account number for the transfer'**
  String get insAccountNumberForTheTransfer;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Now'**
  String get insNow;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Tomorrow'**
  String get insTomorrow;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Another day'**
  String get insAnotherDay;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get insContinue;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Confirm the number'**
  String get insConfirmTheNumber;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'The money will be sent to exactly this number:\n{p1}\nIs it correct?'**
  String insTheMoneyWillBeSent(String p1);

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Final confirmation'**
  String get insFinalConfirmation;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'You are asking to settle {p1}. After the transfer you have a grace period to top up again, otherwise the account stops.'**
  String insYouAreAskingToSettle(String p1);

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'The settlement request was sent. You can edit the number within half an hour.'**
  String get insTheSettlementRequestWasSent;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get insNo;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get insYes;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Edit account number'**
  String get insEditAccountNumber;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get insSave;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'The number was updated.'**
  String get insTheNumberWasUpdated;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'This service is not available right now.'**
  String get insThisServiceIsNotAvailable;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Insurance is stopped right now. Your money is safe and you can request a settlement to withdraw it. There is no top-up or new cover until it runs again.'**
  String get insStoppedBanner;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Insurance balance'**
  String get insInsuranceBalance;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Held for active orders: {p1}'**
  String insHeldForActiveOrders(String p1);

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Free for new orders: {p1}'**
  String insFreeForNewOrders(String p1);

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Minimum: {p1}'**
  String insMinimum(String p1);

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Your balance is below the minimum. Top up to take cash orders.'**
  String get insBelowMinimumCaptain;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Your balance is below the minimum. Top up to keep insurance running.'**
  String get insBelowMinimumMerchant;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'After the last settlement the top-up grace period passed. Top up to the minimum.'**
  String get insAfterTheLastSettlementThe;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Top up insurance'**
  String get insTopUpInsurance;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'InstaPay'**
  String get insInstapay;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Vodafone Cash'**
  String get insVodafoneCash;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Send the amount to one of these accounts and upload the transfer screenshot. The balance goes up after the owner reviews it.'**
  String get insSendTheAmountToOne;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Amount (EGP)'**
  String get insAmountEgp;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Reference number (optional)'**
  String get insReferenceNumberOptional;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Add the transfer screenshot'**
  String get insAddTheTransferScreenshot;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Screenshot added: {p1}'**
  String insScreenshotAdded(String p1);

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Send the top-up request'**
  String get insSendTheTopUpRequest;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Withdraw balance'**
  String get insWithdrawBalance;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'You can request a settlement of your free balance. The owner reviews it and sets the transfer time.'**
  String get insYouCanRequestASettlement;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Request a settlement'**
  String get insRequestASettlement;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Settlement request {p1}'**
  String insSettlementRequestAmount(String p1);

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Edit the number'**
  String get insEditTheNumber;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Transfers'**
  String get insTransfers;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Orders delivered to you without full cover'**
  String get insOrdersDeliveredToYouWithout;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Short by {p1}'**
  String insShortBy(String p1);

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'From {p1} · {p2}'**
  String insFromGoodsValue(String p1, String p2);

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Activity'**
  String get insActivity;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'No activity yet.'**
  String get insNoActivityYet;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Accepted. The shortfall is on you if the captain delivers less.'**
  String get insAcceptedTheShortfallIsOn;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'The captain\'s insurance does not cover the whole order'**
  String get insCaptainCoverIncomplete;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Covers {p1} of {p2} EGP. Short by {p3} EGP.'**
  String insCoverLine(String p1, String p2, String p3);

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'You accepted this difference.'**
  String get insYouAcceptedThisDifference;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Accept and carry the difference'**
  String get insAcceptAndCarryTheDifference;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Turn on {p1}?'**
  String pswitchTurnOnQuestion(String p1);

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Stop {p1}?'**
  String pswitchStopQuestion(String p1);

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Reason (required)'**
  String get pswitchReasonRequired;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Turn on'**
  String get pswitchTurnOnAction;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get pswitchStopAction;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'{p1} captains hold {p2} EGP'**
  String pswitchCaptainsHoldEgp(String p1, String p2);

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'{p1} merchants hold {p2} EGP'**
  String pswitchMerchantsHoldEgp(String p1, String p2);

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'People still hold money inside this service'**
  String get pswitchPeopleStillHoldMoneyInside;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'{p1}\n\nIf you stop it: their wallet disappears from their app and there is no top-up or new cover. Their money is not touched, and each of them can still open their wallet, request a settlement and withdraw their balance.\n\nContinue stopping it?'**
  String pswitchIfYouStopItTheir(String p1);

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'No, keep it running'**
  String get pswitchNoKeepItRunning;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Stop {p1}'**
  String pswitchStopNamed(String p1);

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'{p1} turned on'**
  String pswitchTurnedOnDone(String p1);

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'{p1} stopped'**
  String pswitchStoppedDone(String p1);

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Nothing changed. Try again.'**
  String get pswitchNothingChangedTryAgain;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Last change: {p1}, {p2}'**
  String pswitchLastChange(String p1, String p2);

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Platform switches'**
  String get pswitchPlatformSwitches;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get pswitchRefresh;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Could not load the switches'**
  String get pswitchCouldNotLoadTheSwitches;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get pswitchOn;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Stopped'**
  String get pswitchStopped;

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'When on: {p1}'**
  String pswitchWhenOn(String p1);

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'When stopped: {p1}'**
  String pswitchWhenStopped(String p1);

  /// Insurance wallets and platform switches
  ///
  /// In en, this message translates to:
  /// **'Money held right now: {p1} EGP in {p2} accounts'**
  String pswitchMoneyHeldRightNowEgp(String p1, String p2);

  /// No description provided for @denialCardTitle.
  ///
  /// In en, this message translates to:
  /// **'Denied permissions'**
  String get denialCardTitle;

  /// No description provided for @denialCardEmpty.
  ///
  /// In en, this message translates to:
  /// **'No permission is denied to this admin.'**
  String get denialCardEmpty;

  /// No description provided for @denialDeny.
  ///
  /// In en, this message translates to:
  /// **'Deny a permission'**
  String get denialDeny;

  /// No description provided for @denialDenyTitle.
  ///
  /// In en, this message translates to:
  /// **'Deny a permission'**
  String get denialDenyTitle;

  /// No description provided for @denialDenied.
  ///
  /// In en, this message translates to:
  /// **'Permission denied.'**
  String get denialDenied;

  /// No description provided for @denialLift.
  ///
  /// In en, this message translates to:
  /// **'Lift'**
  String get denialLift;

  /// No description provided for @denialLiftTitle.
  ///
  /// In en, this message translates to:
  /// **'Lift a denial'**
  String get denialLiftTitle;

  /// No description provided for @denialLiftBody.
  ///
  /// In en, this message translates to:
  /// **'The denial of {permission} for this admin will be lifted. Continue?'**
  String denialLiftBody(String permission);

  /// No description provided for @denialLifted.
  ///
  /// In en, this message translates to:
  /// **'Denial lifted.'**
  String get denialLifted;

  /// No description provided for @denialReasonLabel.
  ///
  /// In en, this message translates to:
  /// **'Reason'**
  String get denialReasonLabel;

  /// No description provided for @denialReasonHelper.
  ///
  /// In en, this message translates to:
  /// **'Write why, so the decision can be understood later'**
  String get denialReasonHelper;

  /// No description provided for @denialPermissionLabel.
  ///
  /// In en, this message translates to:
  /// **'Permission'**
  String get denialPermissionLabel;

  /// No description provided for @denialReplaced.
  ///
  /// In en, this message translates to:
  /// **'A newer denial exists for the same permission. Review it and lift again.'**
  String get denialReplaced;

  /// No description provided for @denialNotIdentified.
  ///
  /// In en, this message translates to:
  /// **'The denial you are lifting is not identified. Open the screen again.'**
  String get denialNotIdentified;

  /// No description provided for @denialOwnerCannotBeDenied.
  ///
  /// In en, this message translates to:
  /// **'A permission cannot be denied to the owner.'**
  String get denialOwnerCannotBeDenied;

  /// No description provided for @denialUnknownPermission.
  ///
  /// In en, this message translates to:
  /// **'That permission does not exist.'**
  String get denialUnknownPermission;

  /// No description provided for @appointmentCardTitle.
  ///
  /// In en, this message translates to:
  /// **'Appointment rights'**
  String get appointmentCardTitle;

  /// No description provided for @appointmentCardEmpty.
  ///
  /// In en, this message translates to:
  /// **'This admin holds no appointment rights.'**
  String get appointmentCardEmpty;

  /// No description provided for @appointmentGrant.
  ///
  /// In en, this message translates to:
  /// **'Grant a right'**
  String get appointmentGrant;

  /// No description provided for @appointmentGrantTitle.
  ///
  /// In en, this message translates to:
  /// **'Grant an appointment right'**
  String get appointmentGrantTitle;

  /// No description provided for @appointmentGranted.
  ///
  /// In en, this message translates to:
  /// **'Right granted.'**
  String get appointmentGranted;

  /// No description provided for @appointmentRevokePathMissing.
  ///
  /// In en, this message translates to:
  /// **'This server cannot take an appointment right back yet, so granting one would be irreversible. Update the server first.'**
  String get appointmentRevokePathMissing;

  /// No description provided for @appointmentRevoke.
  ///
  /// In en, this message translates to:
  /// **'Revoke'**
  String get appointmentRevoke;

  /// No description provided for @appointmentRevokeTitle.
  ///
  /// In en, this message translates to:
  /// **'Revoke an appointment right'**
  String get appointmentRevokeTitle;

  /// No description provided for @appointmentRevokeBody.
  ///
  /// In en, this message translates to:
  /// **'The right to {permission} for {region} will be revoked from this admin. Continue?'**
  String appointmentRevokeBody(String permission, String region);

  /// No description provided for @appointmentRevoked.
  ///
  /// In en, this message translates to:
  /// **'Right revoked.'**
  String get appointmentRevoked;

  /// No description provided for @appointmentAllRegions.
  ///
  /// In en, this message translates to:
  /// **'Every region'**
  String get appointmentAllRegions;

  /// No description provided for @appointmentUnknownRegion.
  ///
  /// In en, this message translates to:
  /// **'Unknown region'**
  String get appointmentUnknownRegion;

  /// No description provided for @appointmentGrantChanged.
  ///
  /// In en, this message translates to:
  /// **'That grant was replaced since you opened it. The list has been refreshed; check it before revoking again.'**
  String get appointmentGrantChanged;

  /// No description provided for @ownerCheckFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not check whether this is the owner account.'**
  String get ownerCheckFailed;

  /// No description provided for @appointmentChooseRegion.
  ///
  /// In en, this message translates to:
  /// **'Choose a region'**
  String get appointmentChooseRegion;

  /// No description provided for @appointmentRightLabel.
  ///
  /// In en, this message translates to:
  /// **'Right'**
  String get appointmentRightLabel;

  /// No description provided for @appointmentNoSuchRight.
  ///
  /// In en, this message translates to:
  /// **'That right is already gone.'**
  String get appointmentNoSuchRight;

  /// No description provided for @posCustomersTitle.
  ///
  /// In en, this message translates to:
  /// **'Customers and debts'**
  String get posCustomersTitle;

  /// No description provided for @posCustomersEmpty.
  ///
  /// In en, this message translates to:
  /// **'No customers yet. Add the first one below.'**
  String get posCustomersEmpty;

  /// No description provided for @posCustomersSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search by name or phone'**
  String get posCustomersSearchHint;

  /// No description provided for @posCustomerNew.
  ///
  /// In en, this message translates to:
  /// **'New customer'**
  String get posCustomerNew;

  /// No description provided for @posCustomerSaved.
  ///
  /// In en, this message translates to:
  /// **'Customer saved'**
  String get posCustomerSaved;

  /// No description provided for @posCustomerOwes.
  ///
  /// In en, this message translates to:
  /// **'Owes'**
  String get posCustomerOwes;

  /// No description provided for @posCustomerTotalOutstanding.
  ///
  /// In en, this message translates to:
  /// **'Total outstanding'**
  String get posCustomerTotalOutstanding;

  /// No description provided for @posDebtLedgerTitle.
  ///
  /// In en, this message translates to:
  /// **'Account activity'**
  String get posDebtLedgerTitle;

  /// No description provided for @posDebtEmpty.
  ///
  /// In en, this message translates to:
  /// **'No activity on this account yet'**
  String get posDebtEmpty;

  /// No description provided for @posDebtCharge.
  ///
  /// In en, this message translates to:
  /// **'On credit'**
  String get posDebtCharge;

  /// No description provided for @posDebtPayment.
  ///
  /// In en, this message translates to:
  /// **'Payment'**
  String get posDebtPayment;

  /// No description provided for @posDebtReversal.
  ///
  /// In en, this message translates to:
  /// **'Reversal'**
  String get posDebtReversal;

  /// No description provided for @posCustomerErrorGeneric.
  ///
  /// In en, this message translates to:
  /// **'Could not load the customers. Try again.'**
  String get posCustomerErrorGeneric;

  /// No description provided for @posCustomerErrorSave.
  ///
  /// In en, this message translates to:
  /// **'Could not save the customer. Try again.'**
  String get posCustomerErrorSave;

  /// No description provided for @posCustomerErrorNoShop.
  ///
  /// In en, this message translates to:
  /// **'No shop is linked to your account.'**
  String get posCustomerErrorNoShop;

  /// No description provided for @posCustomerErrorForbidden.
  ///
  /// In en, this message translates to:
  /// **'The customers and debts screen is for the shop owner.'**
  String get posCustomerErrorForbidden;

  /// No description provided for @payoutErrorOverRequestLimit.
  ///
  /// In en, this message translates to:
  /// **'A payout request can be at most {amount}.'**
  String payoutErrorOverRequestLimit(String amount);

  /// No description provided for @payoutErrorOverDailyLimit.
  ///
  /// In en, this message translates to:
  /// **'Today\'s payouts would pass {limit}. You have {remaining} left today.'**
  String payoutErrorOverDailyLimit(String limit, String remaining);

  /// No description provided for @adminPayoutCapsLine.
  ///
  /// In en, this message translates to:
  /// **'Limit: {perRequest} per request, {perDay} per day.'**
  String adminPayoutCapsLine(String perRequest, String perDay);

  /// No description provided for @supplyReceiptsTotalLabel.
  ///
  /// In en, this message translates to:
  /// **'Total received'**
  String get supplyReceiptsTotalLabel;

  /// No description provided for @supplyReceiptsTotalNote.
  ///
  /// In en, this message translates to:
  /// **'Computed from the receipts at read time — not a stored balance'**
  String get supplyReceiptsTotalNote;

  /// No description provided for @supplyReceiptsRangeToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get supplyReceiptsRangeToday;

  /// No description provided for @supplyReceiptsRangeMonth.
  ///
  /// In en, this message translates to:
  /// **'This month'**
  String get supplyReceiptsRangeMonth;

  /// No description provided for @supplyReceiptsRangeAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get supplyReceiptsRangeAll;

  /// No description provided for @supplyReceiptsFresh.
  ///
  /// In en, this message translates to:
  /// **'Up to date'**
  String get supplyReceiptsFresh;

  /// No description provided for @supplyReceiptsStale.
  ///
  /// In en, this message translates to:
  /// **'Out of date'**
  String get supplyReceiptsStale;

  /// No description provided for @supplyReceiptsLastSync.
  ///
  /// In en, this message translates to:
  /// **'Last sync: {when}'**
  String supplyReceiptsLastSync(String when);

  /// No description provided for @supplyReceiptsSection.
  ///
  /// In en, this message translates to:
  /// **'Receipts'**
  String get supplyReceiptsSection;

  /// No description provided for @supplyReceiptsCount.
  ///
  /// In en, this message translates to:
  /// **'{count} receipts'**
  String supplyReceiptsCount(int count);

  /// No description provided for @supplyReceiptsEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No receipts in this period'**
  String get supplyReceiptsEmptyTitle;

  /// No description provided for @supplyReceiptsEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'No money received in this period yet. That does not mean there were no sales — only that no receipt has been recorded here yet.'**
  String get supplyReceiptsEmptyBody;

  /// No description provided for @supplyReceiptsOrderRef.
  ///
  /// In en, this message translates to:
  /// **'Order #{ref}'**
  String supplyReceiptsOrderRef(String ref);

  /// No description provided for @supplyReceiptsInvoiceRef.
  ///
  /// In en, this message translates to:
  /// **'Invoice #{ref}'**
  String supplyReceiptsInvoiceRef(String ref);

  /// No description provided for @supplyReceiptsNoReference.
  ///
  /// In en, this message translates to:
  /// **'No reference'**
  String get supplyReceiptsNoReference;

  /// No description provided for @supplyReceiptsReference.
  ///
  /// In en, this message translates to:
  /// **'Reference: {ref}'**
  String supplyReceiptsReference(String ref);

  /// No description provided for @supplyReceiptsWithCaptain.
  ///
  /// In en, this message translates to:
  /// **'Still with the captain'**
  String get supplyReceiptsWithCaptain;

  /// No description provided for @supplyReceiptsCaptainTotal.
  ///
  /// In en, this message translates to:
  /// **'Still with the captain'**
  String get supplyReceiptsCaptainTotal;

  /// No description provided for @supplyReceiptsWithCaptainNote.
  ///
  /// In en, this message translates to:
  /// **'Delivery fees not yet paid to the captain. Confirm once you pay them.'**
  String get supplyReceiptsWithCaptainNote;

  /// No description provided for @supplyReceiptsDriverHeading.
  ///
  /// In en, this message translates to:
  /// **'Delivery fees still due to you'**
  String get supplyReceiptsDriverHeading;

  /// No description provided for @supplyReceiptsDriverNote.
  ///
  /// In en, this message translates to:
  /// **'Delivery fees you have not been paid by the shop yet. Confirm once you receive them.'**
  String get supplyReceiptsDriverNote;

  /// No description provided for @supplyReceiptsMethodVodafoneCash.
  ///
  /// In en, this message translates to:
  /// **'Vodafone Cash'**
  String get supplyReceiptsMethodVodafoneCash;

  /// No description provided for @supplyReceiptsTotalMixed.
  ///
  /// In en, this message translates to:
  /// **'This period holds more than one currency, so there is no single total.'**
  String get supplyReceiptsTotalMixed;

  /// The card could not read the chosen period, so it shows no rows and no total for it. Must not read as 'nothing was paid'.
  ///
  /// In en, this message translates to:
  /// **'Could not read this period\'s receipts. That is not the same as none arriving.'**
  String get supplyReceiptsRangeFailed;

  /// A refresh of the range already on screen failed; the rows shown are the previous successful read.
  ///
  /// In en, this message translates to:
  /// **'The last refresh failed. What you see is the last successful read.'**
  String get supplyReceiptsRefreshFailed;

  /// Shown when a receipt amount or a non-empty receipt total is not available from the server.
  ///
  /// In en, this message translates to:
  /// **'Not specified'**
  String get supplyReceiptsAmountUnspecified;

  /// No description provided for @supplyReceiptsPayerCounter.
  ///
  /// In en, this message translates to:
  /// **'Cashier'**
  String get supplyReceiptsPayerCounter;

  /// No description provided for @supplyReceiptsCaptainName.
  ///
  /// In en, this message translates to:
  /// **'Captain {name}'**
  String supplyReceiptsCaptainName(String name);

  /// No description provided for @adminPayoutCapsUnknown.
  ///
  /// In en, this message translates to:
  /// **'The payout limit could not be read, so the limit on this approval is unknown.'**
  String get adminPayoutCapsUnknown;

  /// Shown when an admin approves a member whose verification is currently refused.
  ///
  /// In en, this message translates to:
  /// **'Reversal reason (required)'**
  String get reversalReasonRequired;

  /// Hint under the reversal reason field.
  ///
  /// In en, this message translates to:
  /// **'What changed since the refusal? This is recorded in the audit.'**
  String get reversalReasonHint;

  /// No description provided for @remittanceExtNoPendingRequest.
  ///
  /// In en, this message translates to:
  /// **'There is no pending extension request on this obligation. Showing the latest state.'**
  String get remittanceExtNoPendingRequest;

  /// No description provided for @remittanceExtOverdueRefusal.
  ///
  /// In en, this message translates to:
  /// **'The deadline has already passed, so an extension is no longer possible. Hand the cash to the shop as soon as possible.'**
  String get remittanceExtOverdueRefusal;

  /// No description provided for @remittanceExtAlreadyRequestedToday.
  ///
  /// In en, this message translates to:
  /// **'You already requested an extension today. One request per day.'**
  String get remittanceExtAlreadyRequestedToday;

  /// No description provided for @remittanceExtNotFound.
  ///
  /// In en, this message translates to:
  /// **'This obligation was not found or is not yours. Showing the latest state.'**
  String get remittanceExtNotFound;

  /// No description provided for @remittanceExtInvalidState.
  ///
  /// In en, this message translates to:
  /// **'This obligation is closed or already changed. Showing the latest state.'**
  String get remittanceExtInvalidState;

  /// No description provided for @remittanceExtNotMerchant.
  ///
  /// In en, this message translates to:
  /// **'Only the shop owner account can grant the extension.'**
  String get remittanceExtNotMerchant;

  /// No description provided for @remittanceExtNotDriver.
  ///
  /// In en, this message translates to:
  /// **'Only the captain account can request the extension.'**
  String get remittanceExtNotDriver;

  /// No description provided for @remittanceExtUnauthenticated.
  ///
  /// In en, this message translates to:
  /// **'Sign in again and retry.'**
  String get remittanceExtUnauthenticated;

  /// No description provided for @remittanceExtFailed.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong and the request was not carried out. Retry.'**
  String get remittanceExtFailed;

  /// No description provided for @remittanceDueOverdue.
  ///
  /// In en, this message translates to:
  /// **'Was due {due} and is overdue'**
  String remittanceDueOverdue(String due);

  /// No description provided for @remittanceDueBy.
  ///
  /// In en, this message translates to:
  /// **'Hand over by {due}'**
  String remittanceDueBy(String due);

  /// No description provided for @remittanceDueByMinutes.
  ///
  /// In en, this message translates to:
  /// **'Hand over by {due} · {minutes} minutes left'**
  String remittanceDueByMinutes(String due, int minutes);

  /// No description provided for @remittanceExtGrantConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Grant one more hour?'**
  String get remittanceExtGrantConfirmTitle;

  /// No description provided for @remittanceExtRequestConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Ask the shop for one more hour?'**
  String get remittanceExtRequestConfirmTitle;

  /// No description provided for @remittanceExtGrantConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'The captain gets one extra hour on the cash handover deadline. The new deadline will show here after you grant it.'**
  String get remittanceExtGrantConfirmBody;

  /// No description provided for @remittanceExtRequestConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'The shop decides, and the deadline does not move without its approval. One request per day, and only before the deadline passes.'**
  String get remittanceExtRequestConfirmBody;

  /// No description provided for @remittanceExtGranted.
  ///
  /// In en, this message translates to:
  /// **'Extended by one hour. The new deadline is below.'**
  String get remittanceExtGranted;

  /// No description provided for @remittanceExtRequestSent.
  ///
  /// In en, this message translates to:
  /// **'Request sent to the shop. The deadline stays as it is until it approves.'**
  String get remittanceExtRequestSent;

  /// No description provided for @remittanceObligationsLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load the cash handover obligations.'**
  String get remittanceObligationsLoadFailed;

  /// No description provided for @remittanceCashWithCaptain.
  ///
  /// In en, this message translates to:
  /// **'Cash still with the captain'**
  String get remittanceCashWithCaptain;

  /// No description provided for @remittanceCashToHandShop.
  ///
  /// In en, this message translates to:
  /// **'Cash to hand to the shop'**
  String get remittanceCashToHandShop;

  /// No description provided for @remittanceCashMerchantHint.
  ///
  /// In en, this message translates to:
  /// **'The captain hands the cash over within two hours. If he asks for one more hour, you grant it here before the deadline passes.'**
  String get remittanceCashMerchantHint;

  /// No description provided for @remittanceCashDriverHint.
  ///
  /// In en, this message translates to:
  /// **'Hand the shop cash over within two hours. If you need one more hour, ask the shop before the deadline passes.'**
  String get remittanceCashDriverHint;

  /// No description provided for @remittanceCaptainName.
  ///
  /// In en, this message translates to:
  /// **'Captain: {name}'**
  String remittanceCaptainName(String name);

  /// No description provided for @remittanceShopName.
  ///
  /// In en, this message translates to:
  /// **'Shop: {name}'**
  String remittanceShopName(String name);

  /// No description provided for @remittanceOverdueMerchant.
  ///
  /// In en, this message translates to:
  /// **'The deadline passed, so no extension is possible. The captain gets no new work until he hands the cash over.'**
  String get remittanceOverdueMerchant;

  /// No description provided for @remittanceOverdueDriver.
  ///
  /// In en, this message translates to:
  /// **'The deadline passed, so no extension is possible. Hand the cash to the shop to take work again.'**
  String get remittanceOverdueDriver;

  /// No description provided for @remittanceExtNotRequested.
  ///
  /// In en, this message translates to:
  /// **'The captain has not requested an extension on this obligation.'**
  String get remittanceExtNotRequested;

  /// No description provided for @remittanceExtWaitingShop.
  ///
  /// In en, this message translates to:
  /// **'Extension requested; waiting for the shop. The deadline stays as it is until it approves.'**
  String get remittanceExtWaitingShop;

  /// No description provided for @remittanceExtCaptainAsked.
  ///
  /// In en, this message translates to:
  /// **'The captain asked for one more hour on this deadline.'**
  String get remittanceExtCaptainAsked;

  /// No description provided for @remittanceExtGrantButton.
  ///
  /// In en, this message translates to:
  /// **'Grant one more hour'**
  String get remittanceExtGrantButton;

  /// No description provided for @remittanceExtRequestButton.
  ///
  /// In en, this message translates to:
  /// **'Ask the shop for one more hour'**
  String get remittanceExtRequestButton;

  /// No description provided for @remittanceQrTitle.
  ///
  /// In en, this message translates to:
  /// **'Hand cash to the merchant'**
  String get remittanceQrTitle;

  /// No description provided for @remittanceScanHint.
  ///
  /// In en, this message translates to:
  /// **'Scan the QR the merchant shows after counting the cash, or type the code. This scan is what closes your obligation.'**
  String get remittanceScanHint;

  /// No description provided for @remittanceEnterCode.
  ///
  /// In en, this message translates to:
  /// **'Remittance code'**
  String get remittanceEnterCode;

  /// No description provided for @remittanceSuccess.
  ///
  /// In en, this message translates to:
  /// **'Cash handed over and the obligation is closed.'**
  String get remittanceSuccess;

  /// No description provided for @remittanceTokenInvalid.
  ///
  /// In en, this message translates to:
  /// **'That code is not valid. Ask the merchant to show a new QR.'**
  String get remittanceTokenInvalid;

  /// No description provided for @remittanceTokenExpired.
  ///
  /// In en, this message translates to:
  /// **'That QR expired. Ask the merchant to show a new one.'**
  String get remittanceTokenExpired;

  /// No description provided for @remittanceNoObligations.
  ///
  /// In en, this message translates to:
  /// **'There is no open cash obligation to settle right now.'**
  String get remittanceNoObligations;

  /// No description provided for @remittanceAmountTooHigh.
  ///
  /// In en, this message translates to:
  /// **'The amount is more than the open obligation. Recount with the merchant.'**
  String get remittanceAmountTooHigh;

  /// No description provided for @remittanceNotDriver.
  ///
  /// In en, this message translates to:
  /// **'This account is not a captain account.'**
  String get remittanceNotDriver;

  /// No description provided for @remittanceMerchantTitle.
  ///
  /// In en, this message translates to:
  /// **'Receive cash from the captain'**
  String get remittanceMerchantTitle;

  /// No description provided for @remittanceAmountHint.
  ///
  /// In en, this message translates to:
  /// **'Count the cash the captain handed over, enter the actual amount, then show the QR for him to scan.'**
  String get remittanceAmountHint;

  /// No description provided for @remittanceCreateQr.
  ///
  /// In en, this message translates to:
  /// **'Create remittance QR'**
  String get remittanceCreateQr;

  /// No description provided for @remittanceQrValidHint.
  ///
  /// In en, this message translates to:
  /// **'The QR is valid for 10 minutes and single-use.'**
  String get remittanceQrValidHint;

  /// No description provided for @pickupQrTitle.
  ///
  /// In en, this message translates to:
  /// **'Pickup QR for the shop'**
  String get pickupQrTitle;

  /// No description provided for @pickupQrShow.
  ///
  /// In en, this message translates to:
  /// **'Show pickup QR to the shop'**
  String get pickupQrShow;

  /// No description provided for @pickupQrCreate.
  ///
  /// In en, this message translates to:
  /// **'Create pickup QR'**
  String get pickupQrCreate;

  /// No description provided for @pickupQrHint.
  ///
  /// In en, this message translates to:
  /// **'Show this QR to the shop. The cashier, or the merchant from the merchant app, scans it and the delivery starts.'**
  String get pickupQrHint;

  /// No description provided for @pickupQrValidHint.
  ///
  /// In en, this message translates to:
  /// **'The QR is valid for 5 minutes and single-use.'**
  String get pickupQrValidHint;

  /// No description provided for @pickupQrNotReady.
  ///
  /// In en, this message translates to:
  /// **'The order is not ready for pickup yet.'**
  String get pickupQrNotReady;

  /// No description provided for @pickupQrNotYours.
  ///
  /// In en, this message translates to:
  /// **'This delivery is not assigned to you.'**
  String get pickupQrNotYours;

  /// No description provided for @pickupQrNoRide.
  ///
  /// In en, this message translates to:
  /// **'There is no active delivery to start right now.'**
  String get pickupQrNoRide;

  /// No description provided for @pickupQrSuspended.
  ///
  /// In en, this message translates to:
  /// **'Your account is suspended right now, so this delivery cannot start.'**
  String get pickupQrSuspended;

  /// No description provided for @pickupQrUseCashierScan.
  ///
  /// In en, this message translates to:
  /// **'At this shop the delivery starts when the shop scans your pickup QR, at the cashier or from the merchant app. Show the QR to the shop.'**
  String get pickupQrUseCashierScan;

  /// No description provided for @pickupQrOrderNotFound.
  ///
  /// In en, this message translates to:
  /// **'The order for this delivery was not found.'**
  String get pickupQrOrderNotFound;

  /// Countdown under the pickup QR; time is minutes:seconds
  ///
  /// In en, this message translates to:
  /// **'The QR expires in {time}'**
  String pickupQrExpiresIn(String time);

  /// No description provided for @pickupQrExpired.
  ///
  /// In en, this message translates to:
  /// **'This QR expired. Create a new one and show it to the shop.'**
  String get pickupQrExpired;

  /// No description provided for @pickupQrStarted.
  ///
  /// In en, this message translates to:
  /// **'The delivery started.'**
  String get pickupQrStarted;

  /// No description provided for @merchantScanCaptainQr.
  ///
  /// In en, this message translates to:
  /// **'Scan captain QR'**
  String get merchantScanCaptainQr;

  /// No description provided for @merchantScanCaptainQrTitle.
  ///
  /// In en, this message translates to:
  /// **'Scan the captain\'s pickup QR'**
  String get merchantScanCaptainQrTitle;

  /// No description provided for @merchantScanCaptainQrAim.
  ///
  /// In en, this message translates to:
  /// **'Point the camera at the QR on the captain\'s phone'**
  String get merchantScanCaptainQrAim;

  /// No description provided for @merchantScanCaptainQrManual.
  ///
  /// In en, this message translates to:
  /// **'Code under the captain\'s QR'**
  String get merchantScanCaptainQrManual;

  /// No description provided for @merchantPickupStarted.
  ///
  /// In en, this message translates to:
  /// **'The delivery started. The order is out for delivery.'**
  String get merchantPickupStarted;

  /// No description provided for @merchantPickupNotFound.
  ///
  /// In en, this message translates to:
  /// **'This order is not one of your shop\'s orders. Refresh the list and try again.'**
  String get merchantPickupNotFound;

  /// No description provided for @merchantPickupNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'This account cannot hand orders to captains at this shop.'**
  String get merchantPickupNotAllowed;

  /// No description provided for @merchantPickupTokenInvalid.
  ///
  /// In en, this message translates to:
  /// **'This QR is not valid. Ask the captain to show a new QR and scan it again.'**
  String get merchantPickupTokenInvalid;

  /// No description provided for @merchantPickupTokenUsed.
  ///
  /// In en, this message translates to:
  /// **'This QR was already used. Refresh the list to see the order\'s status.'**
  String get merchantPickupTokenUsed;

  /// No description provided for @merchantPickupTokenExpired.
  ///
  /// In en, this message translates to:
  /// **'This QR expired. Ask the captain to show a new one and scan it straight away.'**
  String get merchantPickupTokenExpired;

  /// No description provided for @merchantPickupTokenOrderMismatch.
  ///
  /// In en, this message translates to:
  /// **'This QR is for another order. Open the right order and scan its captain\'s QR.'**
  String get merchantPickupTokenOrderMismatch;

  /// No description provided for @merchantPickupCaptainMismatch.
  ///
  /// In en, this message translates to:
  /// **'The captain showing this QR is not the captain assigned to this order.'**
  String get merchantPickupCaptainMismatch;

  /// No description provided for @merchantPickupRideNotReady.
  ///
  /// In en, this message translates to:
  /// **'The captain\'s trip cannot start right now. Wait until the captain has arrived, then scan again.'**
  String get merchantPickupRideNotReady;

  /// No description provided for @merchantPickupOrderNotReady.
  ///
  /// In en, this message translates to:
  /// **'The order is not ready to leave yet. Start preparing it first, then scan the captain\'s QR.'**
  String get merchantPickupOrderNotReady;

  /// No description provided for @merchantPickupPriceNotAgreed.
  ///
  /// In en, this message translates to:
  /// **'The captain has not accepted the delivery price yet. Wait for the acceptance, then scan.'**
  String get merchantPickupPriceNotAgreed;

  /// No description provided for @merchantPickupCaptainSuspended.
  ///
  /// In en, this message translates to:
  /// **'This captain\'s account is suspended, so the delivery cannot start. The order stays with you.'**
  String get merchantPickupCaptainSuspended;

  /// No description provided for @merchantPickupUseCashier.
  ///
  /// In en, this message translates to:
  /// **'This shop starts deliveries at the cashier. Scan the captain\'s QR on the cashier program instead.'**
  String get merchantPickupUseCashier;

  /// No description provided for @pharmacyLicenseTitle.
  ///
  /// In en, this message translates to:
  /// **'Pharmacy license'**
  String get pharmacyLicenseTitle;

  /// No description provided for @pharmacyLicenseOpen.
  ///
  /// In en, this message translates to:
  /// **'Pharmacy license'**
  String get pharmacyLicenseOpen;

  /// No description provided for @pharmacyLicenseIntro.
  ///
  /// In en, this message translates to:
  /// **'Only a pharmacy with an approved license proof may sell medicine or use the cashier for it. Submit your license proof here; approval opens the gate, and a rejection tells you why.'**
  String get pharmacyLicenseIntro;

  /// No description provided for @pharmacyLicenseStatusNone.
  ///
  /// In en, this message translates to:
  /// **'No proof submitted yet'**
  String get pharmacyLicenseStatusNone;

  /// No description provided for @pharmacyLicenseStatusSubmitted.
  ///
  /// In en, this message translates to:
  /// **'Under review'**
  String get pharmacyLicenseStatusSubmitted;

  /// No description provided for @pharmacyLicenseStatusApproved.
  ///
  /// In en, this message translates to:
  /// **'Approved'**
  String get pharmacyLicenseStatusApproved;

  /// No description provided for @pharmacyLicenseStatusRevoked.
  ///
  /// In en, this message translates to:
  /// **'Revoked'**
  String get pharmacyLicenseStatusRevoked;

  /// No description provided for @pharmacyLicenseStatusRejected.
  ///
  /// In en, this message translates to:
  /// **'Rejected — submit a new proof'**
  String get pharmacyLicenseStatusRejected;

  /// No description provided for @pharmacyLicenseStatusExpired.
  ///
  /// In en, this message translates to:
  /// **'Expired — submit a new proof'**
  String get pharmacyLicenseStatusExpired;

  /// No description provided for @pharmacyLicenseStatusInactive.
  ///
  /// In en, this message translates to:
  /// **'The approval is not in force right now — submit a new proof'**
  String get pharmacyLicenseStatusInactive;

  /// No description provided for @pharmacyLicenseNumber.
  ///
  /// In en, this message translates to:
  /// **'License number'**
  String get pharmacyLicenseNumber;

  /// No description provided for @pharmacyLicenseNumberValue.
  ///
  /// In en, this message translates to:
  /// **'License number: {number}'**
  String pharmacyLicenseNumberValue(String number);

  /// No description provided for @pharmacyLicenseExpiresOn.
  ///
  /// In en, this message translates to:
  /// **'Expires {date}'**
  String pharmacyLicenseExpiresOn(String date);

  /// No description provided for @pharmacyLicenseReason.
  ///
  /// In en, this message translates to:
  /// **'Reason: {reason}'**
  String pharmacyLicenseReason(String reason);

  /// No description provided for @pharmacyLicensePickProof.
  ///
  /// In en, this message translates to:
  /// **'Choose the license proof file'**
  String get pharmacyLicensePickProof;

  /// No description provided for @pharmacyLicensePickProofFirst.
  ///
  /// In en, this message translates to:
  /// **'Enter the license number and choose the proof file first'**
  String get pharmacyLicensePickProofFirst;

  /// No description provided for @pharmacyLicenseSubmit.
  ///
  /// In en, this message translates to:
  /// **'Submit for review'**
  String get pharmacyLicenseSubmit;

  /// No description provided for @pharmacyLicenseSubmitted.
  ///
  /// In en, this message translates to:
  /// **'Proof submitted for review'**
  String get pharmacyLicenseSubmitted;

  /// No description provided for @pharmacyLicenseSubmitConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Review before you send'**
  String get pharmacyLicenseSubmitConfirmTitle;

  /// No description provided for @pharmacyLicenseSubmitConfirmFile.
  ///
  /// In en, this message translates to:
  /// **'File: {file}'**
  String pharmacyLicenseSubmitConfirmFile(String file);

  /// No description provided for @pharmacyLicenseSubmitConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'They will be sent for review. Sure?'**
  String get pharmacyLicenseSubmitConfirmBody;

  /// No description provided for @pharmacyLicenseViewProof.
  ///
  /// In en, this message translates to:
  /// **'View proof'**
  String get pharmacyLicenseViewProof;

  /// No description provided for @pharmacyLicenseInvalidNumber.
  ///
  /// In en, this message translates to:
  /// **'The license number is too short'**
  String get pharmacyLicenseInvalidNumber;

  /// No description provided for @pharmacyLicenseInvalidDocument.
  ///
  /// In en, this message translates to:
  /// **'The proof file could not be accepted'**
  String get pharmacyLicenseInvalidDocument;

  /// No description provided for @pharmacyLicenseProofTypeNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'That file is not accepted — the proof must be a PDF or an image (JPG, PNG or WebP)'**
  String get pharmacyLicenseProofTypeNotAllowed;

  /// No description provided for @pharmacyLicenseProofTooBig.
  ///
  /// In en, this message translates to:
  /// **'The file is larger than 10 MB — choose a smaller file'**
  String get pharmacyLicenseProofTooBig;

  /// No description provided for @pharmacyLicenseNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'Only the shop owner can submit the proof'**
  String get pharmacyLicenseNotAllowed;

  /// No description provided for @pharmacyLicenseFailed.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Try again'**
  String get pharmacyLicenseFailed;

  /// No description provided for @pharmacyLicenseAdminTitle.
  ///
  /// In en, this message translates to:
  /// **'Pharmacy licenses'**
  String get pharmacyLicenseAdminTitle;

  /// No description provided for @pharmacyLicenseAdminNone.
  ///
  /// In en, this message translates to:
  /// **'Nothing in this queue'**
  String get pharmacyLicenseAdminNone;

  /// No description provided for @pharmacyLicenseAdminApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve'**
  String get pharmacyLicenseAdminApprove;

  /// No description provided for @pharmacyLicenseAdminReject.
  ///
  /// In en, this message translates to:
  /// **'Reject'**
  String get pharmacyLicenseAdminReject;

  /// No description provided for @pharmacyLicenseAdminRevoke.
  ///
  /// In en, this message translates to:
  /// **'Revoke'**
  String get pharmacyLicenseAdminRevoke;

  /// No description provided for @pharmacyLicenseAdminReason.
  ///
  /// In en, this message translates to:
  /// **'Reason'**
  String get pharmacyLicenseAdminReason;

  /// No description provided for @pharmacyLicenseAdminReasonOptional.
  ///
  /// In en, this message translates to:
  /// **'Reason (optional)'**
  String get pharmacyLicenseAdminReasonOptional;

  /// No description provided for @pharmacyLicenseAdminExpiryOptional.
  ///
  /// In en, this message translates to:
  /// **'Expiry date (optional)'**
  String get pharmacyLicenseAdminExpiryOptional;

  /// No description provided for @pharmacyLicenseAdminDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get pharmacyLicenseAdminDone;

  /// No description provided for @pharmacyLicenseAdminNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'You cannot decide this shop\'s proof'**
  String get pharmacyLicenseAdminNotAllowed;

  /// No description provided for @pharmacyLicenseAdminReasonRequired.
  ///
  /// In en, this message translates to:
  /// **'A reason is required'**
  String get pharmacyLicenseAdminReasonRequired;

  /// No description provided for @pharmacyLicenseAdminInvalidExpiry.
  ///
  /// In en, this message translates to:
  /// **'The expiry date is already past'**
  String get pharmacyLicenseAdminInvalidExpiry;

  /// No description provided for @pharmacyLicenseAdminAlreadyDecided.
  ///
  /// In en, this message translates to:
  /// **'This proof was already decided'**
  String get pharmacyLicenseAdminAlreadyDecided;

  /// No description provided for @pharmacyLicenseAdminNotSubmitted.
  ///
  /// In en, this message translates to:
  /// **'No proof is waiting for this shop'**
  String get pharmacyLicenseAdminNotSubmitted;

  /// No description provided for @pharmacyLicenseAdminNotApproved.
  ///
  /// In en, this message translates to:
  /// **'This license is not approved'**
  String get pharmacyLicenseAdminNotApproved;

  /// No description provided for @pharmacyLicenseAdminFailed.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Try again'**
  String get pharmacyLicenseAdminFailed;

  /// No description provided for @pharmacyLicenseAdminVersionChanged.
  ///
  /// In en, this message translates to:
  /// **'The proof changed after you saw it — review it again before deciding'**
  String get pharmacyLicenseAdminVersionChanged;

  /// No description provided for @typePharmacy.
  ///
  /// In en, this message translates to:
  /// **'Pharmacy'**
  String get typePharmacy;

  /// No description provided for @typeJuiceShop.
  ///
  /// In en, this message translates to:
  /// **'Juice shop'**
  String get typeJuiceShop;

  /// No description provided for @typeFood.
  ///
  /// In en, this message translates to:
  /// **'Prepared food'**
  String get typeFood;

  /// No description provided for @typeGeneral.
  ///
  /// In en, this message translates to:
  /// **'General store'**
  String get typeGeneral;

  /// No description provided for @shopTypeRequestsTitle.
  ///
  /// In en, this message translates to:
  /// **'Shop type requests'**
  String get shopTypeRequestsTitle;

  /// No description provided for @shopTypeRequestsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Merchants who wrote their activity by hand, waiting for a type decision'**
  String get shopTypeRequestsSubtitle;

  /// No description provided for @shopTypeCurrentType.
  ///
  /// In en, this message translates to:
  /// **'Current type:'**
  String get shopTypeCurrentType;

  /// No description provided for @shopTypeRequestedActivity.
  ///
  /// In en, this message translates to:
  /// **'Requested activity'**
  String get shopTypeRequestedActivity;

  /// No description provided for @shopTypeRequestedNameValue.
  ///
  /// In en, this message translates to:
  /// **'Requested activity: {name}'**
  String shopTypeRequestedNameValue(String name);

  /// No description provided for @shopTypeSubmittedAt.
  ///
  /// In en, this message translates to:
  /// **'Submitted {date}'**
  String shopTypeSubmittedAt(String date);

  /// No description provided for @shopTypeReviewedAt.
  ///
  /// In en, this message translates to:
  /// **'Reviewed {date}'**
  String shopTypeReviewedAt(String date);

  /// No description provided for @shopTypeApprovedType.
  ///
  /// In en, this message translates to:
  /// **'Approved type: {type}'**
  String shopTypeApprovedType(String type);

  /// No description provided for @shopTypeReviewNote.
  ///
  /// In en, this message translates to:
  /// **'Review note: {note}'**
  String shopTypeReviewNote(String note);

  /// No description provided for @shopTypeApproveTitle.
  ///
  /// In en, this message translates to:
  /// **'Approve shop type'**
  String get shopTypeApproveTitle;

  /// No description provided for @shopTypeRejectTitle.
  ///
  /// In en, this message translates to:
  /// **'Reject request'**
  String get shopTypeRejectTitle;

  /// No description provided for @shopTypeSearchType.
  ///
  /// In en, this message translates to:
  /// **'Search shop types'**
  String get shopTypeSearchType;

  /// No description provided for @shopTypeNoTypeMatches.
  ///
  /// In en, this message translates to:
  /// **'No shop type matches your search'**
  String get shopTypeNoTypeMatches;

  /// No description provided for @shopTypeNoteOptional.
  ///
  /// In en, this message translates to:
  /// **'Note (optional)'**
  String get shopTypeNoteOptional;

  /// No description provided for @shopTypePickTypeRequired.
  ///
  /// In en, this message translates to:
  /// **'Choose a shop type to continue'**
  String get shopTypePickTypeRequired;

  /// No description provided for @shopTypeConfirmApprove.
  ///
  /// In en, this message translates to:
  /// **'Confirm approval'**
  String get shopTypeConfirmApprove;

  /// No description provided for @shopTypeConfirmReject.
  ///
  /// In en, this message translates to:
  /// **'Confirm rejection'**
  String get shopTypeConfirmReject;

  /// No description provided for @shopTypeApprovedDone.
  ///
  /// In en, this message translates to:
  /// **'Request approved'**
  String get shopTypeApprovedDone;

  /// No description provided for @shopTypeRejectedDone.
  ///
  /// In en, this message translates to:
  /// **'Request rejected'**
  String get shopTypeRejectedDone;

  /// No description provided for @shopTypeEmptyPending.
  ///
  /// In en, this message translates to:
  /// **'No pending shop type requests'**
  String get shopTypeEmptyPending;

  /// No description provided for @shopTypeEmptyApproved.
  ///
  /// In en, this message translates to:
  /// **'No approved shop type requests yet'**
  String get shopTypeEmptyApproved;

  /// No description provided for @shopTypeEmptyRejected.
  ///
  /// In en, this message translates to:
  /// **'No rejected shop type requests yet'**
  String get shopTypeEmptyRejected;

  /// No description provided for @shopTypeUnavailableTitle.
  ///
  /// In en, this message translates to:
  /// **'Not available yet'**
  String get shopTypeUnavailableTitle;

  /// No description provided for @shopTypeUnavailableBody.
  ///
  /// In en, this message translates to:
  /// **'Shop type requests are not switched on yet. Try again later.'**
  String get shopTypeUnavailableBody;

  /// No description provided for @shopTypeLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load shop type requests'**
  String get shopTypeLoadFailed;

  /// No description provided for @shopTypeLoadMore.
  ///
  /// In en, this message translates to:
  /// **'Load more'**
  String get shopTypeLoadMore;

  /// No description provided for @shopTypeNotCashierType.
  ///
  /// In en, this message translates to:
  /// **'This type cannot be used with the cashier. Choose another type.'**
  String get shopTypeNotCashierType;

  /// No description provided for @shopTypeAlreadyDecided.
  ///
  /// In en, this message translates to:
  /// **'This request was already decided and has been removed from the list.'**
  String get shopTypeAlreadyDecided;

  /// No description provided for @shopTypeNotFound.
  ///
  /// In en, this message translates to:
  /// **'This request no longer exists and has been removed from the list.'**
  String get shopTypeNotFound;

  /// No description provided for @shopTypeMerchantNotFound.
  ///
  /// In en, this message translates to:
  /// **'The merchant no longer exists, so this request has been removed from the list.'**
  String get shopTypeMerchantNotFound;

  /// No description provided for @shopTypeDecideFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save the decision. Try again.'**
  String get shopTypeDecideFailed;

  /// No description provided for @merchantPenaltiesTitle.
  ///
  /// In en, this message translates to:
  /// **'Captain-arrival cancellation fines'**
  String get merchantPenaltiesTitle;

  /// No description provided for @merchantPenaltiesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Fines for orders cancelled after the captain arrived. Confirm or object before the deadline.'**
  String get merchantPenaltiesSubtitle;

  /// No description provided for @merchantPenaltiesEntryHint.
  ///
  /// In en, this message translates to:
  /// **'Review fines and confirm or object before the deadline'**
  String get merchantPenaltiesEntryHint;

  /// No description provided for @merchantPenaltiesEmpty.
  ///
  /// In en, this message translates to:
  /// **'No fines'**
  String get merchantPenaltiesEmpty;

  /// No description provided for @merchantPenaltiesEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'You have no captain-arrival cancellation fines.'**
  String get merchantPenaltiesEmptyHint;

  /// No description provided for @mpStatePendingAck.
  ///
  /// In en, this message translates to:
  /// **'Waiting for your confirmation'**
  String get mpStatePendingAck;

  /// No description provided for @mpStateDisputed.
  ///
  /// In en, this message translates to:
  /// **'Your objection is under admin review'**
  String get mpStateDisputed;

  /// No description provided for @mpStateEscalated.
  ///
  /// In en, this message translates to:
  /// **'Under admin review after the confirmation deadline passed'**
  String get mpStateEscalated;

  /// No description provided for @mpStateOutstanding.
  ///
  /// In en, this message translates to:
  /// **'Outstanding — not collected yet'**
  String get mpStateOutstanding;

  /// No description provided for @mpStateExecuted.
  ///
  /// In en, this message translates to:
  /// **'Executed'**
  String get mpStateExecuted;

  /// No description provided for @mpStateCollected.
  ///
  /// In en, this message translates to:
  /// **'Collected'**
  String get mpStateCollected;

  /// No description provided for @mpStateRejected.
  ///
  /// In en, this message translates to:
  /// **'Rejected'**
  String get mpStateRejected;

  /// No description provided for @mpStateWaived.
  ///
  /// In en, this message translates to:
  /// **'Waived'**
  String get mpStateWaived;

  /// No description provided for @mpAckButton.
  ///
  /// In en, this message translates to:
  /// **'Confirm fine'**
  String get mpAckButton;

  /// No description provided for @mpObjectButton.
  ///
  /// In en, this message translates to:
  /// **'Object'**
  String get mpObjectButton;

  /// No description provided for @mpAckConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm this fine?'**
  String get mpAckConfirmTitle;

  /// No description provided for @mpAckConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Confirming executes the fine from your wallet. You can object instead if you disagree.'**
  String get mpAckConfirmBody;

  /// No description provided for @mpObjectTitle.
  ///
  /// In en, this message translates to:
  /// **'Object to this fine'**
  String get mpObjectTitle;

  /// No description provided for @mpObjectNoteHint.
  ///
  /// In en, this message translates to:
  /// **'Why do you object? (sent to admin review)'**
  String get mpObjectNoteHint;

  /// No description provided for @mpObjectSubmit.
  ///
  /// In en, this message translates to:
  /// **'Send objection'**
  String get mpObjectSubmit;

  /// No description provided for @mpDeadlineRemaining.
  ///
  /// In en, this message translates to:
  /// **'{hours}h {minutes}m left to confirm or object'**
  String mpDeadlineRemaining(Object hours, Object minutes);

  /// No description provided for @mpDeadlinePassed.
  ///
  /// In en, this message translates to:
  /// **'The confirmation deadline has passed'**
  String get mpDeadlinePassed;

  /// No description provided for @mpOrderLabel.
  ///
  /// In en, this message translates to:
  /// **'Order {order}'**
  String mpOrderLabel(Object order);

  /// No description provided for @mpRecordedAt.
  ///
  /// In en, this message translates to:
  /// **'Recorded'**
  String get mpRecordedAt;

  /// No description provided for @mpReasonLabel.
  ///
  /// In en, this message translates to:
  /// **'Reason'**
  String get mpReasonLabel;

  /// No description provided for @mpCodeExecuted.
  ///
  /// In en, this message translates to:
  /// **'The fine was executed'**
  String get mpCodeExecuted;

  /// No description provided for @mpCodeDisputed.
  ///
  /// In en, this message translates to:
  /// **'Your objection was sent to admin review'**
  String get mpCodeDisputed;

  /// No description provided for @mpCodeEscalatedObjectionRecorded.
  ///
  /// In en, this message translates to:
  /// **'Your objection was recorded and will be reviewed with the escalation'**
  String get mpCodeEscalatedObjectionRecorded;

  /// No description provided for @mpCodeInAdminReview.
  ///
  /// In en, this message translates to:
  /// **'This fine is under admin review'**
  String get mpCodeInAdminReview;

  /// No description provided for @mpCodeNotPending.
  ///
  /// In en, this message translates to:
  /// **'This fine is not waiting for a decision now'**
  String get mpCodeNotPending;

  /// No description provided for @mpCodeGenericError.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again'**
  String get mpCodeGenericError;

  /// No description provided for @adminMerchantPenaltiesTitle.
  ///
  /// In en, this message translates to:
  /// **'Merchant fine review'**
  String get adminMerchantPenaltiesTitle;

  /// No description provided for @adminMpFilterDisputed.
  ///
  /// In en, this message translates to:
  /// **'Objections'**
  String get adminMpFilterDisputed;

  /// No description provided for @adminMpFilterEscalated.
  ///
  /// In en, this message translates to:
  /// **'Escalated'**
  String get adminMpFilterEscalated;

  /// No description provided for @adminMpFilterAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get adminMpFilterAll;

  /// No description provided for @adminMpEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing to review'**
  String get adminMpEmpty;

  /// No description provided for @adminMpEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'No merchant fines match this filter.'**
  String get adminMpEmptyHint;

  /// No description provided for @adminMpAccept.
  ///
  /// In en, this message translates to:
  /// **'Uphold fine'**
  String get adminMpAccept;

  /// No description provided for @adminMpReject.
  ///
  /// In en, this message translates to:
  /// **'Reject fine'**
  String get adminMpReject;

  /// No description provided for @adminMpDecisionNoteHint.
  ///
  /// In en, this message translates to:
  /// **'Decision note (optional)'**
  String get adminMpDecisionNoteHint;

  /// No description provided for @adminMpDecisionDone.
  ///
  /// In en, this message translates to:
  /// **'Decision saved'**
  String get adminMpDecisionDone;

  /// No description provided for @adminMpDecisionFailed.
  ///
  /// In en, this message translates to:
  /// **'The decision could not be saved'**
  String get adminMpDecisionFailed;

  /// No description provided for @adminMpTotalAmount.
  ///
  /// In en, this message translates to:
  /// **'Total fine'**
  String get adminMpTotalAmount;

  /// No description provided for @adminMpCaptainShare.
  ///
  /// In en, this message translates to:
  /// **'Captain share'**
  String get adminMpCaptainShare;

  /// No description provided for @adminMpPlatformShare.
  ///
  /// In en, this message translates to:
  /// **'Platform share'**
  String get adminMpPlatformShare;

  /// No description provided for @adminMpObjectionNote.
  ///
  /// In en, this message translates to:
  /// **'Objection note'**
  String get adminMpObjectionNote;

  /// No description provided for @adminMpEscalationEvidence.
  ///
  /// In en, this message translates to:
  /// **'Escalation evidence'**
  String get adminMpEscalationEvidence;

  /// No description provided for @adminMpAckDeadline.
  ///
  /// In en, this message translates to:
  /// **'Ack deadline'**
  String get adminMpAckDeadline;

  /// No description provided for @adminMpObjectedAt.
  ///
  /// In en, this message translates to:
  /// **'Objected at'**
  String get adminMpObjectedAt;

  /// No description provided for @adminMpEscalatedAt.
  ///
  /// In en, this message translates to:
  /// **'Escalated at'**
  String get adminMpEscalatedAt;

  /// No description provided for @adminMpAckTimeoutLabel.
  ///
  /// In en, this message translates to:
  /// **'Merchant confirmation deadline (hours)'**
  String get adminMpAckTimeoutLabel;

  /// No description provided for @adminMpAckTimeoutCurrent.
  ///
  /// In en, this message translates to:
  /// **'Current deadline: {hours} hours'**
  String adminMpAckTimeoutCurrent(Object hours);

  /// No description provided for @adminMpAckTimeoutUnknown.
  ///
  /// In en, this message translates to:
  /// **'Current deadline is not set'**
  String get adminMpAckTimeoutUnknown;

  /// No description provided for @adminMpAckTimeoutHint.
  ///
  /// In en, this message translates to:
  /// **'Hours, e.g. 48'**
  String get adminMpAckTimeoutHint;

  /// No description provided for @adminMpAckTimeoutSave.
  ///
  /// In en, this message translates to:
  /// **'Save deadline'**
  String get adminMpAckTimeoutSave;

  /// No description provided for @adminMpAckTimeoutSaved.
  ///
  /// In en, this message translates to:
  /// **'Deadline saved: {hours} hours'**
  String adminMpAckTimeoutSaved(Object hours);

  /// No description provided for @adminMpAckTimeoutInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid number of hours'**
  String get adminMpAckTimeoutInvalid;

  /// No description provided for @captainCompensationsTitle.
  ///
  /// In en, this message translates to:
  /// **'Cancellation compensations'**
  String get captainCompensationsTitle;

  /// No description provided for @captainCompensationsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No compensations yet. When a merchant cancels after you arrive, your compensation appears here.'**
  String get captainCompensationsEmpty;

  /// No description provided for @capStatePendingAck.
  ///
  /// In en, this message translates to:
  /// **'Waiting for merchant confirmation'**
  String get capStatePendingAck;

  /// No description provided for @capStateDisputed.
  ///
  /// In en, this message translates to:
  /// **'Under admin review'**
  String get capStateDisputed;

  /// No description provided for @capStateEscalated.
  ///
  /// In en, this message translates to:
  /// **'Under admin review after the merchant deadline passed'**
  String get capStateEscalated;

  /// No description provided for @capStateOutstanding.
  ///
  /// In en, this message translates to:
  /// **'Confirmed — waiting for collection'**
  String get capStateOutstanding;

  /// No description provided for @capStateExecuted.
  ///
  /// In en, this message translates to:
  /// **'Executed'**
  String get capStateExecuted;

  /// No description provided for @capStateRejected.
  ///
  /// In en, this message translates to:
  /// **'Rejected'**
  String get capStateRejected;

  /// No description provided for @capStateWaived.
  ///
  /// In en, this message translates to:
  /// **'Merchant waived'**
  String get capStateWaived;

  /// No description provided for @adminMpMerchant.
  ///
  /// In en, this message translates to:
  /// **'Merchant'**
  String get adminMpMerchant;

  /// No description provided for @adminMpAcceptedDistance.
  ///
  /// In en, this message translates to:
  /// **'Accepted distance'**
  String get adminMpAcceptedDistance;

  /// No description provided for @adminMpArrivalDistance.
  ///
  /// In en, this message translates to:
  /// **'Arrival distance at cancellation'**
  String get adminMpArrivalDistance;

  /// No description provided for @adminMpEvidenceOrder.
  ///
  /// In en, this message translates to:
  /// **'Order'**
  String get adminMpEvidenceOrder;

  /// No description provided for @adminMpEvidenceAmount.
  ///
  /// In en, this message translates to:
  /// **'Penalty total'**
  String get adminMpEvidenceAmount;

  /// No description provided for @adminMpEvidenceCaptainShare.
  ///
  /// In en, this message translates to:
  /// **'Captain share'**
  String get adminMpEvidenceCaptainShare;

  /// No description provided for @adminMpEvidencePlatformShare.
  ///
  /// In en, this message translates to:
  /// **'Platform share'**
  String get adminMpEvidencePlatformShare;

  /// No description provided for @adminMpEvidenceReason.
  ///
  /// In en, this message translates to:
  /// **'Cancellation reason'**
  String get adminMpEvidenceReason;

  /// No description provided for @adminMpEvidenceCreatedAt.
  ///
  /// In en, this message translates to:
  /// **'Penalty recorded at'**
  String get adminMpEvidenceCreatedAt;

  /// No description provided for @adminMpEvidenceDeadline.
  ///
  /// In en, this message translates to:
  /// **'Ack deadline'**
  String get adminMpEvidenceDeadline;

  /// No description provided for @adminMpEvidenceReminderAt.
  ///
  /// In en, this message translates to:
  /// **'Reminder sent at'**
  String get adminMpEvidenceReminderAt;

  /// No description provided for @adminMpEvidenceEscalatedAt.
  ///
  /// In en, this message translates to:
  /// **'Escalated at'**
  String get adminMpEvidenceEscalatedAt;

  /// No description provided for @adminMpEvidenceNotifications.
  ///
  /// In en, this message translates to:
  /// **'Notifications sent to the merchant'**
  String get adminMpEvidenceNotifications;

  /// No description provided for @adminMpEvidenceDistanceKm.
  ///
  /// In en, this message translates to:
  /// **'{value} km'**
  String adminMpEvidenceDistanceKm(String value);

  /// No description provided for @adminMpEvidenceDistanceM.
  ///
  /// In en, this message translates to:
  /// **'{value} m'**
  String adminMpEvidenceDistanceM(String value);

  /// No description provided for @adminHandoffFollowups.
  ///
  /// In en, this message translates to:
  /// **'Handoff follow-ups'**
  String get adminHandoffFollowups;

  /// No description provided for @handoffFollowupsEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing needs a follow-up'**
  String get handoffFollowupsEmpty;

  /// No description provided for @handoffFollowupsEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'A complaint, or a handoff one side confirmed and the other left for more than 24 hours, shows up here.'**
  String get handoffFollowupsEmptyBody;

  /// No description provided for @handoffFollowupOrder.
  ///
  /// In en, this message translates to:
  /// **'Order'**
  String get handoffFollowupOrder;

  /// No description provided for @handoffFollowupResolve.
  ///
  /// In en, this message translates to:
  /// **'Close the follow-up'**
  String get handoffFollowupResolve;

  /// No description provided for @handoffFollowupResolveHint.
  ///
  /// In en, this message translates to:
  /// **'Note (optional)'**
  String get handoffFollowupResolveHint;

  /// No description provided for @handoffFollowupResolved.
  ///
  /// In en, this message translates to:
  /// **'Follow-up closed'**
  String get handoffFollowupResolved;

  /// No description provided for @handoffStatePending.
  ///
  /// In en, this message translates to:
  /// **'Waiting for both sides'**
  String get handoffStatePending;

  /// No description provided for @handoffStateMerchantConfirmed.
  ///
  /// In en, this message translates to:
  /// **'Shop confirmed, waiting for the captain'**
  String get handoffStateMerchantConfirmed;

  /// No description provided for @handoffStateDriverConfirmed.
  ///
  /// In en, this message translates to:
  /// **'Captain confirmed, waiting for the shop'**
  String get handoffStateDriverConfirmed;

  /// No description provided for @handoffStateComplaint.
  ///
  /// In en, this message translates to:
  /// **'A complaint is filed'**
  String get handoffStateComplaint;

  /// No description provided for @handoffComplaintFromDriver.
  ///
  /// In en, this message translates to:
  /// **'Complaint filed by the captain'**
  String get handoffComplaintFromDriver;

  /// No description provided for @handoffComplaintFromMerchant.
  ///
  /// In en, this message translates to:
  /// **'Complaint filed by the shop'**
  String get handoffComplaintFromMerchant;

  /// No description provided for @handoffStateBothConfirmed.
  ///
  /// In en, this message translates to:
  /// **'Both confirmed'**
  String get handoffStateBothConfirmed;

  /// No description provided for @handoffStateResolved.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get handoffStateResolved;

  /// No description provided for @languagePhoneOption.
  ///
  /// In en, this message translates to:
  /// **'Phone language'**
  String get languagePhoneOption;

  /// No description provided for @languageFirstRunTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose your language'**
  String get languageFirstRunTitle;

  /// No description provided for @authSignInCancelled.
  ///
  /// In en, this message translates to:
  /// **'Sign-in was cancelled.'**
  String get authSignInCancelled;

  /// No description provided for @locationLatitudeLabel.
  ///
  /// In en, this message translates to:
  /// **'Location (Lat)'**
  String get locationLatitudeLabel;

  /// No description provided for @locationLongitudeLabel.
  ///
  /// In en, this message translates to:
  /// **'Location (Lng)'**
  String get locationLongitudeLabel;

  /// No description provided for @unitKilo.
  ///
  /// In en, this message translates to:
  /// **'Kilo'**
  String get unitKilo;

  /// No description provided for @unitKilos.
  ///
  /// In en, this message translates to:
  /// **'{count} kilos'**
  String unitKilos(int count);

  /// No description provided for @unitKiloAndQuarter.
  ///
  /// In en, this message translates to:
  /// **'Kilo and a quarter'**
  String get unitKiloAndQuarter;

  /// No description provided for @unitKiloAndHalf.
  ///
  /// In en, this message translates to:
  /// **'Kilo and a half'**
  String get unitKiloAndHalf;

  /// No description provided for @unitThreeQuarterKilo.
  ///
  /// In en, this message translates to:
  /// **'Three quarters of a kilo'**
  String get unitThreeQuarterKilo;

  /// No description provided for @unitGrams.
  ///
  /// In en, this message translates to:
  /// **'{count} grams'**
  String unitGrams(int count);

  /// No description provided for @unitForAmount.
  ///
  /// In en, this message translates to:
  /// **'For {amount} EGP'**
  String unitForAmount(String amount);

  /// No description provided for @unitBundle.
  ///
  /// In en, this message translates to:
  /// **'Bundle'**
  String get unitBundle;

  /// No description provided for @unitOnePiece.
  ///
  /// In en, this message translates to:
  /// **'One piece'**
  String get unitOnePiece;

  /// No description provided for @unitPack.
  ///
  /// In en, this message translates to:
  /// **'Pack of {count}'**
  String unitPack(int count);

  /// No description provided for @unitCarton.
  ///
  /// In en, this message translates to:
  /// **'Carton'**
  String get unitCarton;

  /// No description provided for @unitLiter.
  ///
  /// In en, this message translates to:
  /// **'Liter'**
  String get unitLiter;

  /// No description provided for @unitLiters.
  ///
  /// In en, this message translates to:
  /// **'{count} liters'**
  String unitLiters(String count);

  /// No description provided for @unitApproxKilo.
  ///
  /// In en, this message translates to:
  /// **'≈ {count} kg'**
  String unitApproxKilo(String count);

  /// No description provided for @unitApproxGrams.
  ///
  /// In en, this message translates to:
  /// **'≈ {count} g'**
  String unitApproxGrams(int count);
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) => <String>[
    'ar',
    'de',
    'en',
    'it',
    'pl',
    'ru',
    'uk',
  ].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'ar':
      return AppLocalizationsAr();
    case 'de':
      return AppLocalizationsDe();
    case 'en':
      return AppLocalizationsEn();
    case 'it':
      return AppLocalizationsIt();
    case 'pl':
      return AppLocalizationsPl();
    case 'ru':
      return AppLocalizationsRu();
    case 'uk':
      return AppLocalizationsUk();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
