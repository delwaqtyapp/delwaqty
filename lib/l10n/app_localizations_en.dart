// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get noSavedAddressesMessage =>
      'Save your home, work or any place to order faster next time.';

  @override
  String get accuracyApproximate =>
      'Your location is approximate. Adjust the pin on the map if needed.';

  @override
  String get appTitle => 'Delwaqty';

  @override
  String get home => 'Home';

  @override
  String get hello => 'Hello';

  @override
  String helloName(String name) {
    return 'Hello, $name 👋';
  }

  @override
  String get goodEvening => 'Good evening';

  @override
  String get fastestWayToOrder => 'Fastest way to order';

  @override
  String get places => 'places';

  @override
  String get freeDeliveryPromoSub => 'On orders over 200 EGP';

  @override
  String get offersPromoSub => 'Exclusive deals on selected stores';

  @override
  String get welcome => 'Welcome';

  @override
  String get login => 'Login';

  @override
  String get signIn => 'Sign In';

  @override
  String get emailOrPhone => 'Email or Phone';

  @override
  String get emailOrUsername => 'Email or username';

  @override
  String get rememberMe => 'Remember Me';

  @override
  String get or => 'or';

  @override
  String get logout => 'Logout';

  @override
  String get confirmLogout => 'Are you sure you want to log out?';

  @override
  String get register => 'Register';

  @override
  String get createAccount => 'Create Account';

  @override
  String get fillDetailsToStart => 'Fill in your details to get started';

  @override
  String get preferencesTitle => 'Preferences';

  @override
  String get customizeExperience => 'Customize your experience';

  @override
  String get receiveUpdatesOffers => 'Receive updates and offers';

  @override
  String get findNearbyServices => 'Find nearby services';

  @override
  String get reviewAndConfirm => 'Review & Confirm';

  @override
  String get reviewSummaryHint =>
      'Make sure everything is correct before creating your account';

  @override
  String get accountTypeLabel => 'Account type';

  @override
  String get documentsAttached => 'Documents attached';

  @override
  String get noDocumentsRequired => 'No documents required';

  @override
  String get email => 'Email';

  @override
  String get location => 'Location';

  @override
  String get password => 'Password';

  @override
  String get forgotPassword => 'Forgot Password?';

  @override
  String get resetPassword => 'Reset Password';

  @override
  String get settings => 'Settings';

  @override
  String get openSettings => 'Open Settings';

  @override
  String get profile => 'Profile';

  @override
  String get language => 'Language';

  @override
  String get theme => 'Theme';

  @override
  String get darkMode => 'Dark Mode';

  @override
  String get lightMode => 'Light Mode';

  @override
  String get systemMode => 'System';

  @override
  String get save => 'Save';

  @override
  String get merchantDeliveryPolicyTitle => 'Delivery terms';

  @override
  String get merchantDeliveryPolicySaved => 'Delivery terms updated';

  @override
  String get merchantDeliveryPolicyFailed => 'Could not update delivery terms';

  @override
  String merchantDeliveryPolicyOpenGroup(int otherStoreCount) {
    return 'This store is in an open checkout group. Other stores in it: $otherStoreCount. Wait for the group to finish before changing this store\'s fulfillment type, or contact support if it stays open.';
  }

  @override
  String merchantDeliveryPolicyOpenGroupsWithOthers(int groupCount) {
    return 'This store is in $groupCount open checkout groups, and other stores are involved. Wait for them to finish before changing this store\'s fulfillment type, or contact support if they remain open.';
  }

  @override
  String merchantDeliveryPolicyOpenGroupsOwnStore(int groupCount) {
    return 'This store is in $groupCount open checkout groups, all containing only this store. Wait for them to finish before changing this store\'s fulfillment type, or contact support if they remain open.';
  }

  @override
  String merchantDeliveryPolicyRange(String min, String max) {
    return 'Enter $min to $max';
  }

  @override
  String get merchantDeliveryPolicyMinutes => 'min';

  @override
  String get merchantDeliveryPolicyReasonOptional => 'Optional';

  @override
  String get cancel => 'Cancel';

  @override
  String get delete => 'Delete';

  @override
  String get edit => 'Edit';

  @override
  String get submit => 'Submit';

  @override
  String get loading => 'Loading...';

  @override
  String get error => 'Error';

  @override
  String get success => 'Success';

  @override
  String get noData => 'No data available';

  @override
  String get retry => 'Retry';

  @override
  String get confirm => 'Confirm';

  @override
  String get yes => 'Yes';

  @override
  String get no => 'No';

  @override
  String get ok => 'OK';

  @override
  String get appName => 'Delwaqty';

  @override
  String get share => 'Share';

  @override
  String get appNameAr => 'دلوقتي';

  @override
  String get splashTagline => 'Every need. One app.';

  @override
  String get splashTaglineAlt => 'كل احتياجاتك... في تطبيق واحد';

  @override
  String get egyptStatementLead => 'Egypt.';

  @override
  String get egyptStatementBody => 'Always moving the world forward.';

  @override
  String get egyptStatementLeadAlt => 'مصر';

  @override
  String get egyptStatementBodyAlt => 'دايمًا بتقدم للعالم';

  @override
  String get madeInEgypt => 'Made in Egypt';

  @override
  String get madeInEgyptAlt => 'صنع في مصر 🇪🇬';

  @override
  String get splashLoading => 'Preparing your experience...';

  @override
  String get onboardingNext => 'Next';

  @override
  String get onboardingSkip => 'Skip';

  @override
  String get onboardingDone => 'Get Started';

  @override
  String get onboardingTitle1 => 'All your needs... in one app';

  @override
  String get onboardingDesc1 =>
      'Order food, book services and shop online from stores near you. Everything you need, right at your fingertips.';

  @override
  String get onboardingTitle2 => 'Order Food';

  @override
  String get onboardingDesc2 =>
      'Browse restaurants, explore menus, customize your meal, and get it delivered fast to your door.';

  @override
  String get onboardingTitle3 => 'Book Services';

  @override
  String get onboardingDesc3 =>
      'Cleaning, electrician, plumber, AC repair — book trusted professionals in seconds.';

  @override
  String get onboardingTitle4 => 'Track Your Order';

  @override
  String get onboardingDesc4 =>
      'Real-time tracking, live map, driver ETA, and instant notifications for every order.';

  @override
  String get onboardingTitle5 => 'Start Now';

  @override
  String get onboardingDesc5 =>
      'Everything revolves around Delwaqty. Your super app for everyday life.';

  @override
  String get welcomeTitle => 'Welcome to Delwaqty';

  @override
  String get welcomeSubtitle => 'Order. Shop. All in Delwaqty.';

  @override
  String get welcomeLoginButton => 'I already have an account';

  @override
  String get welcomeRegisterButton => 'Create a new account';

  @override
  String get welcomeGuestButton => 'Continue as guest';

  @override
  String get fullName => 'Full Name';

  @override
  String get confirmPassword => 'Confirm Password';

  @override
  String get alreadyHaveAccount => 'Already have an account?';

  @override
  String get dontHaveAccount => 'Don\'t have an account?';

  @override
  String get resetEmailSent =>
      'Your password has been changed. You can sign in now.';

  @override
  String get resetEmailHint =>
      'Enter your phone number and verify it through WhatsApp, then choose a new password.';

  @override
  String get backToLogin => 'Back to Login';

  @override
  String get noConnection => 'No internet connection';

  @override
  String get connectionRestored => 'Internet connection restored';

  @override
  String get continueAsGuest => 'Continue as guest';

  @override
  String get getStarted => 'Get Started';

  @override
  String get appearance => 'Appearance';

  @override
  String get notifications => 'Notifications';

  @override
  String get rewards => 'Rewards';

  @override
  String get rewardsHint => 'Birthday and anniversary rewards';

  @override
  String get noRewards => 'No rewards yet';

  @override
  String get noRewardsMessage =>
      'Rewards are granted on your birthday and on your account anniversary.';

  @override
  String get rewardBirthday => 'Birthday reward';

  @override
  String get rewardAnniversary => 'Anniversary reward';

  @override
  String rewardPeriodBirthday(int year) {
    return 'Birthday gift for $year';
  }

  @override
  String rewardPeriodAnniversary(int years) {
    return 'With us for $years years';
  }

  @override
  String get rewardStatusGranted => 'Granted';

  @override
  String get rewardStatusClaimed => 'Claimed';

  @override
  String get rewardStatusExpired => 'Expired';

  @override
  String get benefitNone => 'Thank you gift';

  @override
  String get benefitCoupon => 'Coupon';

  @override
  String get benefitPromoCode => 'Promo code';

  @override
  String get benefitOffer => 'Offer';

  @override
  String get benefitCodeCopy => 'Promo code';

  @override
  String get benefitFreeDelivery => 'Free delivery';

  @override
  String get back => 'Back';

  @override
  String get requiredField => 'Required';

  @override
  String get search => 'Search';

  @override
  String get searchHint => 'Search...';

  @override
  String get searchNoResults => 'No results found';

  @override
  String get searchNoResultsMessage =>
      'Try a different search term or browse categories.';

  @override
  String get sortBy => 'Sort by';

  @override
  String get sortByDistance => 'Distance';

  @override
  String get sortByRating => 'Rating';

  @override
  String get sortByPrice => 'Price';

  @override
  String get popular => 'Popular';

  @override
  String get restaurants => 'Restaurants';

  @override
  String get grocery => 'Grocery';

  @override
  String get supermarket => 'Supermarket';

  @override
  String get fruits => 'Fruits & Veggies';

  @override
  String get meat => 'Meat & Poultry';

  @override
  String get seafood => 'Seafood';

  @override
  String get bakery => 'Bakery';

  @override
  String get sweets => 'Sweets & Desserts';

  @override
  String get flowers => 'Flowers & Gifts';

  @override
  String get clothing => 'Clothing';

  @override
  String get shoes => 'Shoes';

  @override
  String get electronics => 'Electronics';

  @override
  String get mobile => 'Mobile Phones';

  @override
  String get furniture => 'Furniture';

  @override
  String get fashion => 'Fashion';

  @override
  String get appliances => 'Home Appliances';

  @override
  String get homeServices => 'Home Services';

  @override
  String get cafe => 'Cafés & Drinks';

  @override
  String get petShop => 'Pet Shops';

  @override
  String get fitness => 'Fitness & Gyms';

  @override
  String get gas => 'Gas Stations';

  @override
  String get carwash => 'Car Wash';

  @override
  String get delivery => 'Delivery';

  @override
  String get offers => 'Offers';

  @override
  String get recommended => 'Recommended';

  @override
  String get nearby => 'Nearby';

  @override
  String get recentOrders => 'Recent Orders';

  @override
  String get viewAll => 'View All';

  @override
  String get mainCategories => 'Main Categories';

  @override
  String get discoverNearby => 'Discover Around You';

  @override
  String get homeHeadline => 'Delwaqty .. everything you need';

  @override
  String get homeHeadlineSub => 'Restaurants • stores • services .. and more';

  @override
  String get discoverBest => 'Discover the best';

  @override
  String get nearbySubtitle => 'Best options near your location';

  @override
  String get closest => 'Nearest';

  @override
  String get topRated => 'Top Rated';

  @override
  String get egyptStatementTitle => 'Egypt';

  @override
  String get egyptStatementTagline => 'Always moving the world forward';

  @override
  String get greetingSubtitle =>
      'Always with you ... all your needs in one place';

  @override
  String get addToCart => 'Add to Cart';

  @override
  String get cart => 'Cart';

  @override
  String get checkout => 'Checkout';

  @override
  String get placeOrder => 'Place Order';

  @override
  String get orderPlaced => 'Order Placed!';

  @override
  String get orderTracking => 'Order Tracking';

  @override
  String get orderHistory => 'Order History';

  @override
  String get myOrders => 'My Orders';

  @override
  String get deliveryAddress => 'Delivery Address';

  @override
  String get paymentMethod => 'Payment method';

  @override
  String get orderSummary => 'Order Summary';

  @override
  String get subtotal => 'Subtotal';

  @override
  String get deliveryFee => 'Delivery Fee';

  @override
  String get tax => 'Tax';

  @override
  String get total => 'Total';

  @override
  String get estimatedTime => 'Estimated Time';

  @override
  String get estimatedArrival => 'Estimated Arrival';

  @override
  String get minutes => 'min';

  @override
  String get orderStatus => 'Order status';

  @override
  String get deliveryStatus => 'Delivery status';

  @override
  String get driverAssignedPending => 'Driver will be assigned soon';

  @override
  String get driverSearchRetried => 'Searching for a driver again';

  @override
  String get dispatchStuckMessage =>
      'No driver accepted yet. Make sure you have an internet connection and try again.';

  @override
  String get deliveryAddressNotFound =>
      'Could not find this address. Please enter a more specific address.';

  @override
  String get loginRequired => 'Please log in first';

  @override
  String get thisDevice => 'This device';

  @override
  String get accountDeletionInfo =>
      'You have been signed out. If account deletion fails, contact us at delwaqty.app@gmail.com';

  @override
  String get emptyCart => 'Your cart is empty';

  @override
  String get emptyCartMessage =>
      'Add items from restaurants and shops to get started.';

  @override
  String get clearCart => 'Clear Cart';

  @override
  String get browseMerchants => 'Browse Merchants';

  @override
  String get proceedToCheckout => 'Proceed to Checkout';

  @override
  String get noOrders => 'No orders yet';

  @override
  String get noOrdersMessage => 'Your order history will appear here.';

  @override
  String get categoriesTitle => 'Categories';

  @override
  String get workingHours => 'Working Hours';

  @override
  String get deliveryTime => 'Delivery Time';

  @override
  String get rating => 'Rating';

  @override
  String get reviews => 'Reviews';

  @override
  String get menu => 'Menu';

  @override
  String get details => 'Details';

  @override
  String get gallery => 'Gallery';

  @override
  String get offersTab => 'Offers';

  @override
  String get branches => 'Branches';

  @override
  String get addBranch => 'Add Branch';

  @override
  String get branchName => 'Branch Name';

  @override
  String get phone => 'Phone';

  @override
  String get address => 'Address';

  @override
  String get selectBranch => 'Select Branch';

  @override
  String get applyCoupon => 'Apply Coupon';

  @override
  String get couponCode => 'Coupon Code';

  @override
  String get removeCoupon => 'Remove Coupon';

  @override
  String get couponApplied => 'Coupon applied!';

  @override
  String get couponInvalid => 'Invalid coupon code';

  @override
  String get quantity => 'Quantity';

  @override
  String get specialInstructions => 'Special Instructions';

  @override
  String get specialInstructionsHint => 'Any allergies or preferences?';

  @override
  String get orderConfirmed => 'Order Confirmed';

  @override
  String get orderConfirmedMessage =>
      'Your order has been confirmed and the merchant is preparing it.';

  @override
  String get preparing => 'Preparing';

  @override
  String get ready => 'Ready';

  @override
  String get outForDelivery => 'Out for Delivery';

  @override
  String get delivered => 'Delivered';

  @override
  String get cancelled => 'Cancelled';

  @override
  String get rateOrder => 'Rate Order';

  @override
  String get reorder => 'Reorder';

  @override
  String get callDriver => 'Call Driver';

  @override
  String get chatDriver => 'Chat with Driver';

  @override
  String get shareLocation => 'Share Location';

  @override
  String get thankYou => 'Thank You!';

  @override
  String get orderSuccessMessage =>
      'Your order has been placed successfully. You can track it in real-time.';

  @override
  String get backToHome => 'Back to Home';

  @override
  String get trackYourOrder => 'Track Your Order';

  @override
  String get itemAddedToCart => 'Item added to cart';

  @override
  String get viewCart => 'View Cart';

  @override
  String get selectDeliveryAddress => 'Delivery address';

  @override
  String get addNewAddress => 'Add New Address';

  @override
  String get addressLabel => 'Label (e.g. Home)';

  @override
  String get addressLocationRequired =>
      'Pick the location on the map to save this address.';

  @override
  String get addressSaved => 'Address saved.';

  @override
  String get savedAddresses => 'Saved Addresses';

  @override
  String get myAddresses => 'My Addresses';

  @override
  String get addAddress => 'Add address';

  @override
  String get addressLabelHint => 'Name (Home, Work...)';

  @override
  String get setAsDefaultAddress => 'Set as default';

  @override
  String get defaultAddressBadge => 'Default';

  @override
  String get deleteAddressConfirm => 'Delete this saved address?';

  @override
  String get addressDeleted => 'Address deleted';

  @override
  String get addressUpdated => 'Address updated';

  @override
  String get noSavedAddresses => 'No saved addresses yet';

  @override
  String get addressLine1 => 'Address Line 1';

  @override
  String get addressLine2 => 'Address Line 2';

  @override
  String get city => 'City';

  @override
  String get postalCode => 'Postal Code';

  @override
  String get cashOnDelivery => 'Cash on Delivery';

  @override
  String get cashOnDeliveryHint => 'Collected by the courier on delivery';

  @override
  String get totalIncludesDelivery => 'Total, delivery included';

  @override
  String get creditCard => 'Credit Card';

  @override
  String get digitalWallet => 'Digital Wallet';

  @override
  String get selectPaymentMethod => 'Select Payment Method';

  @override
  String get apply => 'Apply';

  @override
  String get orderDetails => 'Order Details';

  @override
  String get orderTimeline => 'Order Timeline';

  @override
  String itemCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items',
      one: '1 item',
      zero: 'No items',
    );
    return '$_temp0';
  }

  @override
  String get itemCountOther => 'items';

  @override
  String get egp => 'EGP';

  @override
  String get provTabCashier => 'Cashier';

  @override
  String get provTabMenu => 'Menu';

  @override
  String get provManageMenu => 'Manage menu';

  @override
  String get provTabItems => 'Items';

  @override
  String get provManageItems => 'Manage items';

  @override
  String get provTabTableBookings => 'Table bookings';

  @override
  String get provTabJobs => 'Jobs';

  @override
  String get provServiceRequests => 'Service requests';

  @override
  String get provTabLessonRequests => 'Lesson requests';

  @override
  String get provTabAppointments => 'Appointments';

  @override
  String get provTabMyServices => 'My services';

  @override
  String get provTabMyLessons => 'My lessons';

  @override
  String get provMyServicesPrices => 'My services & prices';

  @override
  String get provMyLessonsPrices => 'My lessons & prices';

  @override
  String get provPricesAdminManaged =>
      'Prices are set by the admin team. Contact support to change them.';

  @override
  String get provEmptyServices =>
      'No services are registered on your account yet';

  @override
  String get provEmptyLessons =>
      'No lessons are registered on your account yet';

  @override
  String get provHourlyRate => 'Hourly rate';

  @override
  String get provFixedPrice => 'Fixed price';

  @override
  String get provPriceNotSet => 'Price not set by admin yet';

  @override
  String get searchRestaurants => 'Search restaurants...';

  @override
  String get searchProducts => 'Search products...';

  @override
  String get filters => 'Filters';

  @override
  String get openNow => 'Open Now';

  @override
  String get priceRange => 'Price Range';

  @override
  String get freeDelivery => 'Free Delivery';

  @override
  String get minOrder => 'Min';

  @override
  String addMoreToReachMinOrder(String amount, String currency) {
    return 'Add $amount $currency more to reach the minimum order';
  }

  @override
  String get highestRated => 'Highest Rated';

  @override
  String get discount => 'Discount';

  @override
  String get enterCouponCode => 'Enter coupon code';

  @override
  String get resolved => 'Resolved';

  @override
  String get pending => 'Pending';

  @override
  String get confirmed => 'Confirmed';

  @override
  String get pickedUp => 'Picked Up';

  @override
  String get inTransit => 'In Transit';

  @override
  String get onboardingTitle6 => 'Shop Online';

  @override
  String get onboardingDesc6 =>
      'From groceries to electronics, fashion to furniture — shop from hundreds of stores and get fast delivery.';

  @override
  String get loginWithGoogle => 'Continue with Google';

  @override
  String get loginWithApple => 'Continue with Apple';

  @override
  String get loginWithFacebook => 'Continue with Facebook';

  @override
  String get loginWithPhone => 'Continue with Phone';

  @override
  String get orContinueWith => 'Or continue with';

  @override
  String get agreementPrefix => 'By continuing, you agree to our ';

  @override
  String get termsOfService => 'Terms of Service';

  @override
  String get and => ' and ';

  @override
  String get privacyPolicy => 'Privacy Policy';

  @override
  String get superAppTagline => 'Your everyday super app';

  @override
  String get allServicesInOneApp => 'All services in one app';

  @override
  String get fastDelivery => 'Fast Delivery';

  @override
  String get fastDeliveryDesc => 'Get your orders delivered in minutes';

  @override
  String get trustedMerchants => 'Trusted Merchants';

  @override
  String get trustedMerchantsDesc => 'Only verified and top-rated stores';

  @override
  String get liveTracking => 'Live Tracking';

  @override
  String get liveTrackingDesc => 'Track your orders in real-time';

  @override
  String get guestMode => 'Guest Mode';

  @override
  String get guestModeHint =>
      'Sign in to access your orders, favorites, and profile.';

  @override
  String get noResults => 'No results found';

  @override
  String get errorLoading => 'Something went wrong. Please try again.';

  @override
  String get nearbyEmptyHint =>
      'No merchants found nearby. Try expanding your search.';

  @override
  String get nearbyServiceEmptyHint =>
      'No service providers nearby. Try expanding your search.';

  @override
  String homeDistanceKm(String km) {
    return '$km km';
  }

  @override
  String homeDistanceMeters(String m) {
    return '$m m';
  }

  @override
  String get homeNearbyWidened =>
      'Not many places close by, so these are the nearest.';

  @override
  String get checkYourEmail => 'Check Your Email';

  @override
  String emailConfirmationSent(Object email) {
    return 'We sent a confirmation link to $email. Please check your inbox and click the link to activate your account.';
  }

  @override
  String get goToLogin => 'Go to Login';

  @override
  String get admin => 'Admin';

  @override
  String get discover => 'Discover';

  @override
  String get searchMerchantsProducts => 'Search merchants, products...';

  @override
  String get all => 'All';

  @override
  String get featured => 'Featured';

  @override
  String get allMerchants => 'All Merchants';

  @override
  String get noMerchantsFound => 'No merchants found';

  @override
  String get open => 'Open';

  @override
  String get closed => 'Closed';

  @override
  String get markAllRead => 'Mark all read';

  @override
  String get noNotifications => 'No notifications';

  @override
  String get noNotificationsMessage =>
      'You\'re all caught up! New notifications will appear here.';

  @override
  String get totalUsers => 'Total Users';

  @override
  String get totalMerchants => 'Merchants';

  @override
  String get totalOrders => 'Total Orders';

  @override
  String get revenue => 'Revenue';

  @override
  String get activeDrivers => 'Active Drivers';

  @override
  String get recentActivity => 'Recent Activity';

  @override
  String get noDataAvailable => 'No data available';

  @override
  String get noRecentActivity => 'No recent activity';

  @override
  String get errorLoadingMetrics => 'Error loading metrics';

  @override
  String get errorLoadingActivity => 'Error loading activity';

  @override
  String get userManagement => 'User Management';

  @override
  String get searchUsers => 'Search users...';

  @override
  String get addUser => 'Add Admin User';

  @override
  String get noUsersFound => 'No users found';

  @override
  String get activate => 'Activate';

  @override
  String get suspend => 'Suspend';

  @override
  String get role => 'Role';

  @override
  String get create => 'Create';

  @override
  String get orderManagement => 'Order Management';

  @override
  String get searchOrders => 'Search orders...';

  @override
  String get filterOrders => 'Filter Orders';

  @override
  String get noOrdersFound => 'No orders found';

  @override
  String get noOrdersFoundHint => 'New orders will show up here';

  @override
  String get markInTransit => 'Mark In Transit';

  @override
  String get markDelivered => 'Mark Delivered';

  @override
  String get cancelOrder => 'Cancel Order';

  @override
  String get merchantManagement => 'Merchant Management';

  @override
  String get searchMerchantsAdmin => 'Search merchants...';

  @override
  String get noMerchantsAdmin => 'No merchants found';

  @override
  String get filter => 'Filter';

  @override
  String get verify => 'Verify';

  @override
  String get setPending => 'Set Pending';

  @override
  String get platformSettings => 'Platform Settings';

  @override
  String get generalSettings => 'General Settings';

  @override
  String get supportEmail => 'Support Email';

  @override
  String get maxDriversPerZone => 'Max Drivers Per Zone';

  @override
  String get defaultDeliveryRadiusKm => 'Default max delivery radius (km)';

  @override
  String get maintenanceMode => 'Maintenance Mode';

  @override
  String get maintenanceModeDesc => 'Temporarily disable the app';

  @override
  String get saveSettings => 'Save Settings';

  @override
  String get settingsSaved => 'Settings saved';

  @override
  String get settingsFailed => 'Failed to save settings';

  @override
  String get account => 'Account';

  @override
  String get privacySecurity => 'Privacy & Security';

  @override
  String get helpCenter => 'Help Center';

  @override
  String get about => 'About';

  @override
  String get version => 'Version 1.0.0';

  @override
  String get legal => 'Legal';

  @override
  String get verified => 'Verified';

  @override
  String get riyadhSaudiArabia => 'Riyadh, Saudi Arabia';

  @override
  String get searchingForLocation => 'Searching for location...';

  @override
  String get locationUnavailable => 'Location unavailable';

  @override
  String get dineIn => 'Dine In';

  @override
  String get takeaway => 'Takeaway';

  @override
  String get reserveATable => 'Reserve a Table';

  @override
  String get noBranches => 'No branches available';

  @override
  String get primaryBranch => 'Main';

  @override
  String get distanceAway => 'away';

  @override
  String get km => 'km';

  @override
  String get prepTime => 'Prep Time';

  @override
  String avgPrepTime(Object minutes) {
    return 'Avg. $minutes min';
  }

  @override
  String opensAt(Object time) {
    return 'Opens at $time';
  }

  @override
  String closesAt(Object time) {
    return 'Closes at $time';
  }

  @override
  String get closedToday => 'Closed today';

  @override
  String get openToday => 'Open today';

  @override
  String get selectDate => 'Select Date';

  @override
  String get selectTime => 'Select Time';

  @override
  String get partySize => 'Party Size';

  @override
  String get guests => 'guests';

  @override
  String get availableSlots => 'Available Slots';

  @override
  String get noSlotsAvailable => 'No available slots for this date';

  @override
  String get confirmReservation => 'Confirm Reservation';

  @override
  String get reservationConfirmed => 'Reservation Confirmed!';

  @override
  String get reservationPending => 'Reservation Pending';

  @override
  String get reservationCancelled => 'Reservation Cancelled';

  @override
  String get cancelReservation => 'Cancel Reservation';

  @override
  String get modifyReservation => 'Modify Reservation';

  @override
  String get specialRequests => 'Special Requests';

  @override
  String get specialRequestsHint => 'Any dietary needs or seating preferences?';

  @override
  String get duration => 'Duration';

  @override
  String minutesValue(Object value) {
    return '$value min';
  }

  @override
  String get myReservations => 'My Reservations';

  @override
  String get noReservations => 'No reservations yet';

  @override
  String get noReservationsMessage =>
      'Book a table at your favorite restaurant.';

  @override
  String get upcomingReservations => 'Upcoming';

  @override
  String get pastReservations => 'Past';

  @override
  String get activeOffers => 'Active Offers';

  @override
  String get noOffersAvailable => 'No offers available';

  @override
  String validUntil(Object date) {
    return 'Valid until $date';
  }

  @override
  String minOrderRequired(Object amount, Object currency) {
    return 'Min. order $amount $currency';
  }

  @override
  String get useOffer => 'Use Offer';

  @override
  String get offerExpired => 'Offer expired';

  @override
  String get automaticOffers => 'Auto-applied Offers';

  @override
  String percentageOff(Object value) {
    return '$value% off';
  }

  @override
  String fixedOff(Object amount, Object currency) {
    return '$amount $currency off';
  }

  @override
  String get deliveryZones => 'Delivery Zones';

  @override
  String get deliveryAvailableFeeAtCheckout =>
      'Delivery is available for this store — the delivery fee and time are shown at checkout';

  @override
  String get deliversTo => 'Delivers to';

  @override
  String zoneDeliveryFee(Object currency, Object fee) {
    return 'Delivery: $fee $currency';
  }

  @override
  String zoneMinOrder(Object amount, Object currency) {
    return 'Min. order: $amount $currency';
  }

  @override
  String estimatedDeliveryTime(Object minutes) {
    return '~$minutes min';
  }

  @override
  String get chooseOptions => 'Choose options';

  @override
  String get requiredOption => 'Required';

  @override
  String get optionalOption => 'Optional';

  @override
  String get selectOne => 'Select one';

  @override
  String selectUpTo(Object count) {
    return 'Select up to $count';
  }

  @override
  String additionalCost(Object amount, Object currency) {
    return '+$amount $currency';
  }

  @override
  String get searchMenu => 'Search menu...';

  @override
  String get noProductsInCategory => 'No items in this category';

  @override
  String get popularItems => 'Popular Items';

  @override
  String get mostRequested => 'Most Requested';

  @override
  String get allCategories => 'All';

  @override
  String get outOfStock => 'Out of Stock';

  @override
  String get inStock => 'In Stock';

  @override
  String get writeReview => 'Write a Review';

  @override
  String get ratingBreakdown => 'Rating Breakdown';

  @override
  String ratingBreakdownIncludesProducts(Object count) {
    return 'Includes restaurant and product reviews ($count)';
  }

  @override
  String basedOnReviews(Object count) {
    return 'Based on $count reviews';
  }

  @override
  String get noReviewsYet => 'No reviews yet';

  @override
  String get noComment => 'No comment';

  @override
  String get beTheFirst => 'Be the first to review!';

  @override
  String get yourRating => 'Your Rating';

  @override
  String get yourReview => 'Your Review';

  @override
  String get submitReview => 'Submit Review';

  @override
  String get reviewAlreadySubmitted => 'You already reviewed this order.';

  @override
  String get reviewSubmitted => 'Review submitted! Thank you.';

  @override
  String get reviewNeedsDeliveredOrder =>
      'You can rate this store after you receive your first order from it.';

  @override
  String get reviewAlreadyRatedStore => 'You\'ve already rated this store.';

  @override
  String get serviceReviewNeedsCompletedBooking =>
      'You can rate this service after your first booking is completed.';

  @override
  String get selectBranchFirst => 'Please select a branch first';

  @override
  String get today => 'Today';

  @override
  String get tomorrow => 'Tomorrow';

  @override
  String get fullMenu => 'Full Menu';

  @override
  String get viewFullMenu => 'View Full Menu';

  @override
  String get allOffers => 'All Offers';

  @override
  String get allReviews => 'All Reviews';

  @override
  String get contactInfo => 'Contact Info';

  @override
  String get directions => 'Directions';

  @override
  String get shareRestaurant => 'Share Restaurant';

  @override
  String get reportRestaurant => 'Report';

  @override
  String get merchantDashboard => 'Dashboard';

  @override
  String get overview => 'Overview';

  @override
  String get days => 'days';

  @override
  String get analytics => 'Analytics';

  @override
  String get quickActions => 'Quick Actions';

  @override
  String get todayOrders => 'Today\'s Orders';

  @override
  String get viewOrders => 'View Orders';

  @override
  String get manageProducts => 'Manage Products';

  @override
  String get createOffer => 'Create Offer';

  @override
  String get manageOffers => 'Manage Offers';

  @override
  String get yourOffers => 'Your Offers';

  @override
  String get addOffer => 'Add Offer';

  @override
  String get editOffer => 'Edit Offer';

  @override
  String get deleteOffer => 'Delete Offer';

  @override
  String get offerTitle => 'Offer Title';

  @override
  String get enterOfferTitle => 'Enter offer title';

  @override
  String get offerDescription => 'Description (optional)';

  @override
  String get enterOfferDescription => 'Enter offer description';

  @override
  String get discountType => 'Discount Type';

  @override
  String get percentage => 'Percentage';

  @override
  String get fixedAmount => 'Fixed Amount';

  @override
  String get discountValue => 'Discount Value';

  @override
  String get enterDiscountValue => 'Enter discount value';

  @override
  String get minimumOrder => 'Min. order';

  @override
  String get enterMinimumOrder => 'Enter minimum order amount';

  @override
  String get maximumDiscount => 'Maximum Discount (optional)';

  @override
  String get enterMaximumDiscount => 'Enter maximum discount';

  @override
  String get startDate => 'Start Date';

  @override
  String get endDate => 'End Date';

  @override
  String get activateOffer => 'Activate Offer';

  @override
  String get deactivateOffer => 'Deactivate Offer';

  @override
  String get confirmDeleteOffer =>
      'Are you sure you want to delete this offer?';

  @override
  String get offerCreated => 'Offer created successfully';

  @override
  String get offerUpdated => 'Offer updated successfully';

  @override
  String get offerDeleted => 'Offer deleted successfully';

  @override
  String get noOffersYet => 'No offers yet';

  @override
  String get noOffersMessage => 'Create your first offer to attract customers';

  @override
  String get searchOffers => 'Search offers...';

  @override
  String get orders => 'Orders';

  @override
  String get accepted => 'Accepted';

  @override
  String get customer => 'Customer';

  @override
  String get accept => 'Accept';

  @override
  String get reject => 'Reject';

  @override
  String get startPreparing => 'Start preparing';

  @override
  String get markReady => 'Mark Ready';

  @override
  String get editProduct => 'Edit Product';

  @override
  String get addProduct => 'Add Product';

  @override
  String get productPrice => 'Price';

  @override
  String get comparePrice => 'Old price (compare-at)';

  @override
  String get productDescription => 'Description';

  @override
  String get productCategory => 'Category';

  @override
  String get productStock => 'Stock quantity';

  @override
  String get productAvailable => 'Available to customers';

  @override
  String get productImageUrl => 'Image URL (optional)';

  @override
  String get saveProduct => 'Save Product';

  @override
  String get productSaved => 'Product saved';

  @override
  String get productSaveFailed => 'Save failed, try again';

  @override
  String get saveChanges => 'Save Changes';

  @override
  String get invalidImageUrl => 'Invalid image URL';

  @override
  String get addProductImage => 'Add product image';

  @override
  String get productName => 'Product Name';

  @override
  String get enterProductName => 'Enter product name';

  @override
  String get fieldRequired => 'This field is required';

  @override
  String get description => 'Description';

  @override
  String get enterDescription => 'Enter description';

  @override
  String get price => 'Price';

  @override
  String get invalidPrice => 'Please enter a valid price';

  @override
  String get category => 'Category';

  @override
  String get enterCategory => 'Enter category';

  @override
  String get imageUrl => 'Image URL';

  @override
  String get available => 'Available';

  @override
  String get unavailable => 'Unavailable';

  @override
  String get productAvailableHint => 'Toggle product availability';

  @override
  String get featuredProductHint => 'Show this product on the home page';

  @override
  String get productUpdated => 'Product updated successfully';

  @override
  String get productCreated => 'Product created successfully';

  @override
  String get noProductsFound => 'No products found';

  @override
  String get noResultsFound => 'No results found';

  @override
  String get deleteProduct => 'Delete Product';

  @override
  String get areYouSureYouWantToDelete => 'Are you sure you want to delete';

  @override
  String get areYouSureYouWantToLogout => 'Are you sure you want to log out?';

  @override
  String get productDeleted => 'Product deleted';

  @override
  String get reservationDetails => 'Reservation Details';

  @override
  String partyOf(Object count) {
    return 'Party of $count';
  }

  @override
  String atTime(Object time) {
    return 'at $time';
  }

  @override
  String onDate(Object date) {
    return 'on $date';
  }

  @override
  String table(Object number) {
    return 'Table $number';
  }

  @override
  String get seatInfo => 'Seating info';

  @override
  String get noItems => 'No items';

  @override
  String get addItem => 'Add item';

  @override
  String get removeItem => 'Remove';

  @override
  String maxQuantity(Object quantity) {
    return 'Max $quantity';
  }

  @override
  String minQuantity(Object quantity) {
    return 'Min $quantity';
  }

  @override
  String get monday => 'Monday';

  @override
  String get tuesday => 'Tuesday';

  @override
  String get wednesday => 'Wednesday';

  @override
  String get thursday => 'Thursday';

  @override
  String get friday => 'Friday';

  @override
  String get saturday => 'Saturday';

  @override
  String get sunday => 'Sunday';

  @override
  String get tryDifferentDate => 'Try a different date or party size.';

  @override
  String get perGuest => 'per guest';

  @override
  String get myFavorites => 'My Favorites';

  @override
  String get favoriteMerchants => 'Merchants';

  @override
  String get favoriteProviders => 'Merchants (services)';

  @override
  String get favoriteProducts => 'Products';

  @override
  String get noFavorites => 'No favorites yet';

  @override
  String get noFavoritesMessage =>
      'Tap the heart icon on any merchant or product to save it here.';

  @override
  String get noFavoriteProvidersMessage =>
      'Tap the heart on any merchant to save it here.';

  @override
  String get noFavoriteMerchantsMessage =>
      'Tap the heart on any store to save it here.';

  @override
  String get noFavoriteProductsMessage =>
      'Tap the heart on any product to save it here.';

  @override
  String get addedToFavorites => 'Added to favorites';

  @override
  String get removedFromFavorites => 'Removed from favorites';

  @override
  String get favoritesTab => 'Favorites';

  @override
  String get noGalleryImages => 'No gallery images available yet.';

  @override
  String get addOns => 'Add-ons';

  @override
  String get orderCompletedTitle => 'Order Placed!';

  @override
  String get orderCompletedMessage =>
      'Your order has been placed successfully. You can track it in real-time.';

  @override
  String estimatedArrivalTime(Object minutes) {
    return 'Estimated arrival: $minutes min';
  }

  @override
  String get glassCardLabel => 'Glass Card';

  @override
  String get skeletonLoading => 'Loading...';

  @override
  String get menuCategories => 'Categories';

  @override
  String get popularFirst => 'Popular First';

  @override
  String get priceLowToHigh => 'Price: Low to High';

  @override
  String get priceHighToLow => 'Price: High to Low';

  @override
  String get filterByCategory => 'Filter by category';

  @override
  String itemAddedToCartSuccess(Object name) {
    return '$name added to cart';
  }

  @override
  String get viewFullMenuHint => 'Browse the complete menu';

  @override
  String get restaurantGallery => 'Restaurant Gallery';

  @override
  String get shareThisRestaurant => 'Share this restaurant with friends';

  @override
  String get reportIssue => 'Report an Issue';

  @override
  String get callRestaurant => 'Call Restaurant';

  @override
  String get wallet => 'Wallet';

  @override
  String get availableBalance => 'Available Balance';

  @override
  String get topUp => 'Top Up';

  @override
  String get transactions => 'Transactions';

  @override
  String get recentTransactions => 'Recent transactions';

  @override
  String get noTransactions => 'No transactions yet';

  @override
  String get topUpToGetStarted => 'Top up your wallet to get started';

  @override
  String get walletNoActivity => 'Your wallet has no activity yet.';

  @override
  String get selectAmount => 'Select Amount';

  @override
  String get bankTransfer => 'Bank Transfer';

  @override
  String get confirmTopUp => 'Confirm Top Up';

  @override
  String get loginToViewWallet => 'Please log in to view your wallet';

  @override
  String get loginToViewFavorites => 'Please log in to view your favorites';

  @override
  String get loginToViewReservations =>
      'Please log in to view your reservations';

  @override
  String get loginToViewServiceBookings =>
      'Please log in to view your service bookings';

  @override
  String get loginToViewOrders => 'Please log in to view your orders';

  @override
  String get loginToViewAddresses =>
      'Please log in to view your saved addresses';

  @override
  String get driverDashboard => 'Dashboard';

  @override
  String get deliveryAccess => 'Your Access';

  @override
  String get deliveryAccessSubtitle => 'Delivery operational profile';

  @override
  String get accessManagedInAdmin =>
      'Role and permission administration is managed in Delwaqty Admin.';

  @override
  String get ownerFullControl => 'Owner - full Delivery operational control.';

  @override
  String get accessRole => 'Current role';

  @override
  String get accessStatus => 'Status';

  @override
  String get accessUnavailable => 'Access details are unavailable right now.';

  @override
  String get online => 'Online';

  @override
  String get offline => 'Offline';

  @override
  String get totalDeliveries => 'Total Deliveries';

  @override
  String get earnings => 'Earnings';

  @override
  String get vehicleInfo => 'Vehicle Info';

  @override
  String get availableDeliveries => 'Available Deliveries';

  @override
  String get todayRevenue => 'Today\'s Revenue';

  @override
  String get pendingOrders => 'Pending Orders';

  @override
  String get inProgress => 'In Progress';

  @override
  String fieldRequiredWithName(Object field) {
    return '$field is required';
  }

  @override
  String get emailRequired => 'Email is required';

  @override
  String get emailInvalid => 'Enter a valid email address';

  @override
  String get phoneRequired => 'Phone number is required';

  @override
  String get phoneInvalid => 'Enter a valid phone number';

  @override
  String get passwordRequired => 'Password is required';

  @override
  String get passwordTooShort => 'Password must be at least 8 characters';

  @override
  String fieldMustBeAtLeast(Object field, Object min) {
    return '$field must be at least $min characters';
  }

  @override
  String fieldMustBeAtMost(Object field, Object max) {
    return '$field must be at most $max characters';
  }

  @override
  String get passwordsDoNotMatch => 'Passwords do not match';

  @override
  String get security => 'Security';

  @override
  String get privacy => 'Privacy';

  @override
  String get changePassword => 'Change Password';

  @override
  String get loginActivity => 'Login Activity';

  @override
  String get dataPrivacy => 'Data & Privacy';

  @override
  String get locationSharing => 'Location Sharing';

  @override
  String get notificationPreferences => 'Notification Preferences';

  @override
  String get sharePhoneWithCaptain => 'Share my number with the captain';

  @override
  String get sharePhoneWithCaptainSubtitle =>
      'Off by default. Turn it on to show your number to the captain and the store while an order is on the way.';

  @override
  String get phoneShareTitle => 'Share your number with the captain?';

  @override
  String get phoneShareBody =>
      'The captain can call you if they cannot find the address. We share it for this order only.';

  @override
  String get phoneShareAction => 'Share my number';

  @override
  String get phoneShareNotNow => 'Not now';

  @override
  String get phoneShareDone =>
      'Your number is shared with the captain for this order.';

  @override
  String get captainSharePhoneSetting => 'Share my number with the customer';

  @override
  String get captainSharePhoneSettingSubtitle =>
      'Off by default. Turn it on to show your number to the customer while you are delivering.';

  @override
  String get captainPhoneShareTitle => 'Share your number with the customer?';

  @override
  String get captainPhoneShareBody =>
      'They can call you if they cannot find the pickup. We share it for this order only.';

  @override
  String get captainPhoneShareDone =>
      'Your number is shared with the customer for this order.';

  @override
  String get currentLocation => 'Current Location';

  @override
  String get whereTo => 'Where to?';

  @override
  String get work => 'Work';

  @override
  String get economy => 'Economy';

  @override
  String get comfort => 'Comfort';

  @override
  String get premium => 'Premium';

  @override
  String get rateDriverPrompt => 'How was your driver?';

  @override
  String get addFeedback => 'Add your feedback...';

  @override
  String get submitRating => 'Submit Rating';

  @override
  String get pickup => 'Pickup';

  @override
  String get dropoff => 'Dropoff';

  @override
  String get distance => 'Distance';

  @override
  String get time => 'Time';

  @override
  String get type => 'Type';

  @override
  String get close => 'Close';

  @override
  String get driverArriving => 'Driver is arriving';

  @override
  String get arrived => 'Arrived';

  @override
  String get driverEnRoute => 'Driver is en route';

  @override
  String get cancelReasonWrongAddress => 'Wrong address entered';

  @override
  String get cancelReasonChangedMind => 'Changed my mind';

  @override
  String get cancelReasonDriverDelay => 'Driver is taking too long';

  @override
  String get cancelReasonOther => 'Other reason';

  @override
  String get cheapest => 'Cheapest';

  @override
  String get medium => 'Medium-sized car';

  @override
  String get luxury => 'Luxury car';

  @override
  String get enterDestination => 'Enter destination address';

  @override
  String get savedPlace => 'Saved place';

  @override
  String get setDestination => 'Set Destination';

  @override
  String get destination => 'Destination';

  @override
  String get matched => 'Driver Matched';

  @override
  String get pleaseLogIn => 'Please log in';

  @override
  String errorWithMessage(Object message) {
    return 'Error: $message';
  }

  @override
  String get becomeADriver => 'Become a Driver';

  @override
  String get joinFleetSubtitle => 'Join our fleet and start earning';

  @override
  String get registerNow => 'Register Now';

  @override
  String get notSet => 'Not set';

  @override
  String get clear => 'Clear';

  @override
  String get dateOfBirth => 'Date of birth';

  @override
  String get dateOfBirthPrivacy =>
      'Your date of birth is private. It is only used to grant birthday rewards and is never shown to other users.';

  @override
  String get verificationRejectedTitle => 'Verification rejected';

  @override
  String get verificationRejectedMessage =>
      'Your registration documents were rejected. Please contact support for help or try registering again.';

  @override
  String verificationRejectionReason(Object reason) {
    return 'Reason: $reason';
  }

  @override
  String get verificationRejectReasonTitle => 'Reason for rejection';

  @override
  String get verificationRejectReasonHint =>
      'Required. This will be shown to the member.';

  @override
  String get reapplyVerification => 'Re-apply';

  @override
  String get reapplyVerificationConfirmation => 'Re-apply with new documents?';

  @override
  String get reapplyVerificationSuccess =>
      'Verification resubmitted for review';

  @override
  String get verificationReapplyFailed =>
      'Failed to resubmit verification. Please try again.';

  @override
  String get noDeliveriesAvailable => 'No deliveries available';

  @override
  String get enterValidAmount => 'Enter a valid amount greater than zero';

  @override
  String get topUpSuccessful => 'Top-up successful';

  @override
  String topUpFailed(Object error) {
    return 'Top-up failed: $error';
  }

  @override
  String get applePay => 'Apple Pay';

  @override
  String get noTrackingData => 'No tracking data';

  @override
  String get trackingUpdatesHint => 'Tracking updates will appear here.';

  @override
  String get user => 'User';

  @override
  String get justNow => 'Just now';

  @override
  String get currencySymbol => 'EGP';

  @override
  String amountWithCurrency(Object amount, Object currency) {
    return '$amount $currency';
  }

  @override
  String get goOnline => 'Go Online';

  @override
  String get goOffline => 'Go Offline';

  @override
  String get youAreOnline => 'You are online';

  @override
  String get youAreOffline => 'You are offline';

  @override
  String get arrivedAtPickup => 'Arrived at pickup';

  @override
  String get waitingForPassenger => 'Waiting for customer';

  @override
  String get enterPickupOtp => 'Enter pickup code';

  @override
  String get otpVerification => 'Verification code';

  @override
  String get invalidOtp => 'Invalid code';

  @override
  String get todayEarnings => 'Today';

  @override
  String get weeklyEarnings => 'This Week';

  @override
  String get monthlyEarnings => 'This Month';

  @override
  String get withdraw => 'Withdraw';

  @override
  String get withdrawRequest => 'Withdraw Request';

  @override
  String get bonuses => 'Bonuses';

  @override
  String get driverDocuments => 'Documents';

  @override
  String get drivingLicense => 'Driving License';

  @override
  String get vehicleRegistration => 'Vehicle Registration';

  @override
  String get identityDocument => 'Identity Document';

  @override
  String get uploadDocument => 'Upload Document';

  @override
  String get verificationPending => 'Pending';

  @override
  String get rejected => 'Rejected';

  @override
  String get deliveryHub => 'Delivery Hub';

  @override
  String get vehicleManagement => 'Vehicle Management';

  @override
  String get addVehicle => 'Add Vehicle';

  @override
  String get vehicleModel => 'Vehicle Model';

  @override
  String get vehiclePlateLabel => 'Plate Number';

  @override
  String get vehicleColorLabel => 'Color';

  @override
  String get searchingForDriver => 'Searching for a nearby driver...';

  @override
  String get driverOnTheWay => 'Driver is on the way';

  @override
  String get driverArrived => 'Your driver has arrived';

  @override
  String get distanceLabel => 'Distance';

  @override
  String get minutesShort => 'min';

  @override
  String get kmShort => 'km';

  @override
  String get savedPlaces => 'Saved Places';

  @override
  String get addHome => 'Add Home';

  @override
  String get addWork => 'Add Work';

  @override
  String get homeAddress => 'Home';

  @override
  String get workAddress => 'Work';

  @override
  String get favoritePlaces => 'Favorite Places';

  @override
  String get searchDestination => 'Where to?';

  @override
  String get confirmPickup => 'Confirm Pickup';

  @override
  String get promoCode => 'Promo code';

  @override
  String get applyPromo => 'Apply';

  @override
  String get promoApplied => 'Promo applied';

  @override
  String get promoInvalid => 'Invalid promo code';

  @override
  String get copyCode => 'Copy code';

  @override
  String get codeCopied => 'Code copied!';

  @override
  String get dataExported => 'Your data has been copied to the clipboard';

  @override
  String get cash => 'Cash';

  @override
  String get card => 'Card';

  @override
  String get rateYourDriver => 'Rate your driver';

  @override
  String get complaint => 'Complaint';

  @override
  String get fileComplaint => 'File a Complaint';

  @override
  String get support => 'Support';

  @override
  String get favoriteDrivers => 'Favorite Drivers';

  @override
  String daysAgo(Object count) {
    return '${count}d ago';
  }

  @override
  String hoursAgo(Object count) {
    return '${count}h ago';
  }

  @override
  String minutesAgo(Object count) {
    return '${count}m ago';
  }

  @override
  String get weekdayMon => 'Mon';

  @override
  String get weekdayTue => 'Tue';

  @override
  String get weekdayWed => 'Wed';

  @override
  String get weekdayThu => 'Thu';

  @override
  String get weekdayFri => 'Fri';

  @override
  String get weekdaySat => 'Sat';

  @override
  String get weekdaySun => 'Sun';

  @override
  String get comingSoon => 'Coming soon';

  @override
  String get builtWithLove => 'Built with love by the Delwaqty team';

  @override
  String get dataCreditsTitle => 'Data credits';

  @override
  String get dataCreditsBody =>
      'Boundaries and place names: OCHA COD-AB Egypt (CC BY-IGO)\nPlace names: GeoNames (CC BY 4.0) and OpenStreetMap contributors (ODbL)';

  @override
  String get pageNotFound => 'Page not found';

  @override
  String get driverFound => 'Driver found!';

  @override
  String get noDriversFound =>
      'No drivers available nearby. Please try again shortly.';

  @override
  String get pickupCode => 'Pickup code';

  @override
  String get shareCodeWithDriver =>
      'Share this code with your driver at pickup';

  @override
  String get luggage => 'Luggage';

  @override
  String get choosePayment => 'Payment method';

  @override
  String get promoRemoved => 'Promo removed';

  @override
  String get confirmDestination => 'Confirm destination';

  @override
  String get waitingForAcceptance => 'Contacting nearby drivers...';

  @override
  String driversNearby(Object count) {
    return '$count drivers nearby';
  }

  @override
  String get yourDriver => 'Your driver';

  @override
  String get vehicleDetails => 'Vehicle details';

  @override
  String arrivesInMinutes(Object minutes) {
    return 'Arrives in $minutes min';
  }

  @override
  String get loadingMap => 'Loading map...';

  @override
  String seatsAndBags(Object bags, Object seats) {
    return '$seats seats, $bags bags';
  }

  @override
  String seatsOnly(Object seats) {
    return '$seats seats';
  }

  @override
  String get documents => 'Documents';

  @override
  String get performance => 'Performance';

  @override
  String get ratings => 'Ratings';

  @override
  String get navigate => 'Navigate';

  @override
  String get arrive => 'Arrive';

  @override
  String get incomingRequest => 'Incoming ride request';

  @override
  String get estimatedEarnings => 'Estimated earnings';

  @override
  String get acceptanceRate => 'Acceptance rate';

  @override
  String get pendingWithdrawals => 'Pending withdrawals';

  @override
  String get withdrawFunds => 'Withdraw funds';

  @override
  String get requestWithdrawal => 'Request withdrawal';

  @override
  String get withdrawalRequested => 'Withdrawal requested';

  @override
  String get earningsCredited => 'Earnings credited';

  @override
  String get waitingForRides => 'Waiting for delivery requests';

  @override
  String get goOnlineToReceive => 'Go online to receive ride requests';

  @override
  String get arrivingAtPickup => 'Head to pickup';

  @override
  String get enterOtpToStart =>
      'Enter the customer\'s code to start the delivery';

  @override
  String get confirmArrival => 'I have arrived';

  @override
  String get away => 'away';

  @override
  String get plateNumber => 'Plate number';

  @override
  String get vehicleMake => 'Make';

  @override
  String get phoneNumber => 'Phone number';

  @override
  String get seats => 'Seats';

  @override
  String get withdrawalMethod => 'Withdrawal method';

  @override
  String get minimumFareNotMet => 'Minimum delivery amount not met';

  @override
  String get amountExceedsBalance => 'Amount exceeds balance';

  @override
  String get enterAmount => 'Enter amount';

  @override
  String get earningsHistory => 'Earnings history';

  @override
  String get trip => 'Trip';

  @override
  String get bonus => 'Bonus';

  @override
  String get withdrawalType => 'Withdrawal';

  @override
  String get adjustment => 'Adjustment';

  @override
  String get driverBusy => 'You already have an active trip';

  @override
  String get done => 'Done';

  @override
  String get recentSearches => 'Recent';

  @override
  String get favorites => 'Favorites';

  @override
  String get airport => 'Airport';

  @override
  String get hospital => 'Hospital';

  @override
  String get shopping => 'Shopping';

  @override
  String get more => 'More';

  @override
  String get searchResults => 'Results';

  @override
  String get searchOnMap => 'Set on map';

  @override
  String get chooseOnMap => 'Choose on map';

  @override
  String get saveThisPlace => 'Save this place';

  @override
  String get clearAll => 'Clear all';

  @override
  String get networkError => 'Network error. Check your connection.';

  @override
  String get replySent => 'Reply sent';

  @override
  String get updatedSuccessfully => 'Updated successfully';

  @override
  String get tryAgain => 'Try again';

  @override
  String get addFavorite => 'Add favorite';

  @override
  String get removeFavorite => 'Remove';

  @override
  String get placeSaved => 'Place saved';

  @override
  String get locationServicesOff => 'Location services are off';

  @override
  String get rateLimitReached => 'Too many requests, please wait a moment';

  @override
  String get confirmLocation => 'Confirm location';

  @override
  String get setOnMap => 'Set on map';

  @override
  String get searchPlaceholderCity => 'Search for a place or address';

  @override
  String get onboardingCompleted => 'Onboarding completed';

  @override
  String get onboardingTitle => 'Delivery Registration';

  @override
  String get personalInfo => 'Personal Information';

  @override
  String get nationalId => 'National ID Number';

  @override
  String get profilePhoto => 'Profile Photo';

  @override
  String get uploadPhoto => 'Upload Photo';

  @override
  String get uploadDrivingLicense => 'Upload Driving License';

  @override
  String get uploadVehicleRegistration => 'Upload Vehicle Registration';

  @override
  String get insurance => 'Insurance';

  @override
  String get uploadInsurance => 'Upload Insurance Document';

  @override
  String get vehicleCategory => 'Vehicle Category';

  @override
  String get vehicleTukTuk => 'Tuk Tuk';

  @override
  String get vehicleTricycle => 'Tricycle';

  @override
  String get vehicleMotorcycle => 'Motorcycle';

  @override
  String get vehicleScooter => 'Scooter';

  @override
  String get vehicleElectricScooter => 'Electric Scooter';

  @override
  String get vehicleMiniScooter => 'Mini Scooter';

  @override
  String get vehicleBicycle => 'Bicycle';

  @override
  String get vehicleCar => 'Car';

  @override
  String get vehicleVan => 'Van';

  @override
  String get vehiclePickup => 'Pickup';

  @override
  String get vehicleLightTransport => 'Light Transport';

  @override
  String get vehicleYear => 'Vehicle Year';

  @override
  String get vehicleColor => 'Vehicle Color';

  @override
  String get next => 'Next';

  @override
  String get previous => 'Previous';

  @override
  String get submitRegistration => 'Submit Registration';

  @override
  String get registrationSubmitted => 'Registration submitted successfully';

  @override
  String get registrationPendingApproval =>
      'Your registration is pending admin approval';

  @override
  String get editVehicle => 'Edit Vehicle';

  @override
  String get vehicleActive => 'Active';

  @override
  String get vehicleInactive => 'Inactive';

  @override
  String get vehicleVerified => 'Verified';

  @override
  String get vehicleNotVerified => 'Not Verified';

  @override
  String get noVehicles => 'No vehicles registered yet';

  @override
  String get documentManagement => 'Document Management';

  @override
  String get vehiclePhoto => 'Vehicle Photo';

  @override
  String get documentPending => 'Pending Review';

  @override
  String get documentVerified => 'Verified';

  @override
  String get documentRejected => 'Rejected';

  @override
  String get noDocuments => 'No documents uploaded yet';

  @override
  String get replaceDocument => 'Replace Document';

  @override
  String get expiresOn => 'Expires on';

  @override
  String get rejectionReason => 'Rejection reason';

  @override
  String get walletBreakdown => 'Wallet Breakdown';

  @override
  String get bonusBalance => 'Bonuses';

  @override
  String get incentiveBalance => 'Incentives';

  @override
  String get totalWithdrawn => 'Total Withdrawn';

  @override
  String get cancellationRate => 'Cancellation Rate';

  @override
  String stepOf(Object current, Object total) {
    return 'Step $current of $total';
  }

  @override
  String get tapToUpload => 'Tap to upload';

  @override
  String get uploadComingSoon => 'Upload functionality will be available soon';

  @override
  String get tawsila => 'Ride';

  @override
  String get tawsilaDesc => 'Book your ride anytime';

  @override
  String get directDelivery => 'Direct Delivery';

  @override
  String get whereToDeliver => 'Where to deliver?';

  @override
  String get pickupFrom => 'Pick up from?';

  @override
  String get describeYourOrder => 'Describe your order';

  @override
  String get requestDelivery => 'Request Delivery';

  @override
  String get superAdmin => 'SuperAdmin';

  @override
  String get deliverTo => 'Deliver to';

  @override
  String get setMyLocation => 'Set my location';

  @override
  String get placeDescription => 'Describe the location or landmark';

  @override
  String get placeDescriptionHint =>
      'Example: Next to the supermarket, building 5, apartment 3';

  @override
  String get customerPhone => 'Phone number';

  @override
  String get customerPhoneHint => 'Your phone number for the driver';

  @override
  String get saveNumber => 'Save number';

  @override
  String get numberSaved => 'Phone number saved';

  @override
  String get shoppingList => 'Shopping List';

  @override
  String get itemName => 'Item name';

  @override
  String get itemPrice => 'Estimated price';

  @override
  String get itemQuantity => 'Quantity';

  @override
  String get approvePurchase => 'Approve Purchase';

  @override
  String get rejectPurchase => 'Reject';

  @override
  String get totalCost => 'Total Cost';

  @override
  String get serviceFee => 'Service Fee';

  @override
  String get grandTotal => 'Grand Total';

  @override
  String get invoice => 'Invoice';

  @override
  String get invoiceDetails => 'Invoice Details';

  @override
  String get previousOrders => 'My Previous Orders';

  @override
  String get noPreviousOrders => 'No previous orders yet';

  @override
  String get priceListReceived => 'Price list received';

  @override
  String get priceListDescription => 'Please review the costs and approve';

  @override
  String get orderItems => 'Order Items';

  @override
  String get priceBreakdown => 'Price Breakdown';

  @override
  String get deliveryCostLabel => 'Delivery';

  @override
  String get serviceFeeLabel => 'Service';

  @override
  String get errorLoadingData => 'Error loading data';

  @override
  String get family => 'Family';

  @override
  String get friend => 'Friend';

  @override
  String get colleague => 'Colleague';

  @override
  String get other => 'Other';

  @override
  String get call => 'Call';

  @override
  String get pushNotification => 'Push';

  @override
  String get both => 'Both';

  @override
  String get deleteContact => 'Delete Contact';

  @override
  String deleteContactConfirmation(Object name) {
    return 'Delete $name from your trusted contacts?';
  }

  @override
  String get editContact => 'Edit Contact';

  @override
  String get name => 'Name';

  @override
  String get emailOptional => 'Email (optional)';

  @override
  String get relationship => 'Relationship';

  @override
  String get notificationMethod => 'Notification method';

  @override
  String get notificationsDisabled => 'Disabled';

  @override
  String get editLabel => 'Edit';

  @override
  String get saveLabel => 'Save';

  @override
  String get deleteLabel => 'Delete';

  @override
  String get unitKg => 'Kg';

  @override
  String get unitPiece => 'Piece';

  @override
  String get unitNone => 'None';

  @override
  String get pieceUnitBox => 'Box';

  @override
  String get pieceUnitCarton => 'Carton';

  @override
  String get pieceUnitLiter => 'Liter';

  @override
  String get selectUnit => 'Unit';

  @override
  String get weightNone => 'No fraction';

  @override
  String get weightQuarter => 'Quarter kg';

  @override
  String get weightHalf => 'Half kg';

  @override
  String get weightThird => 'Third kg';

  @override
  String get weightThreeQuarters => 'Three-quarters kg';

  @override
  String get weightEighth => 'Eighth kg';

  @override
  String get weightFifth => 'Fifth kg';

  @override
  String get weightBundle => 'Bundle';

  @override
  String get gettingLocation => 'Getting location...';

  @override
  String get locationError => 'Could not get your location';

  @override
  String get accuracyInsufficient =>
      'Current accuracy is insufficient (1 m required). Move near a window or go to an open area and try again.';

  @override
  String get improvingAccuracy => 'Improving location accuracy...';

  @override
  String get retryLocation => 'Retry';

  @override
  String get retryNow => 'Retry now';

  @override
  String get trackingNotFound =>
      'Delivery not found. It may have been cancelled or hidden.';

  @override
  String get trackingLoadTimeout =>
      'Still loading the delivery. Check your connection and try again.';

  @override
  String get yesterday => 'Yesterday';

  @override
  String get arabicLanguageName => 'العربية';

  @override
  String get englishLanguageName => 'English';

  @override
  String get arabicAbbreviation => 'عربي';

  @override
  String get englishAbbreviation => 'EN';

  @override
  String get aboutDescription =>
      'Delwaqty is your all-in-one services and delivery platform. We connect you with the best restaurants and stores in your area for fast and reliable service.';

  @override
  String get supportEmailAddress => 'support@delwaqty.com';

  @override
  String get driverManagement => 'Delivery Management';

  @override
  String get active => 'Active';

  @override
  String get accountDeactivated => 'Deactivated';

  @override
  String get searchDrivers => 'Search by name or phone...';

  @override
  String get noAdminDriversFound => 'No drivers found';

  @override
  String get noDriversMatch => 'No drivers match your search criteria.';

  @override
  String get suspended => 'Suspended';

  @override
  String get tripsLabel => 'trips';

  @override
  String get plateLabel => 'Plate:';

  @override
  String get searching => 'Searching';

  @override
  String get completed => 'Completed';

  @override
  String get seated => 'Seated';

  @override
  String get assigned => 'Assigned';

  @override
  String get deliveryManagement => 'Delivery Management';

  @override
  String get food => 'Food';

  @override
  String get parcel => 'Parcel';

  @override
  String get package => 'Package';

  @override
  String get noDeliveriesFound => 'No deliveries found';

  @override
  String get noDeliveriesCreated => 'No deliveries have been created yet.';

  @override
  String get noDeliveriesSelectedType =>
      'No deliveries with the selected service type.';

  @override
  String get deliveryNumber => 'Delivery #';

  @override
  String get from => 'From';

  @override
  String get to => 'To';

  @override
  String get updateStatus => 'Update Status';

  @override
  String get markPickedUp => 'Mark Picked Up';

  @override
  String get revenueOverview => 'Revenue Overview';

  @override
  String get revenueChart => 'Revenue Chart';

  @override
  String get orderTrends => 'Order Trends';

  @override
  String get zeroOrdersToday => '0 orders today';

  @override
  String get peakHours => 'Peak Hours';

  @override
  String get topMerchants => 'Top Merchants';

  @override
  String get noDataYet => 'No data yet';

  @override
  String get merchantPerformancePlaceholder =>
      'Merchant performance data will appear here.';

  @override
  String get driverPerformance => 'Delivery Performance';

  @override
  String get driverPerformancePlaceholder =>
      'Delivery performance metrics will appear here.';

  @override
  String get typeSupermarket => 'Supermarket';

  @override
  String get typeFruits => 'Fruits & Veggies';

  @override
  String get typeMeat => 'Meat & Poultry';

  @override
  String get typeSeafood => 'Seafood';

  @override
  String get typeSweets => 'Sweets';

  @override
  String get typeClothing => 'Clothing';

  @override
  String get typeShoes => 'Shoes';

  @override
  String get typeMobile => 'Mobile';

  @override
  String get typeAppliances => 'Appliances';

  @override
  String get typeCafe => 'Café';

  @override
  String get typePetShop => 'Pet Shop';

  @override
  String get typeFitness => 'Fitness';

  @override
  String get typeGas => 'Gas';

  @override
  String get typeCarwash => 'Car Wash';

  @override
  String get typePerfumes => 'Perfumes';

  @override
  String get typeAdvertising => 'Advertising & Promotion';

  @override
  String get typeSpices => 'Spices';

  @override
  String get typeDairy => 'Dairy';

  @override
  String get typeAccessories => 'Women\'s Accessories';

  @override
  String get typeButcher => 'Butcher';

  @override
  String get typeVegetables => 'Vegetables & Fruits';

  @override
  String get tosLastUpdated => 'Last updated: January 1, 2025';

  @override
  String get tosSection1Title => '1. Acceptance of Terms';

  @override
  String get tosSection1Body =>
      'By accessing or using the Delwaqty application and services, you agree to be bound by these Terms of Service. If you do not agree to these terms, please do not use our services. We reserve the right to modify these terms at any time, and continued use of the service constitutes acceptance of any changes.';

  @override
  String get tosSection2Title => '2. Service Description';

  @override
  String get tosSection2Body =>
      'Delwaqty provides an on-demand platform connecting users with local restaurants, stores, and delivery providers for food delivery, order delivery, and delivery services. We act as an intermediary between customers and service providers and do not directly provide delivery services ourselves.';

  @override
  String get tosSection3Title => '3. User Accounts';

  @override
  String get tosSection3Body =>
      'You must create an account to use Delwaqty services. You are responsible for maintaining the confidentiality of your account credentials and for all activities that occur under your account. You agree to provide accurate and complete information during registration and to keep your account information up to date. You must be at least 18 years old to create an account.';

  @override
  String get tosSection4Title => '4. Orders & Payments';

  @override
  String get tosSection4Body =>
      'When you place an order through Delwaqty, you agree to pay the total amount shown at checkout, including the item price, delivery fee, service fee, and any applicable taxes. Payments are made in cash to the delivery courier on delivery. Prices may vary based on location, demand, and promotional offers. Refunds are subject to our refund policy.';

  @override
  String get tosSection5Title => '5. Delivery & Services';

  @override
  String get tosSection5Body =>
      'Delivery and service requests are provided by independent drivers and merchants. Delwaqty facilitates the connection but is not responsible for the quality, safety, or legality of the services provided. Estimated delivery and arrival times are approximate and not guaranteed. Users must provide accurate pickup and drop-off locations.';

  @override
  String get tosSection6Title => '6. Privacy';

  @override
  String get tosSection6Body =>
      'Your use of Delwaqty is also governed by our Privacy Policy. By using our services, you consent to the collection and use of your personal information as described in the Privacy Policy. We collect data necessary to provide and improve our services, including location data for delivery services.';

  @override
  String get tosSection7Title => '7. Limitation of Liability';

  @override
  String get tosSection7Body =>
      'To the maximum extent permitted by law, Delwaqty shall not be liable for any indirect, incidental, special, or consequential damages arising out of or in connection with your use of our services. Our total liability shall not exceed the amount you paid for the specific service giving rise to the claim. We are not liable for delays, cancellations, or quality issues caused by third-party providers.';

  @override
  String get ppLastUpdated => 'Last updated: January 1, 2025';

  @override
  String get ppSection1Title => '1. Information We Collect';

  @override
  String get ppSection1Body =>
      'We collect information you provide directly, including your name, email address, phone number, payment information, and delivery addresses. We also collect device information such as your device type, operating system, and unique device identifiers. When you use our services, we automatically collect location data and usage information such as order history and preferences.';

  @override
  String get ppSection2Title => '2. How We Use Your Information';

  @override
  String get ppSection2Body =>
      'We use your information to provide, maintain, and improve our services, process transactions, send order updates and notifications, personalize your experience, detect and prevent fraud, and communicate with you about promotions and updates. We may also use aggregated and anonymized data for analytics and service improvement.';

  @override
  String get ppSection3Title => '3. Location Data';

  @override
  String get ppSection3Body =>
      'Delwaqty collects and uses your location data to provide delivery services. We access your location in the foreground when you request a service and may collect approximate location in the background for service optimization. You can control location access through your device settings, but disabling location may limit the functionality of our services.';

  @override
  String get ppSection4Title => '4. Data Sharing';

  @override
  String get ppSection4Body =>
      'We share your information with drivers and merchants only as necessary to fulfill your orders (e.g., your name and delivery address for delivery). We may share data with payment processors, cloud service providers, and analytics services. We do not sell your personal information to third parties for their marketing purposes.';

  @override
  String get ppSection5Title => '5. Data Security';

  @override
  String get ppSection5Body =>
      'We implement industry-standard security measures to protect your personal information, including encryption in transit and at rest, secure servers, and regular security audits. While we strive to protect your data, no method of electronic transmission or storage is 100% secure, and we cannot guarantee absolute security.';

  @override
  String get ppSection6Title => '6. Your Rights';

  @override
  String get ppSection6Body =>
      'You have the right to access, correct, or delete your personal information at any time through the app settings. You can also request a copy of your data, opt out of marketing communications, and control your privacy preferences. To exercise these rights, contact us at support@delwaqty.com.';

  @override
  String get ppSection7Title => '7. Children\'s Privacy';

  @override
  String get ppSection7Body =>
      'Delwaqty services are not intended for individuals under the age of 18. We do not knowingly collect personal information from children. If we become aware that a child has provided us with personal information, we will take steps to delete such information promptly.';

  @override
  String get ppSection8Title => '8. Changes to Policy';

  @override
  String get ppSection8Body =>
      'We may update this Privacy Policy from time to time to reflect changes in our practices or legal requirements. We will notify you of any material changes by posting the updated policy in the app and via email or push notification. Your continued use of the service after changes constitutes acceptance of the updated policy.';

  @override
  String get helpSection => 'Frequently Asked Questions';

  @override
  String get faqQuestion1 => 'How to place an order?';

  @override
  String get faqAnswer1 =>
      'Simply browse restaurants or stores near you, add items to your cart, confirm your delivery address, and tap Place Order. You pay in cash to the courier on delivery.';

  @override
  String get faqQuestion2 => 'How to track my order?';

  @override
  String get faqAnswer2 =>
      'Once your order is confirmed, you can track it in real-time from the Orders tab. You will see the driver location, estimated arrival time, and status updates at each step of the delivery.';

  @override
  String get faqQuestion3 => 'How to become a delivery provider?';

  @override
  String get faqAnswer3 =>
      'Tap on the Delivery Provider option in the app and complete the registration form. You will need to provide your ID, vehicle information, and driving license. After verification, you can start accepting delivery requests.';

  @override
  String get faqQuestion4 => 'How to add money to wallet?';

  @override
  String get faqAnswer4 =>
      'Go to the Wallet section from the sidebar menu and tap Top Up. Choose your preferred payment method and enter the amount. Your balance will be updated instantly after successful payment.';

  @override
  String get faqQuestion5 => 'How to contact support?';

  @override
  String get faqAnswer5 =>
      'You can reach our support team by emailing support@delwaqty.com or through the Contact Us section in the app. Our team is available 24/7 to assist you with any issues or questions.';

  @override
  String get faqQuestion6 => 'How to report a problem?';

  @override
  String get faqAnswer6 =>
      'Go to your order history, select the relevant order, and tap Report Problem. Choose the issue category, add a description, and our team will review and respond as quickly as possible.';

  @override
  String get unknown => 'Unknown';

  @override
  String get sms => 'SMS';

  @override
  String get dispatching => 'Dispatching';

  @override
  String get delivering => 'Delivering';

  @override
  String get kmUnit => 'km';

  @override
  String get kgUnit => 'kg';

  @override
  String get mockOrderConfirmed => 'Order Confirmed';

  @override
  String get mockOrderConfirmedBody =>
      'Your order from Al Baik has been confirmed and is being prepared.';

  @override
  String get mockDeliveryOnWay => 'Delivery on the Way';

  @override
  String get mockDeliveryOnWayBody =>
      'Your order from Panda Grocery is on the way. ETA: 15 min.';

  @override
  String get mockNewOffer => 'New Offer Available';

  @override
  String get mockNewOfferBody =>
      'Get 20% off your next order from selected restaurants!';

  @override
  String get mockServiceReminder => 'Service Reminder';

  @override
  String get mockServiceReminderBody =>
      'Your AC maintenance appointment is tomorrow at 10 AM.';

  @override
  String get mockWelcomeTitle => 'Welcome to Delwaqty';

  @override
  String get mockWelcomeBody =>
      'Explore restaurants, shops, and services all in one app.';

  @override
  String get driver => 'Driver';

  @override
  String get merchant => 'Merchant';

  @override
  String get merchantStaff => 'Merchant staff';

  @override
  String get owner => 'Owner';

  @override
  String get rolePortals => 'Role Portals';

  @override
  String get adminPanel => 'Admin Panel';

  @override
  String get restaurant => 'Restaurant';

  @override
  String get market => 'Market';

  @override
  String get onboarding => 'Onboarding';

  @override
  String get splash => 'Splash';

  @override
  String get auth => 'Auth';

  @override
  String get roleOwner => 'Owner';

  @override
  String get roleAdmin => 'Admin';

  @override
  String get typeRestaurant => 'Restaurant';

  @override
  String get typeGrocery => 'Grocery';

  @override
  String get typeFlowers => 'Flowers';

  @override
  String get typeBakery => 'Bakery';

  @override
  String get typeElectronics => 'Electronics';

  @override
  String get typeFurniture => 'Furniture';

  @override
  String get typeMarket => 'Market';

  @override
  String get typeFashion => 'Fashion';

  @override
  String get typeHome => 'Home';

  @override
  String get typeOther => 'Other';

  @override
  String get passwordUpdated => 'Password updated successfully';

  @override
  String get changePasswordDescription => 'Update your account password';

  @override
  String get newPassword => 'New Password';

  @override
  String get updatePassword => 'Update Password';

  @override
  String get enableTwoFactor => 'Enable Two-Factor Authentication';

  @override
  String get twoFactorDescription =>
      'Add an extra layer of security to your account';

  @override
  String get twoFactorEnabled => 'Two-factor authentication enabled';

  @override
  String get twoFactorDisabled => 'Two-factor authentication disabled';

  @override
  String get backupCodes => 'Backup Codes';

  @override
  String get backupCodesInfo => 'Generate backup codes for account recovery';

  @override
  String get authenticatorApp => 'Authenticator App';

  @override
  String get authenticatorSetup => 'Set up an authenticator app';

  @override
  String get currentTime => 'Now';

  @override
  String get currentSession => 'Current';

  @override
  String get exportMyData => 'Export My Data';

  @override
  String get exportDataDescription => 'Download a copy of your personal data';

  @override
  String get exportRequestSubmitted => 'Data export request submitted';

  @override
  String get deleteAccount => 'Delete Account';

  @override
  String get deleteAccountDescription =>
      'Permanently delete your account and data';

  @override
  String get deleteAccountConfirm =>
      'This action cannot be undone. All your data will be permanently deleted.';

  @override
  String get accountDeleted => 'Permanently deleted';

  @override
  String get dataSharing => 'Data Sharing';

  @override
  String get dataSharingDescription => 'Control how your data is shared';

  @override
  String get dataSharingInfo =>
      'Your data is only shared with merchants as needed';

  @override
  String get shareWithDriver => 'Share with Driver';

  @override
  String get shareWithDriverDescription =>
      'Allow drivers to see your location during trips';

  @override
  String get shareWithMerchant => 'Share with Merchant';

  @override
  String get shareWithMerchantDescription =>
      'Allow merchants to see your location for delivery';

  @override
  String get backgroundLocation => 'Background Location';

  @override
  String get backgroundLocationDescription =>
      'Allow location access when app is in background';

  @override
  String get backgroundLocationEnabled =>
      'Background location enabled for better service';

  @override
  String get locationPrivacyNote =>
      'Your location data is encrypted and only used to provide delivery and ride services.';

  @override
  String get deliveryUpdates => 'Delivery Updates';

  @override
  String get deliveryUpdatesDescription =>
      'Get notified about delivery status changes';

  @override
  String get chatMessages => 'Chat Messages';

  @override
  String get chatMessagesDescription =>
      'Get notified when you receive a message';

  @override
  String get promotions => 'Promotions';

  @override
  String get promotionsDescription =>
      'Receive promotional offers and discounts';

  @override
  String get securityAlerts => 'Security Alerts';

  @override
  String get securityAlertsDescription =>
      'Get notified about suspicious activity';

  @override
  String get somethingWentWrong => 'Something went wrong. Please try again.';

  @override
  String get locationPermissionRequired => 'Location permission is required';

  @override
  String get securityCenter => 'Security Center';

  @override
  String get trustedDevices => 'Trusted Devices';

  @override
  String get mainSection => 'Main';

  @override
  String get servicesSection => 'Services';

  @override
  String get servicesDirectorySubtitle => 'Services that make your day easier';

  @override
  String get servicesDirectorySearchHint => 'Search for a service...';

  @override
  String get servicesOpenNow => 'Open now';

  @override
  String get servicesClosedNow => 'Closed';

  @override
  String get servicesDirections => 'Directions';

  @override
  String get servicesCall => 'Call';

  @override
  String servicesCallWithNumber(String number) {
    return 'Call · $number';
  }

  @override
  String get servicesPharmacyPhoneNote =>
      'Prices and ordering are with the pharmacy by phone';

  @override
  String get servicesMapNote =>
      'The map is on the pharmacy card only. Everything else is a pin and an address - lighter on a weak phone.';

  @override
  String get allServices => 'All Services';

  @override
  String get providerServices => 'Services you provide';

  @override
  String get providerServicesHint =>
      'Select one or more — your services will be shown to customers';

  @override
  String get bookingServices => 'Booking Services';

  @override
  String get supportSection => 'Support';

  @override
  String get complaints => 'Complaints';

  @override
  String get complaintsManagement => 'Complaints Management';

  @override
  String get noComplaints => 'No complaints yet';

  @override
  String get noComplaintsDescription =>
      'Complaints will appear here once submitted.';

  @override
  String get submitComplaint => 'Submit a Complaint';

  @override
  String get myComplaints => 'My Complaints';

  @override
  String get suggestions => 'Suggestions';

  @override
  String get suggestionsProfileSubtitle =>
      'Share your ideas to improve the platform';

  @override
  String get newSuggestion => 'New Suggestion';

  @override
  String get mySuggestions => 'My Suggestions';

  @override
  String get noSuggestions => 'No suggestions yet';

  @override
  String get noSuggestionsDescription =>
      'Your suggestions will appear here once sent.';

  @override
  String get suggestionSubject => 'Subject';

  @override
  String get suggestionDescription => 'Write your suggestion';

  @override
  String get suggestionCategory => 'Category';

  @override
  String get suggestionCategoryGeneral => 'General';

  @override
  String get suggestionCategoryApp => 'The App';

  @override
  String get suggestionCategoryFeature => 'New Feature';

  @override
  String get suggestionCategoryPayment => 'Payment';

  @override
  String get suggestionCategoryOther => 'Other';

  @override
  String get suggestionSubmit => 'Send';

  @override
  String get suggestionSent => 'Your suggestion reached us, thank you';

  @override
  String get suggestionStatusPending => 'New';

  @override
  String get suggestionStatusReviewing => 'Under review';

  @override
  String get suggestionStatusAccepted => 'Accepted';

  @override
  String get suggestionStatusRejected => 'Rejected';

  @override
  String get suggestionStatusImplemented => 'Implemented';

  @override
  String get suggestionResolutionNote => 'Resolution note';

  @override
  String get suggestionFromApp => 'From app';

  @override
  String get suggestionAppCustomer => 'Customer';

  @override
  String get suggestionAppDriver => 'Captain';

  @override
  String get suggestionAppProvider => 'Merchant';

  @override
  String get suggestionAppAdmin => 'Admin';

  @override
  String get suggestionLinkedUrl => 'Linked issue or task (https link)';

  @override
  String get suggestionOpenLink => 'Open link';

  @override
  String get suggestionLinkInvalid =>
      'Enter a valid https link or leave it empty';

  @override
  String get suggestionLinkTooLong => 'Link must be 500 characters or fewer';

  @override
  String get suggestionSaveUnconfirmed =>
      'Couldn\'t confirm the save - it may have gone through. Check the list and try again.';

  @override
  String get adminSuggestionsTitle => 'User Suggestions';

  @override
  String get complaintType => 'Complaint Type';

  @override
  String get complaintSubmitted => 'Complaint submitted successfully';

  @override
  String get subject => 'Subject';

  @override
  String get priority => 'Priority';

  @override
  String get addAdminNote => 'Add Admin Note';

  @override
  String get addNote => 'Add Note';

  @override
  String get escalationQueueTitle => 'Escalation Queue';

  @override
  String get escalationPending => 'No escalations pending';

  @override
  String get noEscalationsDescription =>
      'Escalations will appear here once raised.';

  @override
  String get tamperAlertsTitle => 'Tamper Alerts';

  @override
  String get clientPricedSection => 'Cashier-priced lines (last 30 days)';

  @override
  String get noTamperSignals => 'No tamper signals in the last 30 days';

  @override
  String clientPricedRatioLabel(Object lines, Object pct, Object total) {
    return '$lines of $total lines priced by cashier ($pct%)';
  }

  @override
  String get bookingQuotePending => 'Price quoted on completion';

  @override
  String get finalPriceLabel => 'Final price';

  @override
  String get finalPriceRequired =>
      'Enter the final price to complete this booking';

  @override
  String get bookingErrInvalidTransition =>
      'This status change isn\'t allowed for this booking';

  @override
  String get bookingErrInvalidPrice => 'Enter a valid price greater than zero';

  @override
  String get bookingErrNotYours => 'This booking isn\'t assigned to you';

  @override
  String get bookingErrTerminal => 'This booking is already closed';

  @override
  String get myBookings => 'My Bookings';

  @override
  String get noBookingsYet => 'No bookings yet';

  @override
  String get escalationEscalate => 'Escalate';

  @override
  String get escalationReason => 'Escalation Reason';

  @override
  String get escalationReasonHint =>
      'Required. Explain why this complaint must be escalated.';

  @override
  String get escalationRequired => 'A reason is required to escalate';

  @override
  String get escalationFailed => 'Escalation failed';

  @override
  String get escalationEscalatedSuccess => 'Complaint escalated';

  @override
  String get escalationAssignedTo => 'Assigned to';

  @override
  String get escalationUnassigned => 'Unassigned';

  @override
  String get escalationScoped => 'Regional';

  @override
  String get escalationGlobal => 'Global';

  @override
  String get escalationOwnerQueue => 'Owner queue';

  @override
  String get sanctions => 'Sanctions';

  @override
  String get sanctionsManagement => 'Sanctions Management';

  @override
  String get generalPenalties => 'General Penalties';

  @override
  String get generalPenaltiesSubtitle =>
      'Penalties applied across the whole platform. Only the owner account can change them.';

  @override
  String get cancelSuspensionPenalty => 'Repeated cancellation penalty';

  @override
  String get cancelSuspensionPenaltyDescription =>
      'Suspends the customer account after the third cancellation in the same month (allowance: 2).';

  @override
  String get refusalSuspensionPenalty => 'Repeated delivery refusal penalty';

  @override
  String get refusalSuspensionPenaltyDescription =>
      'Suspends the customer account after the third delivery refusal in the same month (allowance: 2 warnings).';

  @override
  String get editPenalty => 'Edit penalty';

  @override
  String get suspensionDaysLabel => 'Suspension duration (days)';

  @override
  String get penaltyChangeReasonHint => 'Reason for change (optional)';

  @override
  String get penaltyUpdated => 'Penalty updated';

  @override
  String get ownerOnlyPenalties =>
      'The general penalties list is available to the owner account only.';

  @override
  String get invalidSuspensionDays => 'Duration must be between 1 and 365 days';

  @override
  String get noSanctions => 'No sanctions yet';

  @override
  String get noSanctionsDescription =>
      'Sanctions will appear here once issued.';

  @override
  String get activeOnly => 'Active only';

  @override
  String get fineAmount => 'Fine Amount';

  @override
  String get inactive => 'Inactive';

  @override
  String get notes => 'Notes';

  @override
  String get noActiveDrivers => 'No active drivers';

  @override
  String get noActiveDriversDescription =>
      'No drivers with recent location updates.';

  @override
  String get mapView => 'Map View';

  @override
  String get mapApiKeyRequired => 'Map API key required';

  @override
  String get activeDriversList => 'Active Drivers';

  @override
  String get supportChat => 'Support Chat';

  @override
  String get noChatRooms => 'No chat rooms';

  @override
  String get noChatRoomsDescription => 'No support chat rooms available.';

  @override
  String get chatRoom => 'Chat Room';

  @override
  String get participants => 'participants';

  @override
  String get noMessages => 'No messages yet';

  @override
  String get typeMessage => 'Type a message...';

  @override
  String get closeChat => 'Close Chat';

  @override
  String get closeChatConfirm =>
      'Are you sure you want to close this chat? The conversation history will be deleted after 7 days.';

  @override
  String get closeChatConfirmTitle => 'Close chat';

  @override
  String get chatClosed => 'This chat has been closed by the support team.';

  @override
  String get chatClosedLabel => 'Closed';

  @override
  String get sendingMedia => 'Sending media...';

  @override
  String get sendImage => 'Send Image';

  @override
  String get sendVideo => 'Send Video';

  @override
  String get sendVoiceMessage => 'Send Voice Message';

  @override
  String get voiceRecording => 'Recording... release to send';

  @override
  String get attachment => 'Attachment';

  @override
  String get voiceMessage => 'Voice message';

  @override
  String welcomeCustomerMessage(Object name) {
    return 'Welcome to Delwaqty support! I am $name from the support team and I will assist you in resolving your issue.';
  }

  @override
  String get welcomeSection => 'Support department';

  @override
  String get tapToPlay => 'Tap to play';

  @override
  String get tapToRecord => 'Hold to record';

  @override
  String get releaseToCancel => 'Release to cancel';

  @override
  String get voiceCallRequest => 'Voice call request';

  @override
  String get callAccepted => 'Call accepted';

  @override
  String get callDeclined => 'Call declined';

  @override
  String get acceptCall => 'Accept';

  @override
  String get declineCall => 'Decline';

  @override
  String get endCall => 'End call';

  @override
  String get callingLabel => 'Calling...';

  @override
  String get callInProgress => 'Call in progress';

  @override
  String get callDeclinedLabel => 'Call declined';

  @override
  String get callEndedLabel => 'Call ended';

  @override
  String get deleteChat => 'Delete Chat';

  @override
  String get deleteChatRefused =>
      'This conversation cannot be deleted: order chats are kept 30 days after closing, and deletion is limited to the owner or an admin inside their own scope. Use close instead.';

  @override
  String get deleteChatConfirmTitle => 'Delete chat?';

  @override
  String get deleteChatConfirm =>
      'This chat and all its messages will be permanently deleted.';

  @override
  String get someoneIsTyping => 'Typing...';

  @override
  String get chatSystemOwner => 'System owner';

  @override
  String get chatToday => 'Today';

  @override
  String get chatYesterday => 'Yesterday';

  @override
  String get chatSearchInChat => 'Search in chat';

  @override
  String get chatMuteNotifications => 'Mute message alerts';

  @override
  String get chatUnmuteNotifications => 'Unmute message alerts';

  @override
  String get chatSwipeToCancel => 'Swipe left to cancel';

  @override
  String get chatSwipeToCancelRtl => 'Swipe right to cancel';

  @override
  String get chatNoSearchResults => 'No messages match your search';

  @override
  String get chatMuted => 'Muted';

  @override
  String get chatMuteScope => 'Silences message alerts inside the app only';

  @override
  String get emoji => 'Emoji';

  @override
  String get openImage => 'Open image';

  @override
  String get downloadImage => 'Download';

  @override
  String get imageDownloaded => 'Saved to';

  @override
  String get tapToStop => 'Tap to stop';

  @override
  String get customerLabel => 'Customer';

  @override
  String get chatPermissions => 'Chat Permissions';

  @override
  String get chatPermissionsAdminSubtitle => 'Voice and media for all users';

  @override
  String get chatGlobalPermissions => 'Global chat features (for all users)';

  @override
  String get chatGlobalPermissionsHint =>
      'When a feature is off, its button disappears from every support chat.';

  @override
  String get chatVoiceEnabled => 'Voice messages';

  @override
  String get chatVoiceEnabledHint => 'Allow sending voice recordings in chat.';

  @override
  String get chatMediaEnabled => 'Photos & videos';

  @override
  String get chatMediaEnabledHint => 'Allow sending images and videos in chat.';

  @override
  String get chatSaved => 'Saved';

  @override
  String get complaintNo => 'Complaint No.';

  @override
  String get startChat => 'Start Chat';

  @override
  String get newChat => 'New Chat';

  @override
  String get selectRecipient => 'Select a member to chat with';

  @override
  String get noMembersFound => 'No members found';

  @override
  String get chatOriginCustomer => 'From customer';

  @override
  String get chatOriginDriver => 'From delivery';

  @override
  String get chatOriginAdmin => 'From management';

  @override
  String get chatOriginProvider => 'Merchant (services)';

  @override
  String get originTag => 'Opened by';

  @override
  String get noSupportRooms => 'No support chats';

  @override
  String get startSupportChatDescription =>
      'Start a conversation with the support team.';

  @override
  String get editProfile => 'Edit Profile';

  @override
  String get username => 'Username';

  @override
  String get usernameInvalid =>
      'Username must be 3-30 English letters, digits or underscores, not only digits';

  @override
  String get usernameTaken => 'This username is taken. Try another one.';

  @override
  String get changePhoto => 'Change Photo';

  @override
  String get chooseFromGallery => 'Choose from Gallery';

  @override
  String get takePhoto => 'Take Photo';

  @override
  String get pushNotificationsTitle => 'Push Notifications';

  @override
  String get connectedDevices => 'Connected Devices';

  @override
  String get notificationTitle => 'Notification Title';

  @override
  String get notificationBody => 'Notification Message';

  @override
  String get targetTopic => 'Target Topic';

  @override
  String get sendPushGuide =>
      'Compose your message, then send it from the Firebase Console or with the copied command.';

  @override
  String get copyCommand => 'Copy FCM Command';

  @override
  String get copiedToClipboard => 'Command copied to clipboard';

  @override
  String get sendNotification => 'Send Notification';

  @override
  String get audience => 'Target Audience';

  @override
  String get audienceAll => 'All Users';

  @override
  String get audienceCustomer => 'Customers';

  @override
  String get audienceDriver => 'Drivers';

  @override
  String get audienceMerchant => 'Merchants';

  @override
  String get audienceAdmin => 'Admins';

  @override
  String get notificationType => 'Notification Type';

  @override
  String get typeInfo => 'Info';

  @override
  String get typeWarning => 'Warning';

  @override
  String get typeSuccess => 'Success';

  @override
  String get typeReminder => 'Reminder';

  @override
  String get deepLink => 'Deep Link (optional)';

  @override
  String sentToDevices(int count) {
    return 'Sent to $count devices';
  }

  @override
  String get sendFailed => 'Failed to send notification';

  @override
  String get loadDevicesFailed => 'Failed to load connected devices';

  @override
  String get broadcastNote =>
      'Instant in-app notification delivered in realtime to connected devices via Supabase Realtime';

  @override
  String get devicesOnline => 'Online';

  @override
  String get devicesOffline => 'Offline';

  @override
  String get devicesReceived => 'Devices received';

  @override
  String get deleteAllNotifications => 'Delete all';

  @override
  String get deleteAllNotificationsConfirm => 'Delete all notifications?';

  @override
  String get deleteNotification => 'Delete notification';

  @override
  String get chat => 'Chat';

  @override
  String get messagesTooltip => 'Messages';

  @override
  String get opTitle => 'Payments';

  @override
  String get opOrderTotal => 'Order total';

  @override
  String get opDeposit => 'Deposit requested';

  @override
  String get opDepositNone => 'No deposit requested';

  @override
  String get opPaid => 'Paid';

  @override
  String get opPendingConfirm => 'Waiting for confirmation';

  @override
  String get opRemaining => 'Remaining';

  @override
  String get opPayDeposit => 'Pay deposit';

  @override
  String get opPayRemaining => 'Pay remaining';

  @override
  String get opAmountSent => 'Amount you sent';

  @override
  String get opSendTo => 'Send the money to';

  @override
  String get opNoMerchantAccount =>
      'The merchant has not added payment details yet. Message them from Support or the order chat.';

  @override
  String get opSubmit => 'I sent it';

  @override
  String get opSubmitted => 'Sent. The merchant will confirm it.';

  @override
  String get opStatusPending => 'Waiting for the merchant';

  @override
  String get opStatusConfirmed => 'Confirmed';

  @override
  String get opStatusRejected => 'Rejected';

  @override
  String get opSetDeposit => 'Request a deposit';

  @override
  String get opPercent => 'Percent';

  @override
  String get opFixedAmount => 'Fixed amount';

  @override
  String get opDepositSaved => 'Deposit saved';

  @override
  String get opConfirmReceived => 'Confirm received';

  @override
  String get opReject => 'Reject';

  @override
  String get opRejectReason => 'Reason (optional)';

  @override
  String get opViewProof => 'View proof';

  @override
  String get opMyAccounts => 'Where customers pay you';

  @override
  String get opAddAccount => 'Add payment details';

  @override
  String get opNoAccounts =>
      'No payment details yet. Add your InstaPay or Vodafone Cash number so customers know where to send the deposit.';

  @override
  String get opPaymentsButton => 'Payments';

  @override
  String get opAccountSaved => 'Saved';

  @override
  String get opNoPayments => 'No payments yet';

  @override
  String get topupNoReceiver =>
      'Payment details for this method have not been added yet. Please choose another method or try again later.';

  @override
  String get topupSendToTitle => 'Send the money to';

  @override
  String get shareMerchant => 'Share';

  @override
  String get deliveryFeeLabel => 'Delivery fee';

  @override
  String get minimumOrderLabel => 'Minimum order';

  @override
  String get estimatedDelivery => 'Estimated delivery';

  @override
  String get knowMore => 'Know More';

  @override
  String get callNow => 'Call Now';

  @override
  String get getDirections => 'Get Directions';

  @override
  String get similarMerchants => 'Similar Merchants';

  @override
  String get noSimilarMerchants => 'No similar merchants found';

  @override
  String get businessInfo => 'Business Info';

  @override
  String get reviewPlaceholder => 'Share your experience...';

  @override
  String searchInMerchant(Object name) {
    return 'Search in $name...';
  }

  @override
  String showingNProducts(Object count) {
    return 'Showing $count items';
  }

  @override
  String get noResultsInMerchant => 'No results found';

  @override
  String discountPercent(Object percent) {
    return '$percent% off';
  }

  @override
  String get platformCredit => 'Delwaqty gift';

  @override
  String platformCreditAutoApplied(Object amount) {
    return 'You have a Delwaqty gift of $amount EGP. It is deducted automatically from this order.';
  }

  @override
  String get mostOrdered => 'Most Ordered';

  @override
  String get addedToCart => 'Added to cart';

  @override
  String get options => 'Options';

  @override
  String get calories => 'Calories';

  @override
  String get ingredients => 'Ingredients';

  @override
  String get preparationTime => 'Preparation Time';

  @override
  String get warnings => 'Warnings';

  @override
  String get weight => 'Weight';

  @override
  String get expiryDate => 'Expiry Date';

  @override
  String get storageInstructions => 'Storage Instructions';

  @override
  String get allergens => 'Allergens';

  @override
  String get serviceDuration => 'Service Duration';

  @override
  String get whatsIncluded => 'What\'s Included';

  @override
  String get biometricReason =>
      'Authenticate with your fingerprint to continue';

  @override
  String get biometricFailed =>
      'Biometric authentication failed. Please try again.';

  @override
  String get biometricNotAvailable =>
      'Biometric authentication is not available on this device';

  @override
  String get biometricLogin => 'Login with Fingerprint';

  @override
  String get biometricLoginDescription =>
      'Use your fingerprint to quickly sign in';

  @override
  String get fingerprintLogin => 'Login with Fingerprint';

  @override
  String get fingerprintLoginDescription =>
      'Use your fingerprint to quickly sign in';

  @override
  String get enableFingerprint => 'Enable Fingerprint Login';

  @override
  String get fingerprintEnabled => 'Fingerprint login enabled';

  @override
  String get fingerprintDisabled => 'Fingerprint login disabled';

  @override
  String get enterPasswordForFingerprint =>
      'Enter your password once to enable fingerprint login';

  @override
  String get enterEmailForFingerprint =>
      'Enter your email first to use fingerprint login';

  @override
  String get noBiometricAccountSaved =>
      'No saved account has fingerprint login enabled. Sign in and enable it in Settings.';

  @override
  String get biometricNotEnrolled =>
      'No fingerprint is enrolled on this device. Add one in device Settings to use fingerprint login.';

  @override
  String get enableBiometricPromptTitle => 'Enable fingerprint login?';

  @override
  String get enableBiometricPromptMessage =>
      'Would you like to enable fingerprint login for next time?';

  @override
  String get enableBiometricConfirm => 'Enable';

  @override
  String get enableBiometricLater => 'Not now';

  @override
  String get biometricEnableFailed =>
      'Could not enable fingerprint login. Please try again.';

  @override
  String get biometricStaleCredentials =>
      'Biometric login failed. The saved login was reset for security. Please sign in with your email and password.';

  @override
  String get saveAccount => 'Save account';

  @override
  String get savedAccounts => 'Saved accounts';

  @override
  String get savedAccountsHint => 'Tap a saved account to sign in quickly';

  @override
  String get removeAccount => 'Remove account';

  @override
  String removeSavedAccountConfirm(Object email) {
    return 'Remove $email? Fingerprint login for this account will also be disabled.';
  }

  @override
  String get accountSaved => 'Account saved';

  @override
  String get accountRemoved => 'Account removed';

  @override
  String get selectAccountType => 'Choose your account type';

  @override
  String get accountTypeDescription => 'Select how you will use Delwaqty';

  @override
  String get userTypeCustomer => 'Customer';

  @override
  String get userTypeCustomerDesc => 'Order your food now';

  @override
  String get userTypeMerchant => 'Merchant';

  @override
  String get userTypeMerchantDesc => 'Sell your products with Delwaqty';

  @override
  String get userTypeDriver => 'Delivery Driver';

  @override
  String get userTypeDriverDesc => 'Deliver orders and earn with Delwaqty';

  @override
  String get userTypeProvider => 'Merchant';

  @override
  String get userTypeProviderDesc => 'Offer your services professionally';

  @override
  String get uploadIdCard => 'Upload National ID';

  @override
  String get uploadIdCardHint => 'A clear photo of your national ID';

  @override
  String get uploadTradeLicense => 'Upload Trade License';

  @override
  String get uploadTradeLicenseHint => 'A clear photo of your trade license';

  @override
  String get uploadDrivingLicenseHint =>
      'A clear photo of your driving license';

  @override
  String get uploadProfilePhoto => 'Upload Personal Photo';

  @override
  String get uploadProfilePhotoHint => 'A recent personal photo';

  @override
  String get camera => 'Camera';

  @override
  String get documentsRequired =>
      'ID and personal photo are required for this account type';

  @override
  String get verificationPendingTitle => 'Account Under Review';

  @override
  String get verificationPendingMessage =>
      'Your account is under review by the administration, please wait.';

  @override
  String get verificationApproved => 'Approved';

  @override
  String get verificationRejected => 'Rejected';

  @override
  String get adminVerifications => 'Verifications';

  @override
  String get verificationRequests => 'Verification Requests';

  @override
  String get approve => 'Approve';

  @override
  String get noVerificationRequests => 'No pending verification requests';

  @override
  String get viewDocument => 'View Document';

  @override
  String get confirmApproveVerification => 'Approve this verification request?';

  @override
  String get confirmRejectVerification => 'Reject this verification request?';

  @override
  String get approvalSuccessful => 'Account approved';

  @override
  String get rejectionSuccessful => 'Account rejected';

  @override
  String get verificationDecisionFailed =>
      'Something went wrong. Please try again.';

  @override
  String get idCard => 'National ID';

  @override
  String get emailConfirmationTitle => 'Check your email';

  @override
  String get emailVerifiedTitle => 'Your email is confirmed';

  @override
  String get emailVerifiedBody =>
      'Thank you! Your email has been successfully confirmed and your account is now activated. You can now sign in and enjoy all Delwaqty services.';

  @override
  String get emailVerifiedOk => 'Continue';

  @override
  String get emailNotConfirmed =>
      'Your email is not confirmed yet. Check your inbox and tap the activation link we sent. Need it again?';

  @override
  String get resendActivationEmail => 'Resend activation email';

  @override
  String get documentsSectionTitle => 'Complete your verification';

  @override
  String get documentsSectionMessage =>
      'Upload your documents to submit your account for review.';

  @override
  String get submitDocuments => 'Submit Documents';

  @override
  String get documentsUploaded => 'Documents uploaded successfully';

  @override
  String get documentsUploadFailed =>
      'Failed to upload documents. Please try again.';

  @override
  String get selectRegion => 'Select your region';

  @override
  String get regionSearchHint => 'Search governorates, centers, villages';

  @override
  String get regions => 'Regions';

  @override
  String get regionSaved => 'Region saved';

  @override
  String get regionSelectionFailed => 'Could not save region';

  @override
  String get regionUnavailable =>
      'That area is no longer available. Pick another one.';

  @override
  String get selectPlace => 'Select this place';

  @override
  String get allOfEgypt => 'All Egypt';

  @override
  String get storefrontLocationRequired =>
      'Set your store location on the map first, then save.';

  @override
  String get storefrontNoLocationBody =>
      'Customers near you can\'t find your store. Set its place on the map from the Storefront page.';

  @override
  String get storefrontNoLocationTitle => 'Your store has no location yet';

  @override
  String get subRegionsEmpty => 'There are no sub-regions under this place';

  @override
  String get regionDistrict => 'District';

  @override
  String get regionCity => 'City';

  @override
  String get regionNewCity => 'New city';

  @override
  String get regionArea => 'Area';

  @override
  String get notificationToday => 'Today';

  @override
  String get notificationYesterday => 'Yesterday';

  @override
  String get notificationOlder => 'Older';

  @override
  String get notificationPriorityHigh => 'High';

  @override
  String get loadMore => 'Load more';

  @override
  String get campaignTitle => 'Campaign';

  @override
  String get campaignNotFound => 'Campaign not found';

  @override
  String get campaignStatus => 'Status';

  @override
  String get campaignType => 'Type';

  @override
  String get campaignDates => 'Dates';

  @override
  String get campaignDescription => 'Description';

  @override
  String get adminCommandCenter => 'Command Center';

  @override
  String get adminMembers => 'Members';

  @override
  String get adminUsersPage => 'Users';

  @override
  String get adminMerchants => 'Merchants';

  @override
  String get adminDrivers => 'Drivers';

  @override
  String get permOrdersView => 'View orders';

  @override
  String get permOrdersManage => 'Manage orders';

  @override
  String get adminOrdersPage => 'Orders';

  @override
  String get adminDeliveries => 'Deliveries';

  @override
  String get adminEscalations => 'Escalations';

  @override
  String get adminFinancialCenter => 'Financial Center';

  @override
  String get adminTransactionLedger => 'Transaction Ledger';

  @override
  String get adminWalletIntelligence => 'Wallet Intelligence';

  @override
  String get adminServicePerformance => 'Service Performance';

  @override
  String get adminServices => 'Services';

  @override
  String get adminServiceCompletion => 'Service Completion';

  @override
  String get adminSLA => 'SLA Adherence';

  @override
  String get adminServicePerformancePending =>
      'Service performance data pending';

  @override
  String get adminSLAPlaceholder => 'SLA data pending';

  @override
  String get adminServiceCompletionPending => 'Service completion data pending';

  @override
  String get adminAnalytics => 'Analytics';

  @override
  String get adminPushNotifications => 'Push Notifications';

  @override
  String get adminDeliveryIntelligence => 'Delivery Intelligence';

  @override
  String get adminMerchantIntelligence => 'Merchant Intelligence';

  @override
  String get adminProviderIntelligence => 'Merchant Intelligence';

  @override
  String get adminSettingsPage => 'Settings';

  @override
  String get adminSettingsMenu => 'Settings Menu';

  @override
  String get adminPlatformConfig => 'Platform Settings';

  @override
  String get adminMore => 'Actions';

  @override
  String get adminQuickActions => 'Quick Actions';

  @override
  String get adminOperationsSection => 'Operations';

  @override
  String get adminSupportSection => 'Support';

  @override
  String get adminFinancialSection => 'Financial';

  @override
  String get adminMarketingSection => 'Marketing';

  @override
  String get adminAdvancedSection => 'Advanced';

  @override
  String get adminCollapse => 'Collapse admin menu';

  @override
  String get adminExpand => 'Expand admin menu';

  @override
  String get adminLeadershipSection => 'Leadership';

  @override
  String get adminMembersSection => 'Members';

  @override
  String get adminPlatformSection => 'Platform';

  @override
  String get adminAdministrationSection => 'Administration';

  @override
  String get adminSettingsGroupSection => 'Admin Settings';

  @override
  String get adminShellMenu => 'Admin menu';

  @override
  String get adminCommissions => 'Commissions';

  @override
  String get adminCommissionManagement => 'Commissions';

  @override
  String get adminCommissionManagementDesc =>
      'Configure the active commission rules for every account type, service type and service category';

  @override
  String get adminApprovals => 'Approvals';

  @override
  String get adminApprovalsCenter => 'Approval Center';

  @override
  String get adminApprovalsCenterDesc =>
      'Decide pending admin, member deletion, sanction, campaign and configuration approval requests';

  @override
  String get adminPersonalSettings => 'Personal Settings';

  @override
  String get adminPersonalSettingsDesc => 'Preferences stored on this device';

  @override
  String get adminGlobalSettings => 'Global Platform Settings';

  @override
  String get adminGlobalSettingsDesc =>
      'Platform-wide configuration that affects every admin';

  @override
  String get adminLanguage => 'Admin Language';

  @override
  String get adminLanguageDesc =>
      'Independent from the app language. Arabic by default';

  @override
  String get commissionAccountGroup => 'Account Types';

  @override
  String get commissionServiceTypeGroup => 'Service Types';

  @override
  String get commissionServiceTypeCourier => 'Courier';

  @override
  String get commissionServiceTypeDocumentDelivery => 'Document delivery';

  @override
  String get commissionServiceTypeFlowerDelivery => 'Flower delivery';

  @override
  String get commissionServiceTypeFoodDelivery => 'Food delivery';

  @override
  String get commissionServiceTypeGroceryDelivery => 'Grocery delivery';

  @override
  String get commissionServiceTypeMarketplaceDelivery => 'Marketplace delivery';

  @override
  String get commissionServiceTypePackageDelivery => 'Package delivery';

  @override
  String get commissionServiceTypeRetailDelivery => 'Retail delivery';

  @override
  String get commissionServiceTypeRide => 'Ride';

  @override
  String get commissionServiceCategoryGroup => 'Service Categories';

  @override
  String get commissionChange => 'Change rate';

  @override
  String get commissionNewRate => 'New rate (%)';

  @override
  String get commissionRateHint => 'Rate between 0 and 50';

  @override
  String get commissionSave => 'Save rate';

  @override
  String get commissionRateUpdated => 'Commission rate updated';

  @override
  String get commissionRateFailed => 'Failed to update commission rate';

  @override
  String get commissionEffectiveFrom => 'Effective from';

  @override
  String commissionScheduled(String rate, String date) {
    return 'Scheduled: $rate% from $date';
  }

  @override
  String get commissionNoExpiry => 'No expiry';

  @override
  String get commissionActive => 'Active';

  @override
  String get commissionHistory => 'History';

  @override
  String get commissionAccountCustomer => 'Customers';

  @override
  String get commissionAccountAdmin => 'Platform staff';

  @override
  String get commissionAccountDriver => 'Drivers';

  @override
  String get commissionAccountProvider => 'Merchants';

  @override
  String get commissionAccountMerchant => 'Merchants';

  @override
  String get commissionCategoryRestaurant => 'Restaurants';

  @override
  String get commissionCategoryGrocery => 'Groceries';

  @override
  String get commissionCategoryMarketplace => 'Marketplace';

  @override
  String get commissionCategoryPlumbing => 'Plumbing';

  @override
  String get commissionCategoryElectrical => 'Electrical';

  @override
  String get commissionCategoryCleaning => 'Cleaning';

  @override
  String get approvalRequest => 'Approval Request';

  @override
  String get approvalRequests => 'Approval Requests';

  @override
  String get approvalDecide => 'Decide';

  @override
  String get approveRequest => 'Approve';

  @override
  String get rejectRequest => 'Reject';

  @override
  String get rejectionReasonHint => 'Rejection requires a reason';

  @override
  String get approvalApproved => 'Approved';

  @override
  String get approvalRejected => 'Rejected';

  @override
  String get approvalPending => 'Pending';

  @override
  String get approvalRequestApproved => 'Request approved';

  @override
  String get approvalRequestRejected => 'Request rejected';

  @override
  String get approvalConfirmApprove => 'Approve this request?';

  @override
  String get approvalConfirmReject => 'Reject this request?';

  @override
  String get approvalDecisionFailed => 'Failed to decide request';

  @override
  String get requestedBy => 'Requested by';

  @override
  String get requester => 'Requester';

  @override
  String get reason => 'Reason';

  @override
  String get noPendingApprovals => 'No pending approval requests';

  @override
  String get reqTypeAdminCreate => 'Create admin';

  @override
  String get reqTypeAdminRole => 'Admin role change';

  @override
  String get reqTypeAdminRegion => 'Admin region change';

  @override
  String get reqTypeAdminSupervisor => 'Supervisor change';

  @override
  String get reqTypeAdminDeactivate => 'Deactivate admin';

  @override
  String get reqTypeCampaign => 'Campaign approval';

  @override
  String get reqTypeMemberBan => 'Member ban';

  @override
  String get reqTypeMemberDelete => 'Member deletion';

  @override
  String get reqTypeOfferApprove => 'Offer approval';

  @override
  String get reqTypeOfferPublish => 'Offer publish';

  @override
  String get reqTypeRewardConfig => 'Rewards config change';

  @override
  String get periodToday => 'Today';

  @override
  String get periodWeek => 'This week';

  @override
  String get periodMonth => 'This month';

  @override
  String get periodQuarter => 'This quarter';

  @override
  String get periodAll => 'All';

  @override
  String get dashGroupPlatform => 'Platform';

  @override
  String get dashGroupOperations => 'Operations';

  @override
  String get dashGroupFinancial => 'Financial';

  @override
  String get dashGroupRisk => 'Risk';

  @override
  String get kpiTotalUsers => 'Total users';

  @override
  String get kpiActiveMerchants => 'Active merchants';

  @override
  String get kpiOnlineDrivers => 'Online drivers';

  @override
  String get kpiPendingVerification => 'Pending verifications';

  @override
  String get kpiTotalOrders => 'Total orders';

  @override
  String get kpiOpenComplaints => 'Open complaints';

  @override
  String get kpiActiveSanctions => 'Active sanctions';

  @override
  String get kpiTotalGmv => 'Total GMV';

  @override
  String get kpiPlatformCommission => 'Platform commission';

  @override
  String get kpiWalletLiability => 'Wallet liability';

  @override
  String get kpiPaymentFailures => 'Payment failures';

  @override
  String get kpiPendingWithdrawals => 'Pending withdrawals';

  @override
  String get kpiCancelledOrders => 'Cancelled orders';

  @override
  String get kpiPendingOrders => 'Pending orders';

  @override
  String get revenueGmv => 'Total GMV';

  @override
  String get revenuePlatformCommission => 'Platform commission';

  @override
  String get revenueDeliveryGmv => 'Deliveries GMV';

  @override
  String get operationalAlertsTitle => 'Operational alerts';

  @override
  String get noOperationalAlerts => 'No alerts';

  @override
  String get platformHealthy => 'The platform is operating normally';

  @override
  String get allGovernorates => 'All governorates';

  @override
  String get weeksAgo => 'w ago';

  @override
  String get recentActivityTitle => 'Recent activity';

  @override
  String get memberNotFound => 'Member not found';

  @override
  String get memberNotFoundMessage =>
      'This member does not exist or you lack access.';

  @override
  String get unnamed => 'Unnamed';

  @override
  String get onlineBadge => 'online';

  @override
  String lastSeenLabel(Object time) {
    return 'Last seen: $time';
  }

  @override
  String get identitySection => 'Identity';

  @override
  String get userTypeLabel => 'User Type';

  @override
  String get avatarUrl => 'Avatar URL';

  @override
  String get tradeLicense => 'Trade License';

  @override
  String get verificationSection => 'Verification';

  @override
  String get failedToLoad => 'Failed to load';

  @override
  String get noVerificationAttempts => 'No verification attempts';

  @override
  String get attempts => 'Attempts';

  @override
  String get reviewedBy => 'Reviewed By';

  @override
  String get approveVerification => 'Approve Verification';

  @override
  String get rejectVerification => 'Reject Verification';

  @override
  String get approvalNote => 'Optional approval note';

  @override
  String get rejectionReasonRequired => 'Rejection reason *';

  @override
  String get locationSection => 'Location';

  @override
  String get governorate => 'Governorate';

  @override
  String get coordinates => 'Coordinates';

  @override
  String get lastLocationUpdate => 'Last Location Update';

  @override
  String get activityTimelineSection => 'Activity Timeline';

  @override
  String get failedToLoadTimeline => 'Failed to load timeline';

  @override
  String get noEventsYet => 'No events yet';

  @override
  String get totalSpending => 'Total Spending';

  @override
  String get deliveriesSection => 'Deliveries';

  @override
  String get merchantOrdersSection => 'Merchant Orders';

  @override
  String get jobsSection => 'Jobs';

  @override
  String get ordersRequestsSection => 'Orders & Requests';

  @override
  String get responseRate => 'Response Rate';

  @override
  String get completionRate => 'Completion Rate';

  @override
  String get serviceArea => 'Service Area';

  @override
  String get walletFinancialsSection => 'Wallet & Financials';

  @override
  String get failedToLoadFinancials => 'Failed to load financials';

  @override
  String get noFinancialData => 'No financial data';

  @override
  String get balance => 'Balance';

  @override
  String get availableStat => 'Available';

  @override
  String get totalEarned => 'Total Earned';

  @override
  String get withdrawnStat => 'Withdrawn';

  @override
  String get commissionsStat => 'Commissions';

  @override
  String get refunds => 'Refunds';

  @override
  String get earningsCommissionsSection => 'Earnings & Commissions';

  @override
  String get noEarningsData => 'No earnings data';

  @override
  String get driverNetEarningsRecent => 'Net earnings (recent trips)';

  @override
  String get driverTripNetEarnings => 'Trip earnings (net)';

  @override
  String get driverEarningsAdjustments => 'Adjustments (corrections)';

  @override
  String get driverTotalEarnings => 'Total earnings';

  @override
  String get grossEarnings => 'Gross Earnings';

  @override
  String get commissionRate => 'Commission rate';

  @override
  String get netEarnings => 'Net Earnings';

  @override
  String get paid => 'Paid';

  @override
  String get complaintsSection => 'Complaints';

  @override
  String get noComplaintsFound => 'No complaints found';

  @override
  String get resolvedStat => 'Resolved';

  @override
  String get escalated => 'Escalated';

  @override
  String get urgent => 'Urgent';

  @override
  String get latestComplaints => 'Latest Complaints';

  @override
  String get noSupportConversations => 'No support conversations';

  @override
  String get conversations => 'Conversations';

  @override
  String get emergencyStat => 'Emergency';

  @override
  String get sanctionsSection => 'Sanctions';

  @override
  String get activeSanctions => 'Active Sanctions';

  @override
  String get issueSanction => 'Issue Sanction';

  @override
  String get sanctionType => 'Type';

  @override
  String get warning => 'Warning';

  @override
  String get fine => 'Fine';

  @override
  String get suspension => 'Suspension';

  @override
  String get temporaryBan => 'Temporary Ban';

  @override
  String get permanentBan => 'Permanent Ban';

  @override
  String get enterSanctionReason => 'Enter reason for sanction';

  @override
  String get issue => 'Issue';

  @override
  String get sanctionIssued => 'Sanction issued';

  @override
  String issuedBy(Object issuer) {
    return 'by $issuer';
  }

  @override
  String get revoke => 'Revoke';

  @override
  String get revokeSanction => 'Revoke Sanction';

  @override
  String revokeQuestion(Object type) {
    return 'Revoke $type?';
  }

  @override
  String get enterRevocationReason => 'Enter reason for revocation';

  @override
  String get sanctionRevoked => 'Sanction revoked';

  @override
  String get documentsSection => 'Documents';

  @override
  String get documentSubmitted => 'submitted';

  @override
  String get adminActionsSection => 'Admin Actions';

  @override
  String get verificationDecision => 'Verification Decision';

  @override
  String get restrictAccount => 'Restrict Account';

  @override
  String get suspendAccount => 'Suspend Account';

  @override
  String get restoreAccount => 'Restore Account';

  @override
  String actionAccountTitle(Object action) {
    return '$action Account';
  }

  @override
  String actionConfirmMessage(Object action) {
    return 'Are you sure you want to $action this account?';
  }

  @override
  String get enterReason => 'Enter reason';

  @override
  String get restorationUnsupported =>
      'Restoring is not supported through the API; contact the owner to restore the account';

  @override
  String accountActionCompleted(Object action) {
    return 'Account $action completed';
  }

  @override
  String failedWithError(Object error) {
    return 'Failed: $error';
  }

  @override
  String get submitDeletionRequest => 'Submit deletion request';

  @override
  String get deletionRequestSubmitted =>
      'Deletion request submitted for approval';

  @override
  String get deleteAccountMessage =>
      'This will permanently deactivate the member and anonymize their personal data. An approval request is submitted for review.';

  @override
  String memberEmailLabel(Object email) {
    return 'Member email: $email';
  }

  @override
  String get allUsersSafe => 'All platform users are safe';

  @override
  String get noCriticalAlerts => 'No critical alerts';

  @override
  String get noCriticalIssues => 'No critical issues require intervention';

  @override
  String get timeNow => 'Now';

  @override
  String sinceMinutes(Object count) {
    return 'Since $count min';
  }

  @override
  String sinceHours(Object count) {
    return 'Since $count h';
  }

  @override
  String sinceDays(Object count) {
    return 'Since $count d';
  }

  @override
  String get driversSection => 'Drivers';

  @override
  String get totalDrivers => 'Total drivers';

  @override
  String get verifiedStat => 'Verified';

  @override
  String get deliveryPerformance => 'Delivery performance';

  @override
  String get driverEarnings => 'Driver earnings';

  @override
  String get withdrawalsSection => 'Withdrawals';

  @override
  String pendingWithdrawalsCount(Object count) {
    return '$count pending withdrawals';
  }

  @override
  String paidWithdrawalsCount(Object count) {
    return '$count paid withdrawals';
  }

  @override
  String get revenueSummary => 'Revenue summary';

  @override
  String get commissionRules => 'Commission rules';

  @override
  String get returnsLabel => 'Returns';

  @override
  String get commissionRate3 => '3% commission';

  @override
  String get realizedStat => 'Realized';

  @override
  String activeRulesCount(Object count) {
    return 'Active rules ($count)';
  }

  @override
  String get serviceBookingType => 'Service';

  @override
  String get amount => 'Amount';

  @override
  String get commissionLabel => 'Commission';

  @override
  String get netLabel => 'Net';

  @override
  String get totalLiability => 'Total liability';

  @override
  String get merchantsByType => 'Merchants by type';

  @override
  String get providersByCategory => 'Merchants by category';

  @override
  String get bookingsByCategory => 'Bookings by category';

  @override
  String get typeLabel => 'Type';

  @override
  String get statusLabel => 'Status';

  @override
  String get completedDeliveries => 'Completed deliveries';

  @override
  String get pendingDeliveries => 'Pending deliveries';

  @override
  String get cancelledDeliveries => 'Cancelled deliveries';

  @override
  String get deliveryGmv => 'Deliveries GMV';

  @override
  String get pendingWithdrawalsAmount => 'Pending withdrawals amount';

  @override
  String get paidWithdrawalsAmount => 'Paid withdrawals amount';

  @override
  String get status => 'Status';

  @override
  String get region => 'Region';

  @override
  String get history => 'History';

  @override
  String get lastSeen => 'Last Seen';

  @override
  String get reasonRequired => 'Reason *';

  @override
  String get restrict => 'Restrict';

  @override
  String get restore => 'Restore';

  @override
  String get submitted => 'Submitted';

  @override
  String get activeStat => 'Active';

  @override
  String expiresIn(Object expiry) {
    return 'expires $expiry';
  }

  @override
  String get onlineStat => 'Online';

  @override
  String get pendingStat => 'Pending';

  @override
  String get unverified => 'Unverified';

  @override
  String get newest => 'Newest';

  @override
  String get oldest => 'Oldest';

  @override
  String get applyFilters => 'Apply Filters';

  @override
  String get failedToLoadMembers => 'Failed to load members';

  @override
  String get tryAdjustingSearch => 'Try adjusting your search or filters.';

  @override
  String get memberProfile => 'Member Profile';

  @override
  String get sanctionTypeLabel => 'Sanction Type';

  @override
  String get durationDays => 'Duration (days)';

  @override
  String get contact => 'Contact';

  @override
  String roleValueLabel(Object role) {
    return 'Role: $role';
  }

  @override
  String get noActiveSanctions => 'No active sanctions';

  @override
  String get timeline => 'Timeline';

  @override
  String get memberOperationsCenter => 'Member Operations Center';

  @override
  String get selectMemberHint => 'Select a member to view details';

  @override
  String get allRoles => 'All Roles';

  @override
  String get nameLabel => 'Name';

  @override
  String get retryLabel => 'Retry';

  @override
  String failedToIssueSanction(Object error) {
    return 'Failed to issue sanction: $error';
  }

  @override
  String failedToRevoke(Object error) {
    return 'Failed to revoke: $error';
  }

  @override
  String get amountDollars => 'Amount (\$)';

  @override
  String get homeServiceCategoryPlumbing => 'Plumbing';

  @override
  String get homeServiceCategoryElectrical => 'Electrical';

  @override
  String get homeServiceCategoryCarpentry => 'Carpentry';

  @override
  String get homeServiceCategoryACMaintenance => 'AC Maintenance';

  @override
  String get homeServiceCategoryPainting => 'Painting';

  @override
  String get homeServiceCategoryCleaning => 'Cleaning';

  @override
  String get homeServiceCategoryPestControl => 'Pest Control';

  @override
  String get homeServiceCategoryApplianceRepair => 'Appliance Repair';

  @override
  String get homeServiceCategoryOther => 'Other Services';

  @override
  String get bookingSentSuccessfully => 'Booking sent successfully';

  @override
  String get bookingErrorTryAgain => 'Error, try again';

  @override
  String get chooseServiceProvider => 'Choose merchant';

  @override
  String get errorTitle => 'Error';

  @override
  String get failedToLoadProviders => 'Failed to load service providers.';

  @override
  String get noProvidersAvailable => 'No service providers available';

  @override
  String get noAvailableProviders => 'No available merchants found';

  @override
  String get dateAndTimeOfBooking => 'Date and time of booking';

  @override
  String get problemDescription => 'Problem description';

  @override
  String get explainProblemDetail => 'Explain the problem in detail...';

  @override
  String get additionalNotesOptional => 'Additional notes (optional)';

  @override
  String get confirmBooking => 'Confirm booking';

  @override
  String get deleteAccountDirectMessage =>
      'As the owner, this account will be permanently deleted.';

  @override
  String get deleteNow => 'Delete Now';

  @override
  String get memberDeletedSuccessfully => 'Account deleted successfully';

  @override
  String ownerPermanentDeleteConfirm(Object name) {
    return 'Member $name will be permanently removed from the platform and cannot return. This cannot be undone.';
  }

  @override
  String get profileUpdated => 'Profile updated';

  @override
  String get verificationDecisionSuccessful => 'Verification decision saved';

  @override
  String get adminProfile => 'Admin Profile';

  @override
  String get adminEarnings => 'My Earnings';

  @override
  String get adminEarningsDesc => 'Revenue earned from your managed region';

  @override
  String get adminRole => 'Role';

  @override
  String get adminPosition => 'Position';

  @override
  String get adminAssignedRegion => 'Assigned Region';

  @override
  String get totalEarnings => 'Total Earnings';

  @override
  String get platformRevenueShare => 'Platform Revenue Share';

  @override
  String get regionPerformance => 'Region Performance';

  @override
  String get assignSubAdmin => 'Assign Sub-Admin';

  @override
  String get revokePermission => 'Revoke Permission';

  @override
  String get grantPermission => 'Grant Permission';

  @override
  String get permissionNeedsAdminRoleFirst =>
      'Choose an admin role first (step 1). Permissions are not granted to a non-admin member automatically.';

  @override
  String get permissionGrantNeedsAdminRoleHint =>
      'Granting a new permission needs an admin role first (step 1). Permissions already granted can still be revoked.';

  @override
  String get permissionDelegation => 'Permission Delegation';

  @override
  String get deletionApprovalPending => 'Deletion Approval Pending';

  @override
  String get approveDeletion => 'Approve Deletion';

  @override
  String get rejectDeletion => 'Reject Deletion';

  @override
  String get deletionApproved => 'Deletion approved';

  @override
  String get deletionRejected => 'Deletion rejected';

  @override
  String get pendingDeletions => 'Pending Deletions';

  @override
  String get ownerFullAccess => 'Full Access (Owner)';

  @override
  String get governorateAdmin => 'Governorate Admin';

  @override
  String get centerAdmin => 'Center Admin';

  @override
  String get villageAdmin => 'Village Admin';

  @override
  String get countryAdmin => 'Country Admin';

  @override
  String get regionGovernorate => 'Governorate';

  @override
  String get regionCenter => 'Center';

  @override
  String get regionVillage => 'Village';

  @override
  String get regionEzba => 'Ezba';

  @override
  String get regionNagaa => 'Nagaa';

  @override
  String get regionCountry => 'Country';

  @override
  String get assignRegion => 'Assign Region';

  @override
  String get selectGovernorate => 'Select Governorate';

  @override
  String get selectCenter => 'Select Center';

  @override
  String get selectVillage => 'Select Vills';

  @override
  String get noAdmins => 'No admins found';

  @override
  String get noPendingDeletions => 'No pending deletions';

  @override
  String get allCaughtUp => 'All caught up!';

  @override
  String get deviceUnlockTitle => 'Unlock App';

  @override
  String get deviceUnlockSubtitle =>
      'Sign in with your fingerprint, device PIN, or face';

  @override
  String get deviceUnlockAction => 'Unlock';

  @override
  String get deviceUnlockAnotherAccount => 'Use another account';

  @override
  String get deviceUnlockFailed => 'Unlock failed, try again';

  @override
  String get deviceUnlockLockedOut =>
      'Too many device attempts, use your password';

  @override
  String get deviceUnlockNotEnrolled =>
      'No biometric or device credential enrolled';

  @override
  String get deviceUnlockStale =>
      'Saved credentials are invalid, sign in with your password';

  @override
  String get deviceUnlockSignOutFailed =>
      'Could not sign out on this phone. Try again, or close and reopen the app.';

  @override
  String get adminMgmtList => 'Admin Management';

  @override
  String get adminMgmtRefresh => 'Refresh';

  @override
  String get adminMgmtCreate => 'Create Admin';

  @override
  String get adminMgmtSearch => 'Search admins...';

  @override
  String get adminMgmtFilterRole => 'Role';

  @override
  String get adminMgmtFilterStatus => 'Status';

  @override
  String get adminMgmtFilterRegion => 'Region';

  @override
  String get adminMgmtAll => 'All';

  @override
  String get adminMgmtRoleOwner => 'Owner';

  @override
  String get adminMgmtRoleAdmin => 'Admin';

  @override
  String get adminMgmtRoleCountryAdmin => 'Country admin';

  @override
  String get adminMgmtRoleGovernorateAdmin => 'Governorate admin';

  @override
  String get adminMgmtRoleCenterAdmin => 'Center admin';

  @override
  String get adminMgmtRoleVillageAdmin => 'Village admin';

  @override
  String get adminMgmtVerificationGrantOwnerOnly =>
      'This admin holds the verification grant. Only the owner can demote or deactivate them.';

  @override
  String get adminMgmtPermSearch => 'Search permissions...';

  @override
  String get adminOwnerCheckFailed =>
      'Could not verify whether you are the owner. Owner-only permissions are not offered until the owner check succeeds; other actions are checked when you try them.';

  @override
  String get adminPromoteRegionRequired =>
      'Choose a region first — an admin without a region is unscoped.';

  @override
  String get adminPromotePermsLoadFailed =>
      'Could not load the current permissions. Try again before saving.';

  @override
  String get adminForbiddenTitle => 'Not allowed';

  @override
  String get adminForbiddenBody =>
      'You don\'t have permission to open this section.';

  @override
  String get adminMgmtListCapHint =>
      'Showing the first 200 admins. Use search to find others.';

  @override
  String get adminWalletConfirmTitle => 'Confirm transfer';

  @override
  String get adminWalletLookupFirst =>
      'Look up the account holder first, then confirm.';

  @override
  String adminWalletConfirmBody(String amount, String holder, String balance) {
    return 'Apply $amount to the wallet of $holder? The new balance will be $balance.';
  }

  @override
  String get adminWalletInsufficientBalance =>
      'This debit is larger than the current balance, so it would be rejected.';

  @override
  String get adminWalletLookupForbidden =>
      'Only the owner can look up wallet holders.';

  @override
  String get adminWalletAccountNotFound => 'No account was found for this ID.';

  @override
  String get memberRestoreSuccess => 'Account restored';

  @override
  String get memberRestoreFailed => 'Could not restore the account';

  @override
  String get adminMgmtStatusActive => 'Active';

  @override
  String get adminMgmtStatusInactive => 'Inactive';

  @override
  String get adminMgmtSortCreated => 'Newest';

  @override
  String get adminMgmtSortName => 'Name';

  @override
  String get adminMgmtSortRole => 'Role';

  @override
  String get adminMgmtRegion => 'Region';

  @override
  String get adminMgmtUnknown => 'Unknown';

  @override
  String get adminMgmtPage => 'Page';

  @override
  String get adminMgmtNoAdmins => 'No admins found';

  @override
  String get adminMgmtFailed => 'Operation failed';

  @override
  String get adminMgmtCreateTitle => 'Create Admin Account';

  @override
  String get adminMgmtFullName => 'Full name';

  @override
  String get adminMgmtEmail => 'Email';

  @override
  String get adminMgmtFullNameRequired => 'Full name is required';

  @override
  String get adminMgmtEmailInvalid => 'Enter a valid email';

  @override
  String get adminMgmtPassword => 'Password';

  @override
  String get adminMgmtPasswordHint => 'At least 8 characters';

  @override
  String get adminMgmtSelectSupervisor => 'Select supervisor';

  @override
  String get adminMgmtSelectRegion => 'Select region';

  @override
  String get adminMgmtNone => 'None';

  @override
  String get adminMgmtCancel => 'Cancel';

  @override
  String get adminMgmtCreateSuccess => 'Admin account created';

  @override
  String get adminMgmtProfile => 'Admin Profile';

  @override
  String get adminMgmtIdentity => 'Identity';

  @override
  String get adminMgmtAccountStatus => 'Account Status';

  @override
  String get adminMgmtLastActivity => 'Last activity';

  @override
  String get adminMgmtNotTracked => 'Not tracked';

  @override
  String get adminMgmtHierarchy => 'Hierarchy';

  @override
  String get adminMgmtSupervisor => 'Supervisor';

  @override
  String get adminMgmtChangeSupervisor => 'Change supervisor';

  @override
  String get adminMgmtRegionScope => 'Region Scope';

  @override
  String get adminMgmtScopeSelf => 'Self only';

  @override
  String get adminMgmtScopeDescendants => 'Self + descendants';

  @override
  String get adminMgmtAssignRegion => 'Assign region';

  @override
  String get adminMgmtPermissions => 'Permissions';

  @override
  String get adminMgmtEffective => 'Effective permissions';

  @override
  String get adminMgmtGranted => 'Explicitly granted';

  @override
  String get adminMgmtGrant => 'Grant';

  @override
  String get adminMgmtRevoke => 'Revoke';

  @override
  String get adminMgmtAudit => 'Audit History';

  @override
  String get adminMgmtNoAudit => 'No audit history';

  @override
  String get adminMgmtDeactivate => 'Deactivate';

  @override
  String get adminMgmtReactivate => 'Reactivate';

  @override
  String get adminMgmtConfirm => 'Confirm';

  @override
  String get adminMgmtReason => 'Reason';

  @override
  String get adminMgmtReasonHint => 'Provide a reason for this action';

  @override
  String get adminMgmtId => 'ID';

  @override
  String get adminMgmtStatus => 'Status';

  @override
  String get adminMgmtScope => 'Scope';

  @override
  String get adminMgmtNotFound => 'Admin not found';

  @override
  String get adminMgmtAssignRole => 'Assign role';

  @override
  String get adminMgmtSelectRole => 'Select role';

  @override
  String get adminMgmtRoleUpdated => 'Role updated';

  @override
  String get adminMgmtGrantedUpdated => 'Permissions updated';

  @override
  String get adminMgmtNoGrants => 'No explicit grants to revoke';

  @override
  String get adminMgmtRole => 'Role';

  @override
  String get adminMgmtRoleLabel => 'Role';

  @override
  String get adminMgmtCreatedAt => 'Created at';

  @override
  String get adminMgmtActions => 'Actions';

  @override
  String get adminMgmtDeactivated => 'Admin deactivated';

  @override
  String get adminMgmtReactivated => 'Admin reactivated';

  @override
  String get adminMgmtSupervisorUpdated => 'Supervisor updated';

  @override
  String get adminMgmtRegionUpdated => 'Region updated';

  @override
  String get bookingSubmitted => 'Booking submitted successfully';

  @override
  String get bookingErrorRetry => 'An error occurred. Please try again.';

  @override
  String get reservations => 'Reservations';

  @override
  String get reset => 'Reset';

  @override
  String get signOut => 'Sign out';

  @override
  String get image => 'Image';

  @override
  String get nameAr => 'Name (AR)';

  @override
  String get nameEn => 'Name (EN)';

  @override
  String get sortOrder => 'Sort order';

  @override
  String get actions => 'Actions';

  @override
  String get complete => 'Complete';

  @override
  String get upload => 'Upload';

  @override
  String get uploading => 'Uploading…';

  @override
  String get descendants => 'Descendants';

  @override
  String get self => 'Self';

  @override
  String get userApproved => 'User approved successfully';

  @override
  String get userRejected => 'User rejected';

  @override
  String get adminAssigned => 'Admin assigned';

  @override
  String get auditResourceServiceCategory => 'Service category';

  @override
  String get auditCommissionRateUpdated => 'Commission rate updated';

  @override
  String get walletTxCredit => 'Credit';

  @override
  String get walletTxDebit => 'Debit';

  @override
  String get roleUpdated => 'Role updated';

  @override
  String get addCategory => 'Add category';

  @override
  String get deleteCategory => 'Delete category';

  @override
  String deleteCategoryConfirm(Object name) {
    return 'Delete \"$name\"? This cannot be undone.';
  }

  @override
  String get adminCategories => 'Categories';

  @override
  String get adminCategoriesSubtitle =>
      'Manage store categories, images, and display order';

  @override
  String get adminCategoriesEmpty => 'No categories yet';

  @override
  String get adminCategoriesEmptyHint =>
      'Add your first category to get started';

  @override
  String get adminHomeServiceCategories => 'Home service categories';

  @override
  String get adminHomeServiceCategoriesEmpty =>
      'No home service categories yet';

  @override
  String get adminVerificationsSubtitle =>
      'Review and approve or reject merchant and driver registrations';

  @override
  String get adminVerificationsEmpty => 'No pending requests';

  @override
  String adminPendingCount(Object count) {
    return '$count pending';
  }

  @override
  String get editCategory => 'Edit category';

  @override
  String get uploadImage => 'Upload image';

  @override
  String get removeImage => 'Remove image';

  @override
  String get cancelReservationConfirm =>
      'Are you sure you want to cancel this reservation?';

  @override
  String get add => 'Add';

  @override
  String get documentUploaded => 'Document uploaded successfully';

  @override
  String get sequence => 'Order';

  @override
  String errorOccurred(Object error) {
    return 'Error: $error';
  }

  @override
  String get todayRides => 'Today\'s Deliveries';

  @override
  String get noActiveTrip => 'No active delivery';

  @override
  String get completedTrips => 'Completed Deliveries';

  @override
  String get kpiActiveDeliveries => 'Active Deliveries';

  @override
  String get driverDuringTrip => 'During the delivery';

  @override
  String get beforeTrip => 'Before the Delivery';

  @override
  String get afterTrip => 'After the Delivery';

  @override
  String get duringTrip => 'During the Delivery';

  @override
  String get beforeTripInstructions =>
      'Confirm the pickup address. Check the order items.';

  @override
  String get afterTripInstructions =>
      'Confirm delivery completion. Collect feedback.';

  @override
  String get duringTripInstructions =>
      'Follow the route. Keep the customer updated.';

  @override
  String get notifyOnRide => 'Notify on Delivery';

  @override
  String get notifyOnRideDescription =>
      'Alert trusted contacts when a delivery starts';

  @override
  String get autoShareTrip => 'Auto-share Delivery';

  @override
  String get autoShareTripDescription =>
      'Automatically share live delivery with trusted contacts';

  @override
  String get availability => 'Availability';

  @override
  String get customersCanPlaceOrders => 'Customers can place orders';

  @override
  String get temporarilyUnavailable => 'Temporarily unavailable';

  @override
  String get storeOpenForBusiness => 'Store is open for business';

  @override
  String get availabilityHint =>
      'Turn off to apply a temporary closure. Backend remains the source of truth.';

  @override
  String get weeklySchedule => 'Weekly schedule';

  @override
  String get noScheduleSet => 'No schedule set';

  @override
  String get configureWorkingHours =>
      'Configure working hours from the merchant settings.';

  @override
  String get pendingReview => 'Pending review';

  @override
  String get notSubmitted => 'Not submitted yet';

  @override
  String get reapply => 'Re-apply';

  @override
  String get choose => 'Choose';

  @override
  String get notUploaded => 'Not uploaded';

  @override
  String get documentsSubmittedForReview => 'Documents submitted for review';

  @override
  String uploadedForReview(Object label) {
    return '$label uploaded for review';
  }

  @override
  String get replace => 'Replace';

  @override
  String get license => 'Professional License';

  @override
  String get certification => 'Certification';

  @override
  String get docPreview => 'Document preview';

  @override
  String docRemoved(Object label) {
    return '$label removed';
  }

  @override
  String get financialCenter => 'Financial Center';

  @override
  String get walletBalance => 'Wallet Balance';

  @override
  String get commission => 'Commission';

  @override
  String get noTransactionsYet => 'No transactions yet.';

  @override
  String get pleaseLogInFinances => 'Please log in to view your finances.';

  @override
  String get topUpAccount => 'Top Up Account';

  @override
  String get accountId => 'Account ID';

  @override
  String get accountType => 'Account Type';

  @override
  String get provider => 'Merchant';

  @override
  String get providerAdminLabel => 'Merchant (services)';

  @override
  String get note => 'Note';

  @override
  String get directTopupSuccess => 'Account funded successfully';

  @override
  String directTopupFailed(Object reason) {
    return 'Top-up failed: $reason';
  }

  @override
  String get accountIdRequired => 'Account ID is required';

  @override
  String get requestTopUp => 'Request top-up';

  @override
  String get noTopUpRequests => 'No top-up requests yet.';

  @override
  String topUpRequestCreated(Object code) {
    return 'Top-up request: $code';
  }

  @override
  String get submitRequest => 'Submit request';

  @override
  String get pendingTopups => 'Pending top-ups';

  @override
  String get graceLabel => 'Grace';

  @override
  String graceUsed(Object limit, Object remaining, Object used) {
    return 'Used $used / Limit $limit ($remaining remaining)';
  }

  @override
  String get topUpHistory => 'Top-up history';

  @override
  String get transferReference => 'Transfer reference (optional)';

  @override
  String get messageOptional => 'Message (optional)';

  @override
  String get paymentBankTransfer => 'Bank transfer';

  @override
  String get paymentInstapay => 'InstaPay';

  @override
  String get paymentVodafoneCash => 'Vodafone Cash';

  @override
  String get paymentWallet => 'Wallet';

  @override
  String get walletPaymentFailed => 'Insufficient wallet balance, top up first';

  @override
  String get paymentCash => 'Cash';

  @override
  String get proofOfPayment => 'Proof of payment';

  @override
  String get tapToAddProof => 'Tap to attach transfer proof';

  @override
  String get changeProof => 'Change proof';

  @override
  String get verification => 'Verification';

  @override
  String get identity => 'Identity';

  @override
  String get exitAppTitle => 'Exit app';

  @override
  String get exitAppConfirm => 'Are you sure you want to exit the app?';

  @override
  String get exitApp => 'Exit';

  @override
  String get stayInApp => 'Stay on the platform';

  @override
  String get serviceOther => 'Other';

  @override
  String get noRequestsYet => 'No requests yet';

  @override
  String get adminStartReview => 'Start review';

  @override
  String get statusPending => 'Pending';

  @override
  String get statusReviewing => 'Reviewing';

  @override
  String get statusApproved => 'Approved';

  @override
  String get statusRejected => 'Rejected';

  @override
  String get statusCompleted => 'Completed';

  @override
  String get statusCancelled => 'Cancelled';

  @override
  String get pickupAddress => 'Pickup address';

  @override
  String get dropoffAddress => 'Drop-off address';

  @override
  String get myRequests => 'My requests';

  @override
  String get noProvidersFound => 'No service providers found';

  @override
  String get noProvidersNearby =>
      'No service providers near you. Try a larger radius or check back later';

  @override
  String get searchRadius => 'Search radius';

  @override
  String get perHour => '/ hour';

  @override
  String get scheduledTime => 'Scheduled time (optional)';

  @override
  String get openInMaps => 'Open in maps';

  @override
  String get chooseDateTime => 'Choose date & time';

  @override
  String get editScheduleTime => 'Edit';

  @override
  String get placeAndMap => 'Place & map';

  @override
  String get openInMapsHint => 'View the driver\'s car location on the map';

  @override
  String get fillRequiredFields => 'Please fill in all required fields';

  @override
  String get enterPickupHint => 'e.g. 15 Talaat Harb St, Downtown';

  @override
  String get enterDropoffHint => 'e.g. New Cairo, Fifth Settlement';

  @override
  String get enterPhoneHint => 'e.g. 01012345678';

  @override
  String get enterNoteHint => 'Optional note for the driver';

  @override
  String get seatsLabel => 'seats';

  @override
  String get rateProvider => 'Rate your merchant';

  @override
  String get rateService => 'Rate this service';

  @override
  String get rateUs => 'Rate Us';

  @override
  String get moderationSection => 'Content Moderation';

  @override
  String get adminReviewsModeration => 'Reviews Moderation';

  @override
  String get merchantReviews => 'Merchant Reviews';

  @override
  String get serviceReviews => 'Service Reviews';

  @override
  String get deleteReviewAction => 'Delete Review';

  @override
  String get confirmDeleteReview =>
      'Delete this review and its comment permanently?';

  @override
  String get deleteMerchant => 'Delete Merchant';

  @override
  String get confirmDeleteMerchant =>
      'Deleting the merchant permanently removes all its products and reviews. Continue?';

  @override
  String get demoShop => 'Demo shop';

  @override
  String get markDemoShop => 'Mark as demo shop';

  @override
  String get unmarkDemoShop => 'Unmark demo shop';

  @override
  String get purgeDemoShop => 'Remove demo shop completely';

  @override
  String get purgeDemoShopConfirm =>
      'This permanently deletes the shop and EVERYTHING under it: products, orders, rides, reviews, payouts and ledger rows. This cannot be undone. Type the shop name below to confirm.';

  @override
  String get purgeDemoShopTypeName => 'Type the shop name';

  @override
  String get demoShopPurged => 'Demo shop removed completely';

  @override
  String get demoShopPurgeFailed => 'Could not remove the demo shop';

  @override
  String get demoShopMarked => 'Marked as demo shop';

  @override
  String get demoShopUnmarked => 'Demo mark removed';

  @override
  String get deleted => 'Deleted successfully';

  @override
  String get deleteFailed => 'Delete failed, try again';

  @override
  String get deleteSoftFailed =>
      'Cannot hard-delete (referenced by past orders); item was hidden instead';

  @override
  String get checkForUpdate => 'Check for update';

  @override
  String get checkingForUpdate => 'Checking for update…';

  @override
  String get youAreUpToDate => 'You\'re on the latest version';

  @override
  String get updateAvailableNow => 'A new version is available';

  @override
  String get serviceCategoryDoctor => 'Doctor Booking';

  @override
  String get serviceCategoryNurse => 'Nursing';

  @override
  String get serviceCategoryTeacher => 'Tutoring';

  @override
  String get serviceCategoryBarber => 'Barber';

  @override
  String get serviceCategoryPlumbing => 'Plumbing';

  @override
  String get serviceCategoryElectrical => 'Electrical';

  @override
  String get serviceCategoryCarpentry => 'Carpentry';

  @override
  String get serviceCategoryPainting => 'Painting';

  @override
  String get serviceCategoryCleaning => 'Cleaning';

  @override
  String get serviceCategoryAcMaintenance => 'AC Maintenance';

  @override
  String get serviceCategoryPipeChange => 'Pipe Change';

  @override
  String get serviceCategoryPlastering => 'Plastering';

  @override
  String get serviceCategoryCarpetCleaning => 'Carpet Cleaning';

  @override
  String get serviceCategoryDishRepair => 'Dish Repair';

  @override
  String get serviceCategoryPestControl => 'Pest Control';

  @override
  String get serviceCategoryApplianceRepair => 'Appliance Repair';

  @override
  String get selectAll => 'Select all';

  @override
  String selectedCount(int count) {
    return '$count selected';
  }

  @override
  String get adminManagementMode => 'Management Mode';

  @override
  String get inventory => 'Inventory';

  @override
  String get noInventoryItems => 'No inventory yet';

  @override
  String get noInventoryItemsDescription =>
      'Add products and set their stock to start tracking inventory.';

  @override
  String get products => 'Products';

  @override
  String get lowStock => 'Low stock';

  @override
  String get stockQuantity => 'Stock quantity';

  @override
  String get lowStockThreshold => 'Low stock alert at';

  @override
  String get availableLabel => 'available';

  @override
  String get noMerchantAccount => 'No merchant account';

  @override
  String get noMerchantAccountDescription =>
      'This account is not linked to a merchant store yet.';

  @override
  String get refresh => 'Refresh';

  @override
  String get storefront => 'Storefront';

  @override
  String get storeIdentity => 'Store identity';

  @override
  String get storeName => 'Store name';

  @override
  String get logoUrl => 'Logo URL';

  @override
  String get deliveryPolicy => 'Delivery policy';

  @override
  String get storefrontAdminManaged =>
      'Delivery fee, minimum order, delivery time and store category are set by the admin.';

  @override
  String get deliveryTimeMinutes => 'Delivery time (minutes)';

  @override
  String get openAlerts => 'Open';

  @override
  String get markResolved => 'Resolve';

  @override
  String get dismiss => 'Dismiss';

  @override
  String get auditLog => 'Audit log';

  @override
  String get noAuditEntries => 'No audit entries';

  @override
  String get noAuditEntriesDescription =>
      'Administrative actions will appear here.';

  @override
  String get searchAudit => 'Search actions or resources';

  @override
  String get assignToMe => 'Assign to me';

  @override
  String get complaintAssignedToYou => 'The complaint is now assigned to you.';

  @override
  String get bookings => 'bookings';

  @override
  String get slaCompliance => 'SLA';

  @override
  String get deliveryRides => 'Rides';

  @override
  String get deliveryDetails => 'Delivery details';

  @override
  String get otpPrompt => 'Enter the confirmation code';

  @override
  String get arriveAtPickup => 'Arrived at pickup';

  @override
  String get startDelivery => 'Start delivery';

  @override
  String get completeDelivery => 'Complete delivery';

  @override
  String get orderNotFound => 'Order not found';

  @override
  String get items => 'Items';

  @override
  String get fare => 'Fare';

  @override
  String expectedMinutes(Object minutes) {
    return '$minutes min';
  }

  @override
  String expectedKm(Object km) {
    return '$km km';
  }

  @override
  String get selectServiceProvider => 'Choose a service provider';

  @override
  String get noProvidersDescription => 'Try changing the date or time.';

  @override
  String get bookingDateTime => 'Booking date and time';

  @override
  String get problemDescriptionHint => 'Describe the problem in detail...';

  @override
  String get additionalNotes => 'Additional notes (optional)';

  @override
  String get submitSettlement => 'Submit Settlement';

  @override
  String get instapay => 'InstaPay';

  @override
  String get settlementSubmitted => 'Settlement submitted';

  @override
  String get settlements => 'Settlements';

  @override
  String get addPlatformReceivingAccount => 'Add Platform Receiving Account';

  @override
  String get receivingAccountAdded => 'Receiving account added';

  @override
  String get addReceivingWallet => 'Add Receiving Wallet';

  @override
  String get receivingWalletAdded => 'Receiving wallet added';

  @override
  String get receivingAccounts => 'Receiving Accounts';

  @override
  String get globalFinancialAudit => 'Global Financial Audit';

  @override
  String get byRegion => 'By region';

  @override
  String get recentCollections => 'Recent collections';

  @override
  String get recentSettlements => 'Recent settlements';

  @override
  String get graceLimitUpdated => 'Grace limit updated';

  @override
  String get graceManagement => 'Grace Management';

  @override
  String get fetch => 'Fetch';

  @override
  String get updateGraceLimit => 'Update Grace Limit';

  @override
  String get regionalCollections => 'Regional Collections';

  @override
  String get settlementApproved => 'Settlement approved';

  @override
  String get settlementRejected => 'Settlement rejected';

  @override
  String get confirmApprove => 'Approve';

  @override
  String get confirmReject => 'Reject';

  @override
  String get areYouSure => 'Are you sure?';

  @override
  String get topupApproved => 'Top-up approved';

  @override
  String get topupRejected => 'Top-up rejected';

  @override
  String get rejectReason => 'Rejection reason';

  @override
  String get reviewedByAdmin => 'Reviewed by admin';

  @override
  String topupConfirmBody(Object amount, Object symbol) {
    return 'Approve the top-up of $amount $symbol? It will be credited to the member wallet immediately.';
  }

  @override
  String get approveConfirmBody =>
      'Approve this settlement? The amount will be released.';

  @override
  String get rejectConfirmBody =>
      'Reject this settlement? This cannot be undone from this screen.';

  @override
  String get approveDeletionTitle => 'Approve account deletion?';

  @override
  String get approveDeletionBody =>
      'This permanently deletes the member account and its data. It cannot be undone.';

  @override
  String get rejectDeletionTitle => 'Reject this deletion request?';

  @override
  String get permanentActionWarning => 'This action is permanent';

  @override
  String suspendDriverBody(Object name) {
    return 'Suspend $name? They will stop receiving delivery offers until reactivated.';
  }

  @override
  String get operationFailed => 'Operation failed';

  @override
  String get nameInArabic => 'Name in Arabic';

  @override
  String get categoryName => 'Category name';

  @override
  String get increase => 'Increase';

  @override
  String get decrease => 'Decrease';

  @override
  String get showPassword => 'Show password';

  @override
  String get moveUp => 'Move up';

  @override
  String get openDetails => 'Open details';

  @override
  String get errorTimeout => 'The request took too long. Please try again.';

  @override
  String get errorUnauthenticated =>
      'Your session has expired. Please sign in again.';

  @override
  String get errorForbidden => 'You do not have permission to do that.';

  @override
  String get unsupportedImageType =>
      'This file type isn\'t supported. Choose a photo';

  @override
  String get imageTooLarge => 'The photo is too big. It must be 5 MB or less';

  @override
  String get errorNotFound => 'That item is no longer available.';

  @override
  String get errorConflict =>
      'Something changed while you were working. Refresh and try again.';

  @override
  String get errorServerIssue =>
      'A server error occurred. Please try again shortly.';

  @override
  String get adminDashboardOverview => 'Dashboard Overview';

  @override
  String get adminDashboardOverviewSubtitle =>
      'Live platform counters at a glance';

  @override
  String get adminLoadingLiveStats => 'Loading live stats…';

  @override
  String get adminTotalUsers => 'Total Users';

  @override
  String get adminTotalMerchants => 'Total Merchants';

  @override
  String get adminTotalOrders => 'Total Orders';

  @override
  String get adminActiveDrivers => 'Active Drivers';

  @override
  String get adminServiceBookings => 'Service Bookings';

  @override
  String get noSettlementsYet => 'No settlements yet.';

  @override
  String get submitSettlementHint =>
      'Submit a settlement to move collected funds.';

  @override
  String get lookupAccount => 'Lookup Account';

  @override
  String get noGraceAccount => 'No account';

  @override
  String get graceAccountHint =>
      'Enter a valid account UUID to manage its grace limit.';

  @override
  String get currentGrace => 'Current Grace';

  @override
  String get platformReceivingAccounts => 'Platform Receiving Accounts';

  @override
  String get methodType => 'Method type';

  @override
  String get displayNameLabel => 'Display name';

  @override
  String get accountNameLabel => 'Account name';

  @override
  String get accountNumberLabel => 'Account number';

  @override
  String get walletNumberLabel => 'Wallet number';

  @override
  String get instructionsLabel => 'Instructions';

  @override
  String get regionIdLabel => 'Region ID (UUID)';

  @override
  String get addLabel => 'Add';

  @override
  String get rejectTopUpTitle => 'Reject Top-Up';

  @override
  String get rejectTopUpReasonHint => 'Reason (required)';

  @override
  String get adminLabel => 'Admin';

  @override
  String get noTopUpRequestsScope =>
      'There are no top-up requests in this scope.';

  @override
  String get settlementsGraceLimit => 'New grace limit';

  @override
  String get settlementsGraceLimitHint => '0, 1, 2, 3, 4, 5, 6, 10 ...';

  @override
  String get adminOwnerGlobalAudit => 'Owner Global Audit';

  @override
  String get chatPermissionsShort => 'Chat Access';

  @override
  String get registerWithPhoneFast =>
      'Quick Registration with Phone & WhatsApp';

  @override
  String get verifyViaWhatsApp => 'Verify via WhatsApp';

  @override
  String get phoneChangeUnavailable =>
      'Your phone number is linked to WhatsApp verification and cannot be changed here.';

  @override
  String get phoneNotVerifiedHint =>
      'Saved as a contact number (not used to sign in)';

  @override
  String get phoneAlreadyRegistered =>
      'This phone number is already registered. Sign in or reset your password.';

  @override
  String get phoneIdentityMismatch =>
      'The verified number does not match this registration. Check your number and verify it again.';

  @override
  String get phoneSignupRequired =>
      'Use your phone number and WhatsApp verification, or continue with Google.';

  @override
  String get whatsappOtpTitle => 'WhatsApp Account Verification';

  @override
  String get whatsappOtpSubtitle =>
      'Open WhatsApp and send the verification message from the number you entered. We will confirm it automatically.';

  @override
  String get sendCodeViaWhatsApp => 'Send Verification via WhatsApp';

  @override
  String get openWhatsAppToVerify => 'Open WhatsApp to Activate';

  @override
  String whatsappCodeSentBanner(String code) {
    return 'Verification message code: $code';
  }

  @override
  String get enterOtpCode => 'Enter 6-digit verification code';

  @override
  String get verifyAndActivateAccount => 'Verify & Activate Account';

  @override
  String get resendWhatsAppCode => 'Resend Code';

  @override
  String get whatsappYourCodeLabel => 'Your verification code';

  @override
  String get copyOtpCode => 'Copy code';

  @override
  String get otpCodeCopied => 'Code copied';

  @override
  String get whatsappWaitingAuto =>
      'Waiting for WhatsApp confirmation. This screen updates automatically once your message arrives.';

  @override
  String otpExpiresIn(String time) {
    return 'Code expires in $time';
  }

  @override
  String get otpExpiredTitle => 'Code expired';

  @override
  String get otpExpiredBody =>
      'Codes last 10 minutes. Get a fresh one - it takes seconds.';

  @override
  String get requestNewOtpCode => 'Get a new code';

  @override
  String otpNotConfirmedYet(String phone) {
    return 'Not confirmed yet. Make sure you sent the message from your WhatsApp ($phone), then give it a few seconds.';
  }

  @override
  String get wrongPhoneNumberHint =>
      'Wrong number? Close this and go back to edit it.';

  @override
  String resendOtpAvailableIn(String time) {
    return 'Resend available in $time';
  }

  @override
  String get retryRequest => 'Try again';

  @override
  String get iSentItCheckNow => 'I\'ve sent it - check now';

  @override
  String get phoneOrEmailOrUsername => 'Phone Number or Username';

  @override
  String get phoneOptionalEmailHint =>
      'Email (Optional - auto-generated from phone if left blank)';

  @override
  String get whatsappVerifiedSuccess =>
      'Phone number verified via WhatsApp successfully!';

  @override
  String get invalidOtpCode => 'Invalid or expired verification code.';

  @override
  String get pickLocationOnMap => 'Pick Exact Location on Map';

  @override
  String get pickLocationOnMapCompact => 'Pick location';

  @override
  String get exactLocationRequired =>
      'Pick your exact location on the map so the courier can find you.';

  @override
  String get pickOnMap => 'Pick on map';

  @override
  String get smartGpsHighPrecision => 'Ultra-Precise Smart GPS';

  @override
  String get acquiringHighAccuracyGps =>
      'Locking onto high-precision satellite signal…';

  @override
  String get acquiringLocationCompact => 'Finding location';

  @override
  String gpsLockedWithinMeters(String meters) {
    return 'High-accuracy GPS locked (±${meters}m)';
  }

  @override
  String gpsAccuracyCompact(String meters) {
    return '±${meters}m accuracy';
  }

  @override
  String get dragMapToRefineLocation =>
      'Move the map to place the pin at your exact doorstep';

  @override
  String get dragMapToRefineLocationCompact =>
      'Drag the map to choose the location';

  @override
  String get confirmSelectedLocation => 'Confirm Exact Location';

  @override
  String get selectedAddressLabel => 'Selected Location';

  @override
  String get useSmartGpsLocation => 'Detect My Location Precisely';

  @override
  String get requireProviderDocumentsTitle =>
      'Require Merchant Store Documents';

  @override
  String get requireProviderDocumentsSubtitle =>
      'When disabled, restaurants and merchants can register and operate immediately without uploading store papers.';

  @override
  String get ownerExclusiveControlBadge => 'Owner Exclusive Authority';

  @override
  String get providerDocumentsDisabledNotice =>
      'Fast Launch Mode Active: Document upload is currently waived by the platform owner.';

  @override
  String get providerDocumentsOptionalBadge =>
      'Optional during initial launch phase';

  @override
  String get navigateToPickup => 'Navigate to Pickup';

  @override
  String get navigateToCustomer => 'Navigate to Customer';

  @override
  String get callCustomer => 'Call Customer';

  @override
  String get whatsappCustomer => 'WhatsApp Customer';

  @override
  String get callMerchant => 'Call Store';

  @override
  String get whatsappMerchant => 'WhatsApp Store';

  @override
  String get liveDeliveryMapTitle => 'Live Route & Customer Map';

  @override
  String get pickupPointLabel => 'Pickup Point (Store)';

  @override
  String get dropoffPointLabel => 'Dropoff Point (Customer)';

  @override
  String get orderItemsSummary => 'Order Items';

  @override
  String get deliveryNotesLabel => 'Delivery Notes';

  @override
  String estimatedMinutesValue(int minutes) {
    return '$minutes min';
  }

  @override
  String get confirmCancelDeliveryTitle => 'Cancel Active Delivery?';

  @override
  String get confirmCancelDeliveryBody =>
      'Are you sure you want to cancel this delivery assignment?';

  @override
  String get reportIncidentTitle => 'Report a problem';

  @override
  String get reportIncidentBody =>
      'The order is already with the driver, so it can\'t simply be cancelled. Report the problem and support will step in.';

  @override
  String get incidentKindBreakdown => 'Vehicle breakdown';

  @override
  String get incidentKindAccident => 'Accident';

  @override
  String get incidentKindGoodsDamaged => 'Goods damaged';

  @override
  String get incidentKindCustomerUnreachable => 'Customer unreachable';

  @override
  String get incidentKindOther => 'Something else';

  @override
  String get incidentNoteHint => 'What happened? (optional)';

  @override
  String get incidentReported => 'Report sent. Support will take it from here.';

  @override
  String get sendReport => 'Send report';

  @override
  String get radarSearchingForOrders =>
      'Scanning nearby zones for incoming orders…';

  @override
  String get onlineReadyForOrders => 'You are Online & Ready for Orders';

  @override
  String get offlineTapToGoOnline =>
      'You are Offline — Toggle to receive orders';

  @override
  String get pickStoreLocationOnMap => 'Set Store Location on Map';

  @override
  String get useCurrentStoreGps => 'Use Current GPS for Store';

  @override
  String get storeCoordinatesSaved => 'Store map coordinates updated';

  @override
  String get copyHoursToAllDays => 'Apply to All Days';

  @override
  String get uploadProductPhoto => 'Upload Product Photo';

  @override
  String get productImagesTitle => 'Product photos';

  @override
  String productImagesCount(String count, String max) {
    return '$count of $max';
  }

  @override
  String get productImagesHint =>
      'Long-press and drag to reorder. The first photo is the main one.';

  @override
  String get productImagesLoadFailed =>
      'We couldn\'t load this product\'s photos. Retry before editing them.';

  @override
  String get productImagesAdd => 'Add photos';

  @override
  String get productImagesMainBadge => 'Main';

  @override
  String get productImagesRemove => 'Remove photo';

  @override
  String productImagesLimit(String max) {
    return 'You can add up to $max photos per product.';
  }

  @override
  String get productImagesFormats =>
      'JPG, PNG or WebP, up to 5 MB each. Photos are resized automatically so they load fast on older phones.';

  @override
  String productGalleryPhotoLabel(String n, String total) {
    return 'Photo $n of $total';
  }

  @override
  String get toggleProductAvailability => 'Toggle Availability';

  @override
  String get startOrderDelivery => 'Out for Delivery';

  @override
  String get orderCustomerPhone => 'Customer Phone';

  @override
  String get orderDeliveryAddress => 'Delivery Address';

  @override
  String get orderSpecialNotes => 'Special Instructions';

  @override
  String get autoProvisionedStoreReady =>
      'Your store profile is active and ready';

  @override
  String get dispatchDeliveryDriver => 'Dispatch Delivery Driver';

  @override
  String get driverDispatchedSuccess => 'Delivery driver dispatch requested!';

  @override
  String get storeOpenStatus => 'Store is Open & Receiving Orders';

  @override
  String get storeClosedStatus => 'Store is Currently Closed';

  @override
  String get uploadStoreLogo => 'Upload Store Logo';

  @override
  String get uploadStoreCover => 'Upload Cover Photo';

  @override
  String get storeCategoryLabel => 'Store / Service Category';

  @override
  String get serviceBookingsTitle => 'Service Bookings';

  @override
  String get tableReservationsTitle => 'Table Reservations';

  @override
  String get markSeated => 'Mark Seated';

  @override
  String get markCompleted => 'Mark Completed';

  @override
  String guestsCount(int count) {
    return '$count guests';
  }

  @override
  String get primaryBranchBadge => 'Primary';

  @override
  String get branchDeleted => 'Branch deleted';

  @override
  String get merchantReplyLabel => 'Store Reply';

  @override
  String get writeReplyHint => 'Write your reply to the customer…';

  @override
  String get receivingAccountTitle =>
      'Platform Receiving Account (Transfer To)';

  @override
  String get copyAccountNumber => 'Copy Account / Wallet Number';

  @override
  String get viewDocumentTooltip => 'Preview Document';

  @override
  String get switchWorkspace => 'Switch Service / Workspace';

  @override
  String get activeWorkspaceLabel => 'Active Business Line';

  @override
  String get requestAdditionalService => 'Add Another Business / Service';

  @override
  String get additionalServiceHint =>
      'Apply to operate an additional service line under one account (requires Admin approval).';

  @override
  String get serviceDisplayName => 'Business / Service Name';

  @override
  String get serviceRequestSubmitted =>
      'Request sent! Awaiting Admin approval.';

  @override
  String get ownerAllModesUnlocked =>
      'Owner Access: All Service Verticals Unlocked';

  @override
  String get multiServiceRequestsTitle => 'Multi-Service Expansion Requests';

  @override
  String get noMultiServiceRequests => 'No pending multi-service requests';

  @override
  String minutesAgoShort(int minutes) {
    return '${minutes}m';
  }

  @override
  String hoursAgoShort(int hours) {
    return '${hours}h';
  }

  @override
  String daysAgoShort(int days) {
    return '${days}d';
  }

  @override
  String get openMenuTooltip => 'Menu';

  @override
  String get notificationsTooltip => 'Notifications';

  @override
  String get tapToAnswer => 'Tap to answer';

  @override
  String get pushChannelName => 'Delwaqty Notifications';

  @override
  String get pushChannelDescription =>
      'Orders, rides, messages, and important updates';

  @override
  String get notifNewSupportMessageTitle => 'New support message';

  @override
  String get notifNewSupportMessageBody =>
      'You have a new reply in support chat';

  @override
  String get notifNewCustomerMessageTitle => 'New customer message';

  @override
  String get notifNewCustomerMessageBody =>
      'A customer replied in support chat';

  @override
  String get notifSupportEscalatedTitle => 'Support chat escalated';

  @override
  String get notifSupportEscalatedBody =>
      'Your chat has been escalated to the next support level.';

  @override
  String get notifEmergencySupportTitle => 'EMERGENCY support request';

  @override
  String get notifEmergencySupportBody => 'Immediate assistance required.';

  @override
  String get notifNewComplaintTitle => 'New complaint';

  @override
  String get notifNewComplaintBody => 'A new complaint requires review';

  @override
  String get notifComplaintUpdateTitle => 'Complaint update';

  @override
  String get notifComplaintUpdateBody =>
      'Your complaint status has been updated';

  @override
  String get notifVerificationApprovedTitle => 'Account Verified';

  @override
  String get notifVerificationApprovedBody =>
      'Your account verification has been approved.';

  @override
  String get notifVerificationRejectedTitle => 'Verification Update';

  @override
  String get notifVerificationRejectedBody =>
      'Your verification needs attention. Please check the details.';

  @override
  String get notifTopupApprovedTitle => 'Top-up Approved';

  @override
  String get notifTopupApprovedBody =>
      'Your wallet top-up request has been approved and credited.';

  @override
  String get notifWalletCreditedTitle => 'Wallet Credited';

  @override
  String get notifWalletCreditedBody =>
      'Your wallet balance has been updated by administration.';

  @override
  String get notifServiceApprovedTitle => 'Service Line Approved';

  @override
  String get notifServiceApprovedBody =>
      'Your additional service line has been approved.';

  @override
  String get notifServiceRejectedTitle => 'Service Line Update';

  @override
  String get notifServiceRejectedBody =>
      'Your additional service line request was reviewed.';

  @override
  String get clearCartTitle => 'Clear cart?';

  @override
  String get clearCartConfirm =>
      'Are you sure you want to remove all items from your cart?';

  @override
  String confirmTopUpMessage(String amount, String currency) {
    return 'Top up your wallet with $amount $currency?';
  }

  @override
  String confirmWithdrawAmount(String amount, String currency) {
    return 'Withdraw $amount $currency?';
  }

  @override
  String get confirmBookingMessage => 'Confirm booking this service?';

  @override
  String get addressRequired => 'Please enter a delivery address';

  @override
  String get orderCancelled => 'Order cancelled';

  @override
  String get rateDriver => 'Rate driver';

  @override
  String get deliveryDriver => 'Delivery Driver';

  @override
  String get serviceProvider => 'Merchant';

  @override
  String get lowPriority => 'Low';

  @override
  String get mediumPriority => 'Medium';

  @override
  String get highPriority => 'High';

  @override
  String get promotion => 'Promotion';

  @override
  String get draft => 'Draft';

  @override
  String get searchHintRestaurants => 'Search restaurants or meals...';

  @override
  String get searchHintMarket => 'Search groceries or products...';

  @override
  String get searchHintServices => 'Search services or repairs...';

  @override
  String get searchHintDelivery => 'Search food or fast delivery...';

  @override
  String get orderNowFast => 'Instant pickup & delivery anywhere';

  @override
  String get adminBannersTitle => 'Banners & Ads';

  @override
  String get createBanner => 'Create Banner Ad';

  @override
  String get targetScope => 'Target Audience';

  @override
  String get allEgypt => 'All Egypt';

  @override
  String get specificGovernorate => 'Specific Governorate';

  @override
  String get bannerTitleAr => 'Title (Arabic)';

  @override
  String get bannerTitleEn => 'Title (English)';

  @override
  String get bannerSubtitleAr => 'Subtitle (Arabic)';

  @override
  String get bannerSubtitleEn => 'Subtitle (English)';

  @override
  String get selectBannerImage => 'Select Banner Image';

  @override
  String get submitForApproval => 'Submit for Approval';

  @override
  String get publishNow => 'Publish Now';

  @override
  String get pauseBanner => 'Pause';

  @override
  String get resumeBanner => 'Resume';

  @override
  String get bannerSubmitted => 'Banner submitted for admin approval';

  @override
  String get bannerPublished => 'Banner published successfully';

  @override
  String get scheduleBanner => 'Schedule (Optional)';

  @override
  String get editBanner => 'Edit Banner';

  @override
  String get deleteBanner => 'Delete Banner';

  @override
  String get bannerUpdated => 'Banner updated successfully';

  @override
  String get bannerDeleted => 'Banner deleted successfully';

  @override
  String get manageRegions => 'Regions & Boundaries';

  @override
  String get addSubRegion => 'Add City / Village / Locality';

  @override
  String get regionCoordinates => 'Location Coordinates';

  @override
  String get boundaryRadiusKm => 'Boundary Radius (km)';

  @override
  String get pickFromMap => 'Pick on Map';

  @override
  String get topUpRequestSubmitted =>
      'Top-up request submitted. Your wallet will be credited after review.';

  @override
  String get adjustWallet => 'Adjust wallet';

  @override
  String adjustWalletSuccess(String balance) {
    return 'Wallet adjusted. New balance: $balance';
  }

  @override
  String adjustWalletFailed(String code) {
    return 'Wallet adjustment failed: $code';
  }

  @override
  String get noteRequired => 'A note is required for adjustments';

  @override
  String get signedAmountHint => 'Use a negative amount to debit (e.g. -750)';

  @override
  String get reviewDriverDocuments => 'Review driver documents';

  @override
  String get driverDocumentsReviewedIdOnly => 'I reviewed the national ID';

  @override
  String get driverDocumentsReviewedAll =>
      'I reviewed the national ID, the driving license and the vehicle registration';

  @override
  String get driverRequiredDocuments =>
      'Upload your national ID before submitting. The driving license and vehicle registration are optional.';

  @override
  String get driverActiveVehicleRequired =>
      'Add an active vehicle before submitting your application.';

  @override
  String get identityDocumentSubtitle => 'National ID card';

  @override
  String get documentRequiredLabel => 'Required';

  @override
  String get documentOptionalLabel => 'Optional';

  @override
  String get documentOptionalHint => 'Not required to activate your account';

  @override
  String get documentRequiredHint => 'Required to activate your account';

  @override
  String get documentUploadedShort => 'Uploaded';

  @override
  String get documentNotUploadedLabel => 'Not uploaded';

  @override
  String get documentsCompleteTitle => 'Ready to activate';

  @override
  String get onboardingMissingRequiredDocument =>
      'A required document is still missing. Upload it to continue.';

  @override
  String get onboardingDocumentsRuleUnconfirmed =>
      'We could not confirm which documents are required. We will confirm when you submit.';

  @override
  String get nationalIdRejectedSentence =>
      'Your national ID was rejected. Upload a new photo and we will review it again.';

  @override
  String get documentsCompleteBody =>
      'Your national ID is required. The driving license and vehicle registration are optional, and so is every other document on this screen.';

  @override
  String get nationalIdUploadedShort => 'National ID uploaded.';

  @override
  String get onboardingDocumentsLead =>
      'Your national ID is the only document required.';

  @override
  String get onboardingDocumentsLeadAll =>
      'Your national ID, driving license and vehicle registration are required.';

  @override
  String get onboardingNoOtherDocuments =>
      'No other document will be asked for';

  @override
  String get driverDocumentsMissingForReview =>
      'This captain is missing a required document.';

  @override
  String get pickupHandoffCode => 'Pickup handoff code';

  @override
  String get recipientHandoffCode => 'Recipient handoff code';

  @override
  String get pickupHandoffHint =>
      'Give this code to the driver only when handing over the items.';

  @override
  String get recipientHandoffHint =>
      'Give this code to the driver only after receiving the items. For another recipient, share it with them, not the driver.';

  @override
  String get showHandoffCode => 'Show handoff code';

  @override
  String get askRecipientHandoff =>
      'Ask the recipient for their code after handing over the items.';

  @override
  String get askPickupHandoff =>
      'Ask the merchant or sender for their code when collecting the items.';

  @override
  String get adminUsersPageSubtitle =>
      'Every registered account on the platform';

  @override
  String get adminUsersSearchHint => 'Search by name, email, or phone...';

  @override
  String get adminUsersListForbidden =>
      'You don\'t have permission to list users.';

  @override
  String get adminUsersInvalidRole => 'Unknown role filter.';

  @override
  String get joinedDate => 'Joined';

  @override
  String get posCashier => 'Cashier (POS)';

  @override
  String get posCompleteSale => 'Complete Sale';

  @override
  String get posSaleComplete => 'Sale completed';

  @override
  String get posSaleTotal => 'Charged total';

  @override
  String get posCustomerNameOptional => 'Customer name (optional)';

  @override
  String get posTapToAdd => 'Tap a product to add it';

  @override
  String get posVodafoneCash => 'Vodafone Cash';

  @override
  String get posSaleFailed => 'Sale failed';

  @override
  String get posNoProducts => 'No sellable products yet';

  @override
  String get each => 'each';

  @override
  String get mapUnavailableOnWeb =>
      'Map preview is unavailable in the browser. Search for your address above or use Detect My Location.';

  @override
  String get mapUnavailableOnWebRide =>
      'Map preview is not available in the browser. Use the Navigate buttons below.';

  @override
  String get webMapSearchHint =>
      'Search for your address or tap Detect My Location';

  @override
  String get locationConfirmFailed =>
      'Couldn\'t confirm the location. Check your connection and try again.';

  @override
  String get earningsEmptyTitle => 'No earnings yet';

  @override
  String get earningsEmptyBody =>
      'Go online and accept your first delivery to start earning. Your balance, bonuses and payouts will show up here.';

  @override
  String checkoutOutOfStock(String product) {
    return '$product is out of stock';
  }

  @override
  String checkoutProductUnavailable(String product) {
    return '$product is no longer available';
  }

  @override
  String get checkoutMerchantUnavailable =>
      'This store is unavailable right now';

  @override
  String get checkoutEmptyCartError => 'Your cart is empty';

  @override
  String checkoutBelowMinOrder(String amount) {
    return 'This store requires a minimum order of $amount';
  }

  @override
  String get checkoutCouponInvalid =>
      'This coupon cannot be used for this order';

  @override
  String get checkoutWalletNotAvailable =>
      'Wallet payment is not available yet. Please pay cash on delivery.';

  @override
  String get checkoutCardNotAvailable =>
      'Card payment is not available. Please pay cash on delivery.';

  @override
  String get checkoutMissingDeliveryLocation =>
      'Please choose a delivery location on the map';

  @override
  String get checkoutDeliveryOutOfZone =>
      'This store doesn\'t deliver to this address. Please pick a closer delivery address';

  @override
  String get checkoutAccountSuspended =>
      'Your account cannot place orders right now';

  @override
  String get checkoutRecipientPhoneRequired =>
      'Add a phone number the captain can call, then try again';

  @override
  String get checkoutRecipientNameRequired =>
      'Add the name of the person receiving the order, then try again';

  @override
  String get checkoutItemOutOfStock => 'This item is out of stock';

  @override
  String checkoutRequiredModifier(Object group) {
    return 'Please choose an option for: $group';
  }

  @override
  String checkoutModifierMaxExceeded(Object group) {
    return 'Too many options chosen for: $group';
  }

  @override
  String get checkoutCommissionRateMissing =>
      'The commission rate for this order isn\'t set up yet, so it can\'t be completed. Please try again later.';

  @override
  String get checkoutIdempotencyMismatch =>
      'Your order changed while it was being placed. Please review your cart and try again.';

  @override
  String acceptRideWithFare(Object fare) {
    return 'Accept ride · $fare';
  }

  @override
  String get decline => 'Decline';

  @override
  String get offerTimedOut =>
      'Request timed out. It will be offered to another driver.';

  @override
  String get wentOfflineLocation =>
      'Location updates stopped, so you were set offline. Go online again when you are back.';

  @override
  String get deliveryCompletedSuccess => 'Delivery completed.';

  @override
  String deliveryCompletedEarnings(Object amount) {
    return 'Delivery completed. You earned $amount.';
  }

  @override
  String get pickupLabel => 'Pickup';

  @override
  String get dropoffLabel => 'Dropoff';

  @override
  String get secondsUnit => 'sec';

  @override
  String get offerAddressAfterAccept => 'Address shown after you accept';

  @override
  String kmAway(Object km) {
    return '$km km away';
  }

  @override
  String minutesAway(Object minutes) {
    return '$minutes min';
  }

  @override
  String sinceMinutesAgo(Object minutes) {
    return '$minutes min ago';
  }

  @override
  String sinceHoursAgo(Object hours) {
    return '$hours h ago';
  }

  @override
  String get posCharge => 'Charge';

  @override
  String get authBrandingMerchant => 'Run your shop from one place';

  @override
  String get authBrandingDriver => 'Work on your time, earn daily';

  @override
  String get authBrandingAdmin => 'Delwaqty control panel';

  @override
  String stepXOfY(Object current, Object total) {
    return 'Step $current of $total';
  }

  @override
  String get errorRetryCta => 'Try again';

  @override
  String get noDriversYetAutoRetry =>
      'No drivers free yet. We keep retrying automatically; tap dispatch to retry now.';

  @override
  String get posModifierRequired => 'Required';

  @override
  String get posModifierConfirm => 'Add to cart';

  @override
  String get posErrModifierRequired =>
      'A required option is missing for one of the items';

  @override
  String get posErrModifierMax =>
      'Too many options selected for one of the items';

  @override
  String get posErrModifierInvalid =>
      'One of the selected options is not valid';

  @override
  String get posErrStock => 'Not enough stock for one of the items';

  @override
  String get posErrRecordsIncomplete =>
      'The batch records for this product do not match its stock. Count the product and fix the quantity so you can sell it.';

  @override
  String get posErrUnavailable => 'One of the items is no longer available';

  @override
  String get posErrInvalidQty => 'Invalid quantity for one of the items';

  @override
  String get posErrMerchantSuspended =>
      'This shop is suspended — selling is stopped. Contact support.';

  @override
  String get posErrMerchantAccountSuspended =>
      'The shop owner\'s account is suspended — selling is stopped. Contact support.';

  @override
  String get posErrLicenseRequired =>
      'The cashier subscription is missing or expired — renew it to keep selling.';

  @override
  String get posCashReceived => 'Amount received (cash)';

  @override
  String get posChangeDue => 'Change due';

  @override
  String get posTenderedShort => 'The amount received is less than the total';

  @override
  String get posErrTenderedShort =>
      'The amount received is less than the sale total';

  @override
  String get posTransferRef => 'Transfer reference';

  @override
  String get posErrTransferRef =>
      'Enter the transfer reference (6 to 64 characters) so the transfer can be matched';

  @override
  String get posScanBarcode => 'Scan barcode';

  @override
  String get posSearchHint => 'Search name or barcode';

  @override
  String get posScanAdded => 'Added to cart';

  @override
  String get posQuickAddTitle => 'New product for this barcode';

  @override
  String get posQuickAddCreate => 'Create & add';

  @override
  String get barcodeFieldLabel => 'Barcode';

  @override
  String get barcodeFieldHint => 'Product ID';

  @override
  String get barcodeUniqueHint => 'One barcode per product in this store';

  @override
  String get merchantPriceHelper =>
      'This is the price the customer pays. The platform commission is deducted from it after the order is delivered, so you receive the price minus the commission.';

  @override
  String merchantPriceHelperLive(String rate, String net) {
    return 'This is the price the customer pays. The commission is $rate%, deducted after delivery: for a price of 100 you receive $net.';
  }

  @override
  String get merchantOrderGoods => 'Goods';

  @override
  String merchantOrderCommission(String rate) {
    return 'Commission ($rate%)';
  }

  @override
  String get merchantOrderNet => 'You receive';

  @override
  String get merchantDeliveryFeeHelper =>
      'The delivery fee is added to the customer bill.';

  @override
  String get deliveryFeeFixedPlatformHelper =>
      'The delivery fee is priced by the platform for this store. Change it in Delivery pricing settings.';

  @override
  String get adminPricingModeTitle => 'Delivery fee mode';

  @override
  String adminPricingModeCurrent(String mode) {
    return 'Current mode: $mode';
  }

  @override
  String get adminPricingModeManual => 'Manual';

  @override
  String get adminPricingModeAuto => 'Automatic (road distance)';

  @override
  String get adminPricingModeManualHint =>
      'The fee comes from the rules below, or the default fee when no rule matches.';

  @override
  String get adminPricingModeAutoHint =>
      'The fee is calculated from the road distance with the automatic rate below.';

  @override
  String get adminPricingDefaultPrice => 'Default delivery fee (EGP)';

  @override
  String get adminPricingConfirmModeTitle => 'Change delivery fee mode?';

  @override
  String get adminPricingConfirmModeManual =>
      'New orders will use the manual rules and the default fee.';

  @override
  String get adminPricingConfirmModeAuto =>
      'New orders will be priced from the road distance.';

  @override
  String get adminPricingActiveSection => 'Active now';

  @override
  String get adminPricingRulesTitle => 'Manual pricing rules';

  @override
  String get adminPricingPrecedence =>
      'Priority: specific shop > place/village/city/center > governorate > default fee. The minimum fee is always 15 EGP.';

  @override
  String get adminPricingScopeShop => 'Specific shop';

  @override
  String get adminPricingScopeRegion => 'Region';

  @override
  String get adminPricingSearchShopHint => 'Search shops by name';

  @override
  String get adminPricingSearchRegionHint => 'Search regions by name';

  @override
  String get adminPricingSearchEmpty => 'No results';

  @override
  String get adminPricingRuleAmount => 'Delivery fee (EGP)';

  @override
  String get adminPricingAddRule => 'Add rule';

  @override
  String get adminPricingNoRules =>
      'No manual rules yet. The default fee applies to every order.';

  @override
  String get adminPricingRuleInactive => 'Inactive';

  @override
  String adminPricingAmountEgp(String amount) {
    return '$amount EGP';
  }

  @override
  String get adminPricingDeleteRuleTitle => 'Delete this rule?';

  @override
  String adminPricingDeleteRuleBody(String name) {
    return 'Orders for $name will fall back to the next rule in priority, or the default fee.';
  }

  @override
  String get adminPricingRuleSaved => 'Rule saved';

  @override
  String get adminPricingRuleDeleted => 'Rule deleted';

  @override
  String get adminPricingSelectTarget => 'Choose a shop or region first';

  @override
  String get adminPricingAmountInvalid => 'Enter a fee between 15 and 500 EGP';

  @override
  String get adminPricingAutoTitle => 'Automatic pricing';

  @override
  String get adminPricingAutoFormula =>
      'Fee = max(15, base fee + per-km x road distance in km)';

  @override
  String get adminPricingExampleDistance => 'Example distance (km)';

  @override
  String adminPricingPreviewFare(String km, String fare) {
    return 'Fare for $km km: $fare EGP';
  }

  @override
  String get adminPricingAutoInvalid =>
      'Enter valid numbers. Base fee up to 500, per km up to 50.';

  @override
  String deliveryFeeFrom(String amount) {
    return 'From $amount';
  }

  @override
  String get deliveryFeeCalculating => 'Calculating delivery fee…';

  @override
  String get deliveryFeeUnavailable => 'Couldn\'t calculate the delivery fee';

  @override
  String get deliveryFeePickLocation =>
      'Pick your delivery location to see the fee';

  @override
  String get deliveryFeeUpdatedReviewTotal =>
      'The delivery fee changed. Please review the new total, then place your order.';

  @override
  String get merchantMinOrderHelper =>
      'The lowest order value the shop accepts.';

  @override
  String get merchantDeliveryTimeHelper =>
      'Expected delivery time in minutes, shown to the customer.';

  @override
  String get merchantDeliveryPolicyNote =>
      'These values are set by the Delwaqty team. Contact support to change them.';

  @override
  String get barcodeScanToFill => 'Scan to fill';

  @override
  String get barcodeDuplicateError =>
      'Another product in this store already uses this barcode';

  @override
  String get scannerTitle => 'Scan barcode';

  @override
  String get scannerTorch => 'Flashlight';

  @override
  String get scannerEnterManually => 'Type barcode manually';

  @override
  String get scannerManualHint => 'Barcode number';

  @override
  String get scannerAimHint => 'Point the camera at the product barcode';

  @override
  String get scannerPermissionNeeded =>
      'Camera access is needed to scan barcodes. You can still type the barcode manually.';

  @override
  String get scannerGrantPermission => 'Allow camera';

  @override
  String get scannerOpenSettings => 'Open settings';

  @override
  String get productModifierRequiredError =>
      'Please select the required options first';

  @override
  String get modifiersManage => 'Modifiers';

  @override
  String get modifierAddGroup => 'Add group';

  @override
  String get modifierAddOption => 'Add option';

  @override
  String get modifierGroupTitle => 'Modifier group';

  @override
  String get modifierOptionTitle => 'Modifier option';

  @override
  String get modifierNameEn => 'Name (English)';

  @override
  String get modifierNameAr => 'Name (Arabic)';

  @override
  String get modifierPriceAdjustment => 'Price adjustment';

  @override
  String get modifierMaxSelections => 'Max selections (0 = unlimited)';

  @override
  String get modifierMaxInvalid => 'Enter a whole number, 0 or more';

  @override
  String get modifierEmptyGroups => 'No modifier groups yet';

  @override
  String get accountSuspendedBody =>
      'Your admin access has been suspended. Contact the platform owner if you believe this is a mistake.';

  @override
  String get appInvitationsTitle => 'App download invitations';

  @override
  String get appInvitationsSubtitle =>
      'Your approved role has its own app. Download it here and sign in with the same account.';

  @override
  String get appInvitationsEmpty =>
      'There are no active app invitations for this account. Approved roles appear here after activation.';

  @override
  String get appInvitationsLoadFailed =>
      'Could not check your invitations. Try again.';

  @override
  String get appInvitationUnavailable =>
      'This invitation is no longer active. Contact support if you need help.';

  @override
  String get appInvitationProvider => 'Delwaqty Merchant';

  @override
  String get appInvitationDriver => 'Delwaqty Delivery';

  @override
  String get appInvitationAdmin => 'Delwaqty Admin';

  @override
  String get appInvitationApproved => 'Approved and active';

  @override
  String get appInvitationDownload => 'Download the app';

  @override
  String get appInvitationDownloading => 'Downloading securely...';

  @override
  String get appInvitationInstallReady =>
      'The verified download is ready. Follow the installation prompt.';

  @override
  String get appInvitationInstall => 'Install';

  @override
  String get appInvitationOpen => 'Open';

  @override
  String get appInvitationUpdate => 'Update';

  @override
  String get appInvitationUpToDate => 'Installed and up to date';

  @override
  String get appInvitationDownloadFailed =>
      'Download could not start. Check your connection and installation permission, then retry.';

  @override
  String get appInvitationsFooter =>
      'Downloading an app does not grant a role. Access follows your current account approval. Android installation permission may be required.';

  @override
  String get adminProviderPricing => 'Merchant Pricing';

  @override
  String get adminProviderPricingDesc =>
      'Set hourly and fixed rates for home-service merchants and category defaults';

  @override
  String get providerPricingTabProviders => 'Merchants';

  @override
  String get providerPricingTabCategories => 'Category defaults';

  @override
  String get providerPricingSearchHint => 'Search by name or city';

  @override
  String get providerPricingAllCategories => 'All categories';

  @override
  String get providerPricingHourly => 'Hourly rate';

  @override
  String get providerPricingFixedMin => 'Fixed price from';

  @override
  String get providerPricingFixedMax => 'Fixed price to';

  @override
  String get providerPricingNote => 'Note (optional)';

  @override
  String get providerPricingCustom => 'Custom';

  @override
  String get providerPricingCategoryDefault => 'Category default';

  @override
  String get providerPricingPlatformDefault => 'Platform default';

  @override
  String get providerPricingNoFixed => 'No fixed price';

  @override
  String get providerPricingEditTitle => 'Edit pricing';

  @override
  String get providerPricingSaved => 'Pricing updated';

  @override
  String get providerPricingFailed => 'Could not update pricing';

  @override
  String get providerPricingEmpty => 'No merchants in your scope';

  @override
  String get providerPricingReadOnlyHint =>
      'Category defaults can be changed by the owner or country admins only';

  @override
  String get providerPricingLeaveEmpty => 'Leave empty to use the default';

  @override
  String get providerMyPricing => 'My pricing';

  @override
  String get providerMyPricingAdminNote =>
      'Prices are set by the administration. Contact support to request a change.';

  @override
  String get providerMyPricingEmpty => 'No service profiles yet';

  @override
  String get closesNextDay => 'Closes next day';

  @override
  String get open24Hours => 'Open 24 hours';

  @override
  String get cashToCollectTitle => 'Cash to collect';

  @override
  String cashToCollectBody(String amount) {
    return 'Delivered. Collect $amount from the customer, then confirm.';
  }

  @override
  String get collectCashCta => 'Cash collected';

  @override
  String get cashCollectedTitle => 'Cash collected';

  @override
  String cashCollectedBody(String amount) {
    return 'Collected $amount. It shows in your settlement.';
  }

  @override
  String get rateDriverAfterCollection =>
      'You can rate the driver once the cash is collected.';

  @override
  String get cashCollectionStateError =>
      'Could not load the collection state. Check the connection and retry.';

  @override
  String get driverReviewHint => 'Write your review of the captain (optional)';

  @override
  String get providerPricingInvalidInput =>
      'Enter a valid number within the allowed range';

  @override
  String providerPricingShowingOf(int shown, int total) {
    return 'Showing $shown of $total';
  }

  @override
  String get providerPricingLoadMore => 'Load more';

  @override
  String get otaTitle => 'A new update is available';

  @override
  String get otaIntro => 'New improvements are ready to install.';

  @override
  String get otaIntroHint =>
      'The update will be downloaded and installed without reinstalling the app.';

  @override
  String get otaDownloading => 'Downloading…';

  @override
  String get otaReadyTitle => 'The update is ready to install';

  @override
  String get otaReadyBody =>
      'The update has been downloaded. Tap Install to finish.';

  @override
  String get otaPermissionBody =>
      'Allow Delwaqty to install updates in the settings screen, then come back. The installation will continue by itself and the download is kept.';

  @override
  String get otaDownloadFailed =>
      'Could not download the update. Check your connection and try again.';

  @override
  String get otaInstallFailed =>
      'Could not start the installation. Tap Install to try again.';

  @override
  String get otaChecksumFailed =>
      'The downloaded update could not be verified. Tap Update now to download it again.';

  @override
  String get otaLater => 'Later';

  @override
  String get otaUpdateNow => 'Update now';

  @override
  String get otaInstall => 'Install';

  @override
  String get otaRetry => 'Try again';

  @override
  String get minVersionTitle => 'Please update the app';

  @override
  String get minVersionBody =>
      'This version is too old to keep working. Update now to continue.';

  @override
  String get minVersionNoBuild =>
      'The new version is not ready yet. Try again in a moment.';

  @override
  String get whatsappLaunchUnavailable =>
      'WhatsApp could not open. Copy the code and send it manually.';

  @override
  String get whatsappOtpRateLimited =>
      'Too many requests. Please try again later.';

  @override
  String get whatsappNotConfigured =>
      'WhatsApp verification is not available yet. You can still sign in with Google.';

  @override
  String get approved => 'Approved';

  @override
  String get settled => 'Settled';

  @override
  String get collected => 'Collected';

  @override
  String get outstanding => 'Outstanding';

  @override
  String get underReview => 'Under Review';

  @override
  String get failed => 'Failed';

  @override
  String get reconciliation => 'Reconciliation';

  @override
  String get totalCollected => 'Total Collected';

  @override
  String get approvedSettlements => 'Approved Settlements';

  @override
  String get closingOutstanding => 'Closing Outstanding';

  @override
  String get collectionLedger => 'Collection Ledger';

  @override
  String get noCollections => 'No collections';

  @override
  String get noCollectionsYet => 'No received top-ups in this region yet.';

  @override
  String get platformCollectionsAllRegions =>
      'Platform Collections (all regions)';

  @override
  String get platformSettlementsAllRegions =>
      'Platform Settlements (all regions)';

  @override
  String get graceLimitLabel => 'Limit';

  @override
  String get graceUsedLabel => 'Used';

  @override
  String get graceRemainingLabel => 'Remaining';

  @override
  String revokeSanctionConfirm(Object role, Object type) {
    return 'Revoke $type for $role?';
  }

  @override
  String get adminRegionScopeTitle => 'Region Scope';

  @override
  String get adminRegionSelectUser => 'Select an admin user to manage scope';

  @override
  String get adminRegionScopeSubtitle =>
      'Assign region scope to admin-tier users at any level (governorate, markaz, district, village, ...). An admin with no assignments is global.';

  @override
  String get adminManagement => 'Admin management';

  @override
  String get customerTourStep1Title => 'Explore everything around you';

  @override
  String get customerTourStep1Body =>
      'Restaurants, markets, home services and more, all from the main screen in front of you.';

  @override
  String get customerTourStep3Title => 'Track your order live';

  @override
  String get customerTourStep3Body =>
      'Follow your order on the map and get a notification at every step until it reaches your door.';

  @override
  String get customerTourStep4Title => 'Your wallet and rewards';

  @override
  String get customerTourStep4Body =>
      'Keep an eye on your wallet balance and collect reward points with every order.';

  @override
  String get customerTourStep5Title => 'Menu and notifications';

  @override
  String get customerTourStep5Body =>
      'From the side menu you reach your orders, profile and complaints, and the bell keeps you up to date.';

  @override
  String get merchantGuideStep1Title => 'Open your products';

  @override
  String get merchantGuideStep1Body =>
      'From your dashboard, open the products screen to see and manage everything you sell.';

  @override
  String get merchantGuideStep2Title => 'Tap the add button';

  @override
  String get merchantGuideStep2Body =>
      'Tap the + button to start adding a new product to your catalog.';

  @override
  String get merchantGuideStep3Title => 'A real photo and a clear name';

  @override
  String get merchantGuideStep3Body =>
      'Add a real photo, a clear name and a short description so customers buy faster.';

  @override
  String get merchantGuideStep4Title => 'Price and stock';

  @override
  String get merchantGuideStep4Body =>
      'Set the right price and keep the quantity up to date so customers always see what is available.';

  @override
  String get merchantGuideStep5Title => 'Save and start selling';

  @override
  String get merchantGuideStep5Body =>
      'Once you save, the product is in your catalog and customers see it whenever it\'s available - you can edit or pause it anytime.';

  @override
  String get merchantGuideOpenTooltip => 'How to add products';

  @override
  String get cashierLicenseTitle => 'Cashier license';

  @override
  String get cashierLicenseStartTrial => 'Start 30-day free trial';

  @override
  String get cashierLicenseIssuePaid => 'Issue a paid license';

  @override
  String get cashierLicenseYourKey => 'License key';

  @override
  String get cashierLicenseKeyHint =>
      'Enter this code in the Delwaqty Cashier app. Keep it private.';

  @override
  String get cashierLicenseCopy => 'Copy code';

  @override
  String get cashierLicenseCopied => 'Code copied';

  @override
  String get cashierLicenseNone => 'No license yet';

  @override
  String get cashierLicenseDaysOptional => 'Days (optional)';

  @override
  String get cashierLicenseTrialUsed =>
      'The free trial was already used for this shop.';

  @override
  String get cashierLicenseAdminOnly =>
      'Paid licenses are issued by the platform owner only.';

  @override
  String get cashierLicenseNotAllowed =>
      'You are not allowed to issue a license for this shop.';

  @override
  String get cashierLicenseIssueFailed =>
      'Could not issue the license. Try again.';

  @override
  String get cashierLicenseInvalidDays => 'Days must be between 1 and 400.';

  @override
  String get cashierLicenseNeverExpires => 'Never expires';

  @override
  String cashierLicenseExpiresOn(String date) {
    return 'Expires $date';
  }

  @override
  String get cashierLicensePrices => 'Cashier license prices';

  @override
  String cashierLicensePlanWithPrice(String plan, int price) {
    return '$plan: $price EGP';
  }

  @override
  String cashierLicensePlanPriceSoon(String plan) {
    return '$plan: price coming soon';
  }

  @override
  String get cashierLicensePlanTrial => 'Free trial';

  @override
  String get cashierLicensePlanMonthly => 'Monthly';

  @override
  String get cashierLicensePlanBimonthly => 'Two months';

  @override
  String get cashierLicensePricesUnavailable => 'Couldn\'t load the prices';

  @override
  String get cashierLicensePlanQuarterly => 'Quarterly';

  @override
  String get cashierLicensePlanSemiannual => 'Six months';

  @override
  String get cashierLicensePlanAnnual => 'Annual';

  @override
  String get cashierLicensePlanLifetime => 'Lifetime';

  @override
  String get cashierLicenseOpen => 'Cashier license';

  @override
  String get cashierLicenseIssue => 'Issue';

  @override
  String get cashierLicenseStatusIssued => 'Issued, not activated';

  @override
  String get cashierLicenseStatusActive => 'Active';

  @override
  String get cashierLicenseStatusExpired => 'Expired';

  @override
  String get cashierLicenseStatusSuspended => 'Suspended';

  @override
  String get cancelOrderConfirmBody =>
      'Cancel this order? If you already paid, the amount is refunded.';

  @override
  String get cancelOrderLimitNote =>
      'You can cancel 2 orders per month. A third cancellation in the same month suspends your account for a few days. If that happens, contact support in the app to explain the repeated cancellations.';

  @override
  String get cancelOrderKeep => 'Keep order';

  @override
  String get cancelOrderDone => 'Order cancelled';

  @override
  String get cancelOrderOutForDelivery =>
      'The order is already out for delivery and cannot be cancelled here.';

  @override
  String get cancelOrderNotAllowed => 'This order can no longer be cancelled.';

  @override
  String get cancelOrderFailed => 'Could not cancel the order. Try again.';

  @override
  String get refundRequestTitle => 'Request a refund';

  @override
  String get refundReasonMissingItem => 'Item missing';

  @override
  String get refundReasonWrongItem => 'Wrong item';

  @override
  String get refundReasonQuality => 'Quality problem';

  @override
  String get refundReasonLate => 'Arrived too late';

  @override
  String get refundReasonDamaged => 'Damaged';

  @override
  String get refundReasonOther => 'Other';

  @override
  String get refundDetailsHint => 'Tell us what happened (optional)';

  @override
  String get refundSubmit => 'Send request';

  @override
  String get refundRequestSent => 'Refund request sent';

  @override
  String get refundStatusPending => 'Refund request under review';

  @override
  String get refundStatusApproved => 'Refund added to your wallet:';

  @override
  String get refundStatusRejected => 'Refund request rejected';

  @override
  String get refundErrorAlready =>
      'A refund request already exists for this order.';

  @override
  String get refundErrorWindow => 'The 14-day refund window has passed.';

  @override
  String get refundErrorNotEligible =>
      'This order is not eligible for a refund.';

  @override
  String get refundErrorGeneric =>
      'Could not send the refund request. Try again.';

  @override
  String get returnRequestTitle => 'Request a return';

  @override
  String get returnPolicyWarning =>
      'Cash is refunded only by returning the order. The goods must be in good condition and must not be food or drink. You bear both delivery costs: the original delivery and the return delivery.';

  @override
  String returnCashBackHint(String goods, String delivery) {
    return 'Goods price: $goods EGP. The original delivery ($delivery EGP) is not refunded; the return delivery is deducted from the refund.';
  }

  @override
  String get returnFoodNotAllowed => 'Food and drink can\'t be returned.';

  @override
  String get returnUseReturn => 'Cash orders are refunded only by return.';

  @override
  String get returnRequestSent => 'Return request sent';

  @override
  String get returnStatusPending => 'Return request under review';

  @override
  String get returnStatusApproved => 'Return approved — cash back:';

  @override
  String get returnAwaitingHandover =>
      'Cash will be handed to you when the return is collected.';

  @override
  String get returnHanded => 'Cash handed back.';

  @override
  String get adminReturnKind => 'Return (cash)';

  @override
  String get adminRefundKind => 'Refund (wallet)';

  @override
  String get adminReturnCondition => 'Goods are in good condition';

  @override
  String get adminReturnConditionRequired =>
      'Confirm the goods are in good condition first';

  @override
  String get adminReturnFeeHint => 'Return delivery fee (EGP)';

  @override
  String get adminReturnFeeRequired => 'Enter the return delivery fee';

  @override
  String get adminReturnApproveBody =>
      'Cash back to the customer (goods minus return delivery):';

  @override
  String get adminReturnConfirmHanded => 'Confirm cash handed';

  @override
  String get adminReturnHanded => 'Cash handover recorded';

  @override
  String get adminRefundRequests => 'Refund requests';

  @override
  String get adminRefundNone => 'No pending refund requests';

  @override
  String get adminRefundApproveBody =>
      'Credit this amount to the customer\'s wallet:';

  @override
  String get adminRefundRejectHint => 'Reason shown to the customer';

  @override
  String get adminRefundNoteRequired => 'A reason is required to reject';

  @override
  String get adminRefundApproved => 'Refund approved and credited';

  @override
  String get adminRefundRejected => 'Refund request rejected';

  @override
  String get merchantPayouts => 'Payouts and ledger';

  @override
  String get payoutRequest => 'Request payout';

  @override
  String get payoutRequested => 'Payout request sent';

  @override
  String get payoutRequestsTitle => 'Payout requests';

  @override
  String get payoutLedgerTitle => 'Ledger';

  @override
  String get payoutLedgerEmpty => 'No ledger entries yet';

  @override
  String get payoutStatusApproved => 'Approved';

  @override
  String get payoutErrorBalance =>
      'The amount is more than your available balance.';

  @override
  String get payoutErrorPending => 'You already have a pending payout request.';

  @override
  String get payoutErrorAmount => 'Enter a valid amount (up to 2 decimals).';

  @override
  String get payoutErrorGeneric =>
      'Could not complete the payout action. Try again.';

  @override
  String get payoutErrorForbidden => 'You don\'t have permission to do this.';

  @override
  String get adminPayoutRequests => 'Payout requests';

  @override
  String get adminPayoutNone => 'No pending payout requests';

  @override
  String get adminPayoutApproveBody =>
      'Approve and debit the merchant ledger by:';

  @override
  String get adminPayoutApproved => 'Payout approved';

  @override
  String get adminPayoutRejected => 'Payout rejected';

  @override
  String get payoutErrorMerchantUnsupported =>
      'Payouts are not supported yet for accounts with more than one shop, or without a shop.';

  @override
  String get adminPayoutManualNote =>
      'Approving only records the debit in the merchant ledger. The actual transfer (InstaPay, Vodafone Cash or cash) is done manually by staff.';

  @override
  String get adminWithdrawalApproveBody =>
      'Approve this withdrawal. The amount was already held from the driver\'s balance when the request was created.';

  @override
  String get adminWithdrawalApproved => 'Withdrawal approved';

  @override
  String get adminWithdrawalRejected =>
      'Withdrawal rejected — the held amount was returned to the driver';

  @override
  String get adminWithdrawalMarkedPaid => 'Withdrawal marked as paid';

  @override
  String get adminWithdrawalMarkPaid => 'Mark paid';

  @override
  String get adminWithdrawalMarkPaidBody =>
      'Record that the bank transfer for this withdrawal was sent?';

  @override
  String get adminWithdrawalManualNote =>
      'Approving only authorizes the transfer. The amount was already held from the driver\'s balance at request time; marking paid only records that the bank transfer was sent.';

  @override
  String get adminWithdrawalRejectHint => 'Reason shown to the driver';

  @override
  String get adminWithdrawalNone => 'No withdrawal requests';

  @override
  String get adminPayoutReverse => 'Reverse payout';

  @override
  String get adminPayoutReverseHint => 'Reason shown to the merchant';

  @override
  String get adminPayoutReversed => 'Payout reversed';

  @override
  String get adminPayoutMarkedPaid => 'Payout marked as paid';

  @override
  String get adminPayoutMarkPaid => 'Mark paid';

  @override
  String get adminPayoutMarkPaidBody =>
      'Record that the bank transfer for this payout was sent?';

  @override
  String get payoutStatusReversed => 'Reversed';

  @override
  String get cartConflictTitle => 'Items from another store';

  @override
  String cartConflictMessage(String merchantName) {
    return 'Your cart has items from $merchantName. Adding this item will clear them and start a new cart from this store.';
  }

  @override
  String get cartConflictStartNew => 'Start new cart';

  @override
  String get cartConflictMultiTitle => 'Add from another store?';

  @override
  String cartConflictMultiMessage(String merchantName) {
    return 'Your cart has items from $merchantName. You can add from this store too - only 5 EGP extra delivery for the extra store.';
  }

  @override
  String get cartConflictMultiAdd => 'Add from another store (+5 EGP)';

  @override
  String get cartMultiStoreFeeNote => '+5 EGP delivery for every extra store';

  @override
  String get cartOtherStoresLabel => 'Your cart has items from other stores';

  @override
  String checkoutOrdersPartialFailure(int count) {
    return 'Orders from $count stores went through, but the rest hit a problem. The placed ones are in My Orders.';
  }

  @override
  String get checkoutOrdersAlreadyPlaced =>
      'These orders were already placed. You\'ll find them in My Orders.';

  @override
  String get fulfillmentTypeLabel => 'Fulfillment type';

  @override
  String get fulfillmentTypeDelivery => 'Delivery';

  @override
  String get fulfillmentTypeShipping => 'Shipping';

  @override
  String get fulfillmentTypeHelper =>
      'A store that ships to governorates never shares a cart with other stores.';

  @override
  String get appSection => 'App';

  @override
  String get chooseAppLanguage => 'Choose the app language';

  @override
  String get languageChangeAnytime =>
      'You can change the app language at any time.';

  @override
  String get contactUs => 'Contact us';

  @override
  String get adminDeliveryPricing => 'Delivery pricing';

  @override
  String get adminDeliveryPricingNote =>
      'Changes apply to new delivery requests only. Rides already requested keep their price.';

  @override
  String get adminPricingBaseFee => 'Base fee';

  @override
  String get adminPricingPerKm => 'Per km';

  @override
  String get adminPricingPerKg => 'Per kg';

  @override
  String get adminPricingMinFee => 'Minimum fee';

  @override
  String get adminPricingPriorityX => 'Priority multiplier';

  @override
  String get adminPricingExpressX => 'Express multiplier';

  @override
  String get adminPricingActive => 'Active';

  @override
  String get adminPricingInvalid =>
      'Enter valid numbers. Fees: base and minimum up to 500, per km and per kg up to 50. Multipliers between 1 and 3.';

  @override
  String get adminPricingNotSaved =>
      'Not saved. You do not have permission to change delivery pricing.';

  @override
  String get adminPricingDisableWarning =>
      'Turning this off blocks new requests of this service type until it is turned on again.';

  @override
  String adminPricingConfirmSample(String fare) {
    return 'Sample fare for 5 km, 1 kg, standard: $fare';
  }

  @override
  String get adminPricingConfirmOff =>
      'This service will be turned off. New requests will be blocked.';

  @override
  String get permShopTypesManage => 'Manage shop types';

  @override
  String get adminPricingSaved => 'Pricing saved';

  @override
  String get adminPricingReadOnly =>
      'Only country-level admins and the owner can edit prices. You can view them here.';

  @override
  String adminPricingConfirmTitle(String service) {
    return 'Save pricing for $service?';
  }

  @override
  String get adminPricingConfirmNewOnly => 'Applies to new requests only.';

  @override
  String get loginSecurityTitle => 'Login and security';

  @override
  String get showSavedPassword => 'Show my saved password';

  @override
  String get savedPasswordTitle => 'Saved password';

  @override
  String get noSavedPassword =>
      'No password is saved on this device. Turn on fingerprint login to save it here.';

  @override
  String get deviceLockReason =>
      'Confirm it is you with your fingerprint or phone lock';

  @override
  String get deviceLockFailed =>
      'Could not confirm your identity. Nothing was changed.';

  @override
  String get setLoginPassword => 'Set or change login password';

  @override
  String get setLoginPasswordHint =>
      'Use this password with your email or username to sign in.';

  @override
  String get loginPasswordSaved =>
      'Password saved. You can sign in with it now.';

  @override
  String get changeEmail => 'Change email';

  @override
  String get changeEmailHint =>
      'We send a confirmation link to the new address. Your email only changes after you open it.';

  @override
  String get newEmailLabel => 'New email';

  @override
  String get emailChangeSent =>
      'Check your new email and open the link to confirm the change.';

  @override
  String get adminWorkRequests => 'Work requests';

  @override
  String get workRequestsEmpty => 'No pending work requests';

  @override
  String get workRequestsEmptyApproved => 'No approved applications';

  @override
  String get workRequestsEmptyRejected => 'No rejected applications';

  @override
  String get workRequestsEmptyAll => 'No applications yet';

  @override
  String get workRequestsOwnerOnly => 'Only the owner can review work requests';

  @override
  String get workRequestDetails => 'Application details';

  @override
  String get workRequestViewDetails => 'View details';

  @override
  String get workRequestSubmittedAt => 'Submitted';

  @override
  String get workRequestsTitleShort => 'Applications';

  @override
  String get workRequestFilterType => 'Type';

  @override
  String get workRequestRejectTitle => 'Reject application';

  @override
  String get workRequestReasonRequired => 'Rejection reason required';

  @override
  String get workRequestNoDocuments => 'No documents attached';

  @override
  String get workRequestTypeAreaAdmin => 'Area admin';

  @override
  String get workRequestFieldFullName => 'Full name';

  @override
  String get workRequestFieldService => 'Service';

  @override
  String get workRequestFieldWhy => 'Why they want to work with us';

  @override
  String get workRequestDocuments => 'Documents';

  @override
  String get adminUrgentInbox => 'Needs attention now';

  @override
  String get workRequestTypeMerchant => 'Merchant';

  @override
  String get workRequestTypeProvider => 'Merchant (services)';

  @override
  String get workRequestTypeDriver => 'Delivery captain';

  @override
  String get workRequestIdCard => 'National ID photo';

  @override
  String get workRequestViewIdCard => 'View national ID photo';

  @override
  String get workRequestNoIdCard => 'No ID photo (not required for merchants)';

  @override
  String get workRequestOptionalDocs => 'Optional documents sent';

  @override
  String get workRequestDrivingLicense => 'Driving licence';

  @override
  String get workRequestTradeLicense => 'Trade licence';

  @override
  String get workRequestCommercialRegister => 'Commercial register';

  @override
  String get workRequestConfirmApprove =>
      'Approve this request? The member becomes this account type and is invited to download the matching app.';

  @override
  String get authOr => 'or';

  @override
  String get authContinueWithGoogle => 'Continue with Google';

  @override
  String get authContinueWithFacebook => 'Continue with Facebook';

  @override
  String get authLoginIdentifierHint => 'Mobile, username or email';

  @override
  String get forgotPasswordIntro =>
      'No worries! Enter your email and we will send you a reset link.';

  @override
  String get forgotPasswordSendLink => 'Send link';

  @override
  String get forgotPasswordSent =>
      'If this email is registered with us, a reset link will reach you in a few minutes. Check your spam folder too.';

  @override
  String get forgotPasswordEmailInvalid =>
      'Enter the email address of your account.';

  @override
  String get biometricSignInFirst =>
      'Sign in once first with your password. After that, fingerprint login works.';

  @override
  String forgotPasswordResendIn(int seconds) {
    return 'Resend in ${seconds}s';
  }

  @override
  String get authFullNameHint => 'Full name';

  @override
  String get authMobileHint => 'Mobile number';

  @override
  String get authAgreeTo => 'I agree to the';

  @override
  String get authTermsLink => 'Terms and Conditions';

  @override
  String get authTermsRequired => 'You need to accept the terms to continue.';

  @override
  String get authHaveAccount => 'Already have an account?';

  @override
  String get authSessionExpired => 'Your session ended. Please sign in again.';

  @override
  String get authInvalidCredentials => 'Wrong login details or password.';

  @override
  String get authTooManyAttempts =>
      'Too many attempts. Please try again in a little while.';

  @override
  String get authSignupFailed =>
      'We could not create your account right now. Please try again later.';

  @override
  String get authApplicantHint =>
      'New here? Create a customer account first, then tap \"Work with us\" in your profile to apply.';

  @override
  String get resetPasswordTitle => 'Set a new password';

  @override
  String get resetPasswordIntro => 'Choose a new password for your account.';

  @override
  String get resetPasswordSave => 'Save password';

  @override
  String get resetPasswordDone =>
      'Password changed. Sign in with your new password.';

  @override
  String get resetPasswordFailed =>
      'Could not change the password. The link may have expired. Request a new one.';

  @override
  String get workSvcMotorcycle => 'Motorcycle';

  @override
  String get workSvcTukTuk => 'Tuk-tuk';

  @override
  String get workSvcTricycle => 'Tricycle';

  @override
  String get workSvcCar => 'Car';

  @override
  String get workSvcRestaurant => 'Restaurant';

  @override
  String get workSvcCafe => 'Cafe';

  @override
  String get workSvcBakery => 'Bakery';

  @override
  String get workSvcSweets => 'Sweets';

  @override
  String get workSvcGrocery => 'Grocery';

  @override
  String get workSvcSupermarket => 'Supermarket';

  @override
  String get workSvcFashion => 'Fashion';

  @override
  String get workSvcElectronics => 'Electronics';

  @override
  String get workSvcGeneral => 'General store';

  @override
  String get workSvcPlumbing => 'Plumbing';

  @override
  String get workSvcElectrical => 'Electrical';

  @override
  String get workSvcCleaning => 'Cleaning';

  @override
  String get workSvcHandyman => 'Handyman';

  @override
  String get workSvcCarpentry => 'Carpentry';

  @override
  String get workSvcAcMaintenance => 'AC maintenance';

  @override
  String get workSvcPainting => 'Painting';

  @override
  String get workSvcPestControl => 'Pest control';

  @override
  String get workSvcApplianceRepair => 'Appliance repair';

  @override
  String get workSvcDoctor => 'Doctor';

  @override
  String get workSvcClinic => 'Clinic';

  @override
  String get workSvcHomeServices => 'Home services';

  @override
  String get workSvcAdvertising => 'Advertising & Promotion';

  @override
  String get workSvcOther => 'Other';

  @override
  String get workWithUsTitle => 'Work with us';

  @override
  String get workWithUsSubtitle =>
      'Choose the account type and send your request';

  @override
  String get workWithUsChooseService => 'Choose the service';

  @override
  String get workWithUsChooseVehicle => 'Choose the vehicle';

  @override
  String get workWithUsBusinessName => 'Business name';

  @override
  String get workWithUsFullName => 'Full name';

  @override
  String get workWithUsIdPhoto => 'ID photo';

  @override
  String get workWithUsRequired => 'Required';

  @override
  String get workWithUsOptional => 'Optional';

  @override
  String get workWithUsDrivingLicense => 'Vehicle licence';

  @override
  String get workWithUsTradeLicense => 'Trade licence / tax card';

  @override
  String get workWithUsCommercialRegister => 'Commercial register';

  @override
  String get workWithUsOptionalNote =>
      'Optional documents are not required now and can be added later.';

  @override
  String get workWithUsSubmit => 'Send request';

  @override
  String get workWithUsReviewNote =>
      'Your request will be reviewed by the administration before activation.';

  @override
  String get workWithUsAttached => 'Attached';

  @override
  String get workWithUsPendingTitle => 'Your request is under review';

  @override
  String get workWithUsPendingBody =>
      'We will notify you as soon as the administration decides.';

  @override
  String get workWithUsCancel => 'Cancel request';

  @override
  String get workWithUsCancelled => 'Request cancelled.';

  @override
  String get workWithUsRejectedTitle => 'Your last request was not approved';

  @override
  String get workWithUsSent =>
      'Request sent. We will notify you after the review.';

  @override
  String get workWithUsIdRequired => 'The ID photo is required.';

  @override
  String get workWithUsNameRequired => 'Enter the business name.';

  @override
  String get workWithUsFullNameRequired => 'Enter your full name.';

  @override
  String get workWithUsServiceRequired => 'Choose an option first.';

  @override
  String get workWithUsErrPending => 'You already have a request under review.';

  @override
  String get workWithUsErrRate =>
      'Too many requests today. Try again tomorrow.';

  @override
  String get workWithUsErrUpload => 'Could not upload the file. Try again.';

  @override
  String get workWithUsErrNotEligible =>
      'Only active customer accounts can send this request.';

  @override
  String get workWithUsAreaAdminRole =>
      'Area admin: you look after a whole area - visit shops, sign them up, show them how to use the app, and raise any problem in your area. The request goes to the office, and they contact you directly.';

  @override
  String get workWithUsAreaAdminRegion => 'The area you will look after';

  @override
  String get workWithUsAreaAdminWhy => 'Why do you want to work with us?';

  @override
  String get workWithUsAreaAdminWhyRequired => 'Say why you are applying.';

  @override
  String get workWithUsAreaAdminTermsAccept => 'I accept the role terms';

  @override
  String get workWithUsAreaAdminTermsRequired => 'Accept the terms first.';

  @override
  String get workWithUsAreaAdminTermsClosed =>
      'Applications for the area-admin role are not open right now. Try again soon.';

  @override
  String get workWithUsAreaAdminRegionRequired => 'Choose the area first.';

  @override
  String get workWithUsAreaAdminAlready => 'You are already an area admin.';

  @override
  String workWithUsRejectedReason(String reason) {
    return 'Reason: $reason';
  }

  @override
  String get workApprovedTitle => 'Congratulations! Your request was approved';

  @override
  String get workApprovedBody =>
      'Your account is active. Download the matching app and sign in with the same details.';

  @override
  String get workApprovedDownload => 'Download the app';

  @override
  String get workApprovedLater => 'Later';

  @override
  String get authSignupClosedTitle => 'New sign-ups open soon';

  @override
  String get authSignupClosedBody =>
      'We are getting ready to welcome new members. If you already have an account, sign in below.';

  @override
  String get authSignupClosedGoogle =>
      'You can also continue with Google from the sign-in screen.';

  @override
  String get authSignupBusy =>
      'Many people are signing up right now. Please try again in a few minutes.';

  @override
  String get authSignupWait => 'Please wait a minute, then try again.';

  @override
  String get linkExpiredTitle => 'This link can no longer be used';

  @override
  String get linkExpiredBody =>
      'The link expired or was already used. If your account is not active yet, sign in and we will offer to send a new activation email. For a password reset, request a new reset link.';

  @override
  String get verifiedBadgeTitle => 'Verified badge';

  @override
  String get verifiedBadgeGranted => 'Account is verified';

  @override
  String get verifiedBadgeNotGranted => 'Account is not verified';

  @override
  String get verifiedBadgeGrant => 'Grant verified badge';

  @override
  String get verifiedBadgeRevoke => 'Remove verified badge';

  @override
  String get verifiedBadgeDone => 'Verified badge updated';

  @override
  String get verifiedBadgeDocsMissing => 'Required documents are not complete';

  @override
  String get verifiedBadgeReviewIncomplete =>
      'The account review is not complete yet';

  @override
  String get verifiedBadgeNoPermission =>
      'You do not have permission to grant verification';

  @override
  String get verifiedBadgeOwnerOnly =>
      'Only the owner, or an admin the owner allowed, can grant verification';

  @override
  String get verifiedBadgeDocIdCard => 'National ID card';

  @override
  String get verifiedBadgeDocDrivingLicense => 'Driving licence';

  @override
  String get verifiedBadgeDocTradeLicense => 'Trade licence';

  @override
  String get verifiedBadgeDocCommercialRegister => 'Commercial register';

  @override
  String verifiedBadgeMissingDocs(String docs) {
    return 'Missing documents: $docs';
  }

  @override
  String get workApprovedRibbon => 'Congratulations!';

  @override
  String get workApprovedLine => 'Your request was approved.';

  @override
  String workApprovedAs(String role) {
    return 'You can now work with us as $role.';
  }

  @override
  String get workRoleDriver => 'a delivery captain';

  @override
  String get workRoleMerchant => 'a merchant';

  @override
  String get workRoleProvider => 'a merchant';

  @override
  String get workApprovedDownloadDriver => 'Download the captain app';

  @override
  String get workApprovedDownloadMerchant => 'Download the merchant app';

  @override
  String get workApprovedDownloadProvider => 'Download the merchant app';

  @override
  String get saveAccountPromptTitle => 'Save this account on this device?';

  @override
  String get saveAccountPromptMessage =>
      'Saving also asks for your fingerprint or device lock each time you open the app. Next time you can sign in from the saved accounts button. Your password stays encrypted on this device only.';

  @override
  String get saveAccountNoThanks => 'No thanks';

  @override
  String get verifiedCelebrationLine => 'Your account is verified.';

  @override
  String verifiedCelebrationAs(String role) {
    return 'Your account is now verified as $role.';
  }

  @override
  String get verifiedCelebrationBodyGeneric => 'Your account is now verified.';

  @override
  String get verifiedCelebrationGreat => 'Great';

  @override
  String get activatedCelebrationLine => 'Your account is active.';

  @override
  String get activatedCelebrationBody =>
      'Your email is confirmed. Welcome to Delwaqty!';

  @override
  String get activatedCelebrationContinue => 'Continue';

  @override
  String get biometricNeedsPassword =>
      'Fingerprint login needs a password. Your account signed in with Google or Facebook and has none yet: use Forgot password on the login screen to set one, then come back.';

  @override
  String get biometricNeedsIdentifier =>
      'Add a username or phone number to your profile first, then turn on fingerprint login.';

  @override
  String get adminHeroGmv => 'Total sales (GMV)';

  @override
  String get adminHeroAccrued => 'Accrued (not earned)';

  @override
  String get adminAllActions => 'All actions';

  @override
  String get adminHeroDelivered => 'delivered orders';

  @override
  String get adminHeroAllTime => 'All time';

  @override
  String get opProofVisible =>
      'The merchant will see the proof image you attach.';

  @override
  String get opOwnerOnly => 'Only the merchant owner can manage payments.';

  @override
  String get adminNotifUnreadTab => 'Unread';

  @override
  String adminNotifUnreadCount(int count) {
    return '$count unread';
  }

  @override
  String get adminNotifAllRead => 'All caught up';

  @override
  String get adminNavFinance => 'Finance';

  @override
  String get adminNavMembers => 'Members';

  @override
  String get adminNavMore => 'More';

  @override
  String get savedAccountsTitle => 'Saved accounts';

  @override
  String get savedAccountNeedsPassword => 'Sign in with your password';

  @override
  String get saveAccountOffNotice =>
      'Fingerprint save is off on this phone. Turn it back on from the switch on the sign-in form.';

  @override
  String get chooseSavedAccount => 'Choose an account';

  @override
  String get saveAccountPromptMessageV2 =>
      'Your login is kept encrypted on this phone and opened with your fingerprint. When you log out, this account stays signed in on this phone until you remove it.';

  @override
  String get saveAccountSwitchLabel =>
      'Save this account (fingerprint sign-in)';

  @override
  String get savedAccountStaysSignedIn =>
      'This account stays signed in on this phone. Remove it from the saved accounts to sign it out.';

  @override
  String get accountRemovedPendingRevoke =>
      'Removed from this phone. It will be signed out on the server when you are back online.';

  @override
  String get fingerprintSavedAccountsOff =>
      'Saved accounts need a fingerprint set up on this phone.';

  @override
  String get setPasswordPromptTitle => 'Set a password';

  @override
  String get setPasswordPromptMessage =>
      'You signed in with Google. Add a password so you can also sign in with your username or phone number.';

  @override
  String get setPasswordLater => 'Later';

  @override
  String get setPasswordNow => 'Set password';

  @override
  String get signOutAllDevices => 'Sign out of all devices';

  @override
  String get signOutAllDevicesConfirm =>
      'This signs your account out everywhere, including this phone. Continue?';

  @override
  String get passwordSetOthersSignedOut =>
      'Password set. Other devices were signed out.';

  @override
  String get welcomeBackLabel => 'Welcome back,';

  @override
  String get signInWithFingerprint => 'Sign in with fingerprint';

  @override
  String get usePasswordInstead => 'Use password instead';

  @override
  String get switchAccount => 'Switch account';

  @override
  String get addAnotherAccount => 'Add another account';

  @override
  String get removeFromThisPhone => 'Remove this account from this phone';

  @override
  String get turnOnFingerprintTitle => 'Turn on fingerprint login?';

  @override
  String get turnOnFingerprintYes => 'Yes, turn on';

  @override
  String get turnOnFingerprintNotNow => 'Not now';

  @override
  String removeSessionConfirm(String name) {
    return 'Remove $name from this phone? It will be signed out on this phone and on all your other devices, and fingerprint login for it will be turned off.';
  }

  @override
  String get accountRemovedNotRevoked =>
      'Removed from this phone, but it could not be signed out on the server. To end its sessions on other devices, sign in and use Sign out of all devices.';

  @override
  String get fingerprintLoginToggleTitle => 'Fingerprint login';

  @override
  String get fingerprintLoginToggleSubtitle =>
      'Sign in to this account on this phone with your fingerprint.';

  @override
  String get fingerprintLoginTurnedOff =>
      'Fingerprint login is off. This phone stays signed in until you log out.';

  @override
  String get adminFinanceTools => 'Financial tools';

  @override
  String get financeMerchantCommission => 'Merchant commission';

  @override
  String get commissionSpecificAccount => 'Specific account';

  @override
  String get markDelivering => 'Mark Delivering';

  @override
  String adminOrdersToday(int count) {
    return 'Orders today: $count';
  }

  @override
  String get adminOrderStatusUpdated => 'Order status updated';

  @override
  String get adminOrderMsgUnauthenticated => 'Please sign in again.';

  @override
  String get adminOrderMsgNotFound => 'Order not found.';

  @override
  String get adminOrderMsgForbidden =>
      'You do not have permission to change this order.';

  @override
  String get adminOrderMsgInvalidStatus => 'This status is not valid.';

  @override
  String get adminOrderMsgTerminal => 'This order is already closed.';

  @override
  String get adminOrderMsgCompletionFlow =>
      'Delivery is completed by the merchant or the driver, not from here.';

  @override
  String get adminOrderMsgInvalidTransition =>
      'This order cannot move to that status yet.';

  @override
  String get adminOrderMsgDriverRequired => 'Assign a driver first.';

  @override
  String get adminOrderMsgAssignedFlow =>
      'This order is managed through its linked delivery.';

  @override
  String get adminDeliveryCancelTitle => 'Cancel delivery';

  @override
  String get adminOrderMsgReasonRequired => 'Enter a reason first.';

  @override
  String get adminDeliveryMsgLinkedToOrder =>
      'This delivery belongs to an order. Change it from the order.';

  @override
  String get adminDeliveryMsgNotDelivery => 'This is not a delivery.';

  @override
  String get adminDeliveryMsgProofRequired =>
      'Delivery needs a proof photo or collected cash first.';

  @override
  String get adminDeliveryMsgPaymentSettled =>
      'This delivery is already paid. Cancel it from the order so it is refunded.';

  @override
  String get adminDeliveryMsgInCustody =>
      'Goods are with the driver. This is an incident, not a cancel.';

  @override
  String get adminOrderMsgNotCancellable =>
      'This order can no longer be cancelled.';

  @override
  String get adminOrderMsgOutForDelivery =>
      'The order is out for delivery and cannot be cancelled.';

  @override
  String get adminOrderCancelConfirmTitle => 'Cancel this order?';

  @override
  String get adminOrderCancelConfirmBody =>
      'If the customer already paid, the amount is returned to their wallet. Stock is released. This cannot be undone.';

  @override
  String get adminOrderKeepOrder => 'Keep order';

  @override
  String adminActiveOrdersBadge(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count active orders',
      one: '1 active order',
      zero: 'No active orders',
    );
    return '$_temp0';
  }

  @override
  String adminPendingMerchantsBadge(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pending merchants',
      one: '1 pending merchant',
      zero: 'No pending merchants',
    );
    return '$_temp0';
  }

  @override
  String get homeSearchPill => 'Search';

  @override
  String get homeSearchHint => 'Search food, markets...';

  @override
  String get homeSearchRecentTitle => 'Recently searched';

  @override
  String get homeSearchRecentClear => 'Clear';

  @override
  String get homeSearchSuggestTitle => 'Suggestions';

  @override
  String get homeSearchSectionCategories => 'Categories';

  @override
  String get homeSearchSectionMerchants => 'Stores & services';

  @override
  String get homeSearchRemoveRecent => 'Remove from history';

  @override
  String get homeLocationCollapse => 'Hide location';

  @override
  String get homeLocationShow => 'Show my location';

  @override
  String get homeSuggestRestaurants => 'Restaurants near you';

  @override
  String get homeSuggestSupermarkets => 'Supermarkets';

  @override
  String get homeSuggestFruitVeg => 'Fruit & veg';

  @override
  String homeAreYouIn(String village) {
    return 'Are you in $village?';
  }

  @override
  String get homeAreaSaved => 'Your area is saved';

  @override
  String get homeChange => 'Change';

  @override
  String get homeChooseAnotherArea => 'Choose another area';

  @override
  String get homeDismiss => 'Dismiss';

  @override
  String get homeCloseSearch => 'Close search';

  @override
  String get homeYourLocation => 'Your location';

  @override
  String get homeSearchSeeAll => 'See all results';

  @override
  String get orderChatWithStore => 'Chat with the store';

  @override
  String get orderChatWithDriver => 'Chat with the driver';

  @override
  String get orderChatClosedMerchant =>
      'The store closed this chat. You can still read it.';

  @override
  String get orderChatClosedDriver =>
      'The driver closed this chat. You can still read it.';

  @override
  String get orderChatClosedAdmin =>
      'Support closed this chat. You can still read it.';

  @override
  String get orderChatClosedRated =>
      'Chat closed: the order was delivered and rated.';

  @override
  String get orderChatClosedAuto => 'Chat closed automatically after one day.';

  @override
  String get orderChatClosedCancelled =>
      'Chat closed because the order was cancelled.';

  @override
  String get orderChatRate => 'Rate this chat';

  @override
  String get orderChatRatedThanks => 'Thanks for your rating.';

  @override
  String get orderChatComplain => 'Report a problem';

  @override
  String get orderChatComplainSent => 'Your report was sent to the team.';

  @override
  String get orderChatCategoryConduct => 'Inappropriate behaviour in the chat';

  @override
  String get orderChatCategoryNotAsExpected => 'Order not as expected';

  @override
  String get orderChatErrNotActive =>
      'The chat opens once the store confirms your order.';

  @override
  String get orderChatErrClosed => 'This chat is closed.';

  @override
  String get orderChatErrForbidden => 'You are not allowed to use this chat.';

  @override
  String get orderChatErrNoDriver => 'No driver is assigned to this order yet.';

  @override
  String get orderChatErrAlreadyClosed => 'This chat is already closed.';

  @override
  String get orderChatErrAlreadyComplained => 'You already reported this chat.';

  @override
  String get orderChatErrInvalidCategory =>
      'Please choose a valid report type.';

  @override
  String get orderChatErrInvalidRating => 'Please choose 1 to 5 stars.';

  @override
  String get orderChatErrNotRateable =>
      'You can rate the chat after the order is delivered.';

  @override
  String get orderChatCloseConfirm =>
      'Close this chat? No new messages can be sent, but everyone can still read it.';

  @override
  String get checkoutPinHint =>
      'The delivery pin stays at the map point. Use the map button to move it.';

  @override
  String get quickRateTitle => 'How was your last order?';

  @override
  String get quickRateLater => 'Not now';

  @override
  String quickRateStarLabel(int n) {
    return '$n of 5 stars';
  }

  @override
  String get orderChatClose => 'Close chat';

  @override
  String get orderChatWithCustomer => 'Chat with the customer';

  @override
  String get earningsToday => 'Today';

  @override
  String get dailyTargetSet => 'Set a target';

  @override
  String get dailyTargetEditButton => 'Edit target';

  @override
  String get dailyTargetEdit => 'Daily target';

  @override
  String get dailyTargetReached => 'Target reached. Great work!';

  @override
  String dailyTargetProgress(String earned, String target) {
    return '$earned of $target';
  }

  @override
  String get problemRadarTitle => 'Problem radar';

  @override
  String get problemRadarOwnerOnly => 'This screen is for the owner only.';

  @override
  String get problemRadarAllClear => 'All clear';

  @override
  String get problemRadarOverallGreen => 'Everything looks fine';

  @override
  String get problemRadarOverallAmber => 'Needs attention';

  @override
  String get problemRadarOverallRed => 'Something is broken';

  @override
  String get problemRadarLevelGreen => 'OK';

  @override
  String get problemRadarLevelAmber => 'Watch';

  @override
  String get problemRadarLevelRed => 'Problem';

  @override
  String get problemRadarWindow15 => '15 min';

  @override
  String get problemRadarWindow60 => '1 hour';

  @override
  String get problemRadarWindow1440 => '24 hours';

  @override
  String get problemRadarFilterAll => 'All';

  @override
  String get problemRadarClassCode => 'Code';

  @override
  String get problemRadarClassOps => 'Operations';

  @override
  String get problemRadarClassUx => 'Design';

  @override
  String problemRadarWhere(String where) {
    return 'Where: $where';
  }

  @override
  String get problemRadarSuggested => 'Suggested action';

  @override
  String problemRadarTrend(String delta) {
    return '$delta vs previous period';
  }

  @override
  String get problemRadarDetailsTitle => 'Details';

  @override
  String problemRadarAgeMinutes(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n minutes',
      one: '1 minute',
    );
    return '$_temp0';
  }

  @override
  String problemRadarAgeHours(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n hours',
      one: '1 hour',
    );
    return '$_temp0';
  }

  @override
  String problemRadarAgeDays(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n days',
      one: '1 day',
    );
    return '$_temp0';
  }

  @override
  String get problemRadarStatusPending => 'Pending';

  @override
  String get problemRadarStatusConfirmed => 'Confirmed';

  @override
  String get problemRadarStatusPreparing => 'Preparing';

  @override
  String get problemRadarStatusReady => 'Ready';

  @override
  String get problemRadarStatusDelivering => 'On the way';

  @override
  String get problemRadarStatusDelivered => 'Delivered';

  @override
  String get problemRadarStatusFailed => 'Failed';

  @override
  String get problemRadarStatusSent => 'Sent';

  @override
  String get problemRadarStatusLocked => 'Locked';

  @override
  String get problemRadarStatusExpired => 'Expired';

  @override
  String get problemRadarStatusWithinAllowance => 'Within allowance';

  @override
  String get problemRadarStatusOverAllowance => 'Over allowance';

  @override
  String get problemRadarWhereMerchantConfirm =>
      'Orders: waiting for the merchant to confirm';

  @override
  String get problemRadarWhereDispatch => 'Dispatch: finding a driver';

  @override
  String get problemRadarWhereRedispatch => 'Dispatch: sending again';

  @override
  String get problemRadarWherePreparing => 'Orders: preparing';

  @override
  String get problemRadarWhereInTransit => 'Delivery: on the way';

  @override
  String get problemRadarWhereCashCollection => 'Delivery: cash collection';

  @override
  String get problemRadarWhereTopupReview => 'Wallet: top-up review';

  @override
  String get problemRadarWhereDriverDelay => 'Delivery: driver delay';

  @override
  String get problemRadarWherePush => 'Notifications: push';

  @override
  String get problemRadarWherePayment => 'Checkout: payment';

  @override
  String get problemRadarWhereVerifyOtp => 'Login: code check';

  @override
  String get problemRadarWhereOtpSent => 'Login: code sent';

  @override
  String get problemRadarNoRows => 'Nothing to show for this signal.';

  @override
  String problemRadarRef(String ref) {
    return '#$ref';
  }

  @override
  String get problemRadarRules => 'Rules and thresholds';

  @override
  String get problemRadarThresholdAmber => 'Amber from';

  @override
  String get problemRadarThresholdRed => 'Red from';

  @override
  String get problemRadarRuleEnabled => 'Show this signal';

  @override
  String get problemRadarClassLabel => 'Class';

  @override
  String get problemRadarActionEn => 'Suggested action (English)';

  @override
  String get problemRadarActionAr => 'Suggested action (Arabic)';

  @override
  String get problemRadarSaved => 'Saved';

  @override
  String get problemRadarInvalidThreshold =>
      'Red must be at least the amber value.';

  @override
  String get problemRadarSignalOrderPendingUnconfirmed =>
      'Orders waiting for the merchant';

  @override
  String get problemRadarSignalOrderReadyNoDriver =>
      'Ready orders without a driver';

  @override
  String get problemRadarSignalOrderDispatchFailed => 'Dispatch failed';

  @override
  String get problemRadarSignalOrderPrepLate => 'Late preparation';

  @override
  String get problemRadarSignalOrderDeliveryLate => 'Late deliveries';

  @override
  String get problemRadarSignalMerchantUnanswered => 'Merchants not answering';

  @override
  String get problemRadarSignalCashNotCollected => 'Cash not collected';

  @override
  String get problemRadarSignalTopupPendingLong => 'Top-ups waiting for review';

  @override
  String get problemRadarSignalDriverDelays => 'Driver delay reports';

  @override
  String get problemRadarSignalPushFailed => 'Failed notifications';

  @override
  String get problemRadarSignalPaymentFailed => 'Failed payments';

  @override
  String get problemRadarSignalOtpLockouts => 'Phones locked out of OTP';

  @override
  String get problemRadarSignalOtpExpiredUnverified => 'Codes expired unused';

  @override
  String get orderAgain => 'Order again';

  @override
  String get orderAgainClosed =>
      'This store is closed right now. Try again when it opens.';

  @override
  String get orderAgainNoneAvailable =>
      'Those items are not available right now.';

  @override
  String orderAgainSomeUnavailable(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count items were left out: they are not available or need choices on their own page.',
      one: '1 item was left out: it is not available or needs choices on its own page.',
    );
    return '$_temp0';
  }

  @override
  String get directTitle => 'Direct transfer';

  @override
  String get directMethods => 'Customer payment methods';

  @override
  String get directEnable => 'Accept direct transfers';

  @override
  String get directExplain =>
      'Customers pay your store directly. You owe the platform the full delivery fee, settled monthly after owner confirmation. These are not balance top-up details.';

  @override
  String get directAdd => 'Add payment method';

  @override
  String get directPayee => 'Receiving number or InstaPay address';

  @override
  String get directLabel => 'Label (optional)';

  @override
  String get directWallet => 'Mobile wallet';

  @override
  String get directInsta => 'InstaPay';

  @override
  String get directEmpty => 'No payment methods yet';

  @override
  String get directEmptyHelp =>
      'Add up to 3 methods, then turn on direct transfers when the platform makes them available.';

  @override
  String get directError =>
      'This action could not be completed. Refresh and try again.';

  @override
  String get directNotLive =>
      'Direct transfers are not available yet. Your payment methods are saved.';

  @override
  String get directNeedMethod => 'Add a payment method first.';

  @override
  String get directInvalid =>
      'Check the details. Use 3–80 Latin letters, numbers, spaces or @ . _ + - for the receiving address.';

  @override
  String get directLimit => 'You can save up to 3 payment methods.';

  @override
  String get directRate => 'Too many changes. Try again later.';

  @override
  String get directDuplicate => 'This payment method is already saved.';

  @override
  String get directSaved => 'Saved';

  @override
  String get directRemove => 'Remove payment method?';

  @override
  String get directRemoveHelp =>
      'Existing orders keep their original receiving details.';

  @override
  String get directDues => 'Delivery fees owed';

  @override
  String get directDuesHelp =>
      'Full delivery fees for completed direct-transfer orders. Marking a payment does not settle it until the owner confirms. Latest 200 entries.';

  @override
  String get directDuesEmpty => 'No delivery fees owed yet';

  @override
  String get directDueOpen => 'Payment due';

  @override
  String get directDueMarked => 'Waiting for owner confirmation';

  @override
  String get directDueSettled => 'Settled';

  @override
  String get directDueWaived => 'Waived';

  @override
  String get directDisputed => 'Owner review';

  @override
  String get directDueDate => 'Due date';

  @override
  String get directMarkDue => 'I paid the platform';

  @override
  String get directMarkDueConfirm =>
      'Confirm only after you have paid the platform. The owner will verify the transfer.';

  @override
  String get directAwaitQuote => 'Waiting for a delivery fee';

  @override
  String get directAwaitDriver => 'Waiting for the driver to accept';

  @override
  String get directAcceptTotal => 'Accept delivery fee and total';

  @override
  String get directPay => 'Transfer to the store';

  @override
  String get directMarkPaid => 'I transferred the full amount';

  @override
  String get directMarkPaidHelp =>
      'Only confirm after the transfer succeeds in your payment app. This does not make a transfer for you.';

  @override
  String get directPaidMarked =>
      'Transfer reported. Waiting for the store to confirm receipt.';

  @override
  String get directConfirmed => 'The store confirmed receipt';

  @override
  String get directClosed => 'Closed without confirmed payment';

  @override
  String get directCancelledPaid =>
      'Order cancelled. If you transferred any amount, contact the store for a direct refund.';

  @override
  String get directFee => 'Delivery fee';

  @override
  String get directPropose => 'Propose delivery fee';

  @override
  String get directReceived => 'I received the full amount';

  @override
  String get directNotReceived => 'Payment not received';

  @override
  String get directNotReceivedHelp =>
      'This opens a dispute for the owner. It does not apply a penalty.';

  @override
  String get directQuoteExpiry => 'Offer expires';

  @override
  String get directConfirmDeadline => 'Receipt confirmation deadline';

  @override
  String get directExpired =>
      'The offer expired or changed. Refresh before continuing.';

  @override
  String get directDecline => 'Decline offer';

  @override
  String get directAcceptFee => 'Accept delivery fee';

  @override
  String get directInactive => 'No direct-transfer flow for this order';

  @override
  String get directUnknown =>
      'Payment status unavailable. Refresh before taking action.';

  @override
  String get directNoOffers => 'No direct-transfer orders waiting';

  @override
  String get directDriverQueue => 'Store delivery fee offers';

  @override
  String get directReceivedHelp =>
      'Confirm only after the full transfer appears in your own account. A customer report is not proof of receipt.';

  @override
  String get directAcceptHelp =>
      'This locks the displayed delivery fee and total. Transfer only after accepting.';

  @override
  String get directDriverHelp =>
      'Accepting fixes this delivery fee. The merchant owes the platform the full delivery fee on direct-transfer orders.';

  @override
  String get directFeeInvalid =>
      'Enter a non-negative amount with up to 2 decimals. The server checks the owner limits.';

  @override
  String get directWaiting => 'Waiting for the next step';

  @override
  String get directCancelled =>
      'Direct transfer closed because the order was cancelled.';

  @override
  String get directFeeBounds =>
      'The delivery fee is outside the owner limits. Ask support for the allowed range.';

  @override
  String get directNoDriver =>
      'A driver must be assigned before proposing a fee.';

  @override
  String get directLimitsMissing =>
      'The owner has not set delivery fee limits yet.';

  @override
  String directExpiresIn(String time) {
    return 'Expires in $time min';
  }

  @override
  String directDeadlineIn(String time) {
    return 'Confirm receipt within $time h';
  }

  @override
  String get directTimeExpired => 'Expired. Refresh for the latest status.';

  @override
  String get directDriverOffer => 'The store offers this delivery fee';

  @override
  String get directDuesShort => 'Fees owed';

  @override
  String get directCustomerExplain =>
      'You pay the store directly after accepting the delivery fee and total. No money is transferred automatically.';

  @override
  String get directOffersShort => 'Delivery offers';

  @override
  String get podTitle => 'Delivery proof';

  @override
  String get podNoCode => 'Cannot use the delivery code?';

  @override
  String get podPhoto => 'Take a delivery photo';

  @override
  String get podPhotoHint =>
      'Photograph the parcel at the delivery point. Avoid faces, IDs and private documents.';

  @override
  String get podReason => 'Why was no code used?';

  @override
  String get podAbsent => 'Customer absent';

  @override
  String get podCodeFailed => 'Code not working';

  @override
  String get podOther => 'Other reason';

  @override
  String get podReasonText => 'Short explanation';

  @override
  String get podFlag =>
      'This completion will be flagged for review. Cash collection remains a separate step.';

  @override
  String get podSubmit => 'Complete with photo';

  @override
  String get podRetryPhoto => 'Retake photo';

  @override
  String get podReady => 'Photo ready';

  @override
  String get podError =>
      'Could not save delivery proof. Your delivery has not been confirmed. Try again.';

  @override
  String get podInvalidPhoto => 'Use a JPEG, PNG or WebP image under 10 MB.';

  @override
  String get podReasonRequired => 'Choose a reason, or write 3–300 characters.';

  @override
  String get podCode => 'Completed with verified code';

  @override
  String get podFallback => 'Photo completion without code. Needs review.';

  @override
  String get podUnknown => 'No verified proof recorded';

  @override
  String get podViewPhoto => 'View delivery photo';

  @override
  String get podReadError => 'Delivery proof is unavailable. Retry.';

  @override
  String get podPhotoError =>
      'Could not load the photo. Close and open it again.';

  @override
  String get podCustomerDone => 'Delivered with a confirmation photo';

  @override
  String get podCameraDenied =>
      'Allow camera access in your device settings, then try again.';

  @override
  String get podWrongState =>
      'This delivery is no longer in progress. Go back and refresh.';

  @override
  String get podNotAssigned =>
      'This delivery is not assigned to you. Go back and refresh.';

  @override
  String get podDisabledHint =>
      'Take a photo and choose a reason to enable completion.';

  @override
  String get adminOwnerOnly => 'Only the account owner can do this for now.';

  @override
  String get walletTitle => 'Commission';

  @override
  String get walletOwed => 'You owe the platform';

  @override
  String get walletAvailable => 'Available';

  @override
  String get walletAvailableUnknown => 'Not available yet';

  @override
  String get walletDues => 'You owe';

  @override
  String walletDuesLine(String amount) {
    return 'You owe $amount';
  }

  @override
  String get walletDuesUnknown => 'Not final yet';

  @override
  String get walletCompensations => 'Compensations';

  @override
  String get walletPrepaidCredit => 'Prepaid credit';

  @override
  String get walletCredit => 'Your credit';

  @override
  String get walletSettled => 'Account is clear';

  @override
  String get walletStateGrace =>
      'Pay within the grace period to keep taking orders.';

  @override
  String get walletStateWarning =>
      'Your shop will close soon unless you top up.';

  @override
  String get walletStateLocked =>
      'Your shop is closed to new orders until you top up. Orders already in progress will still finish.';

  @override
  String walletGraceEnds(String date) {
    return 'Pay before $date';
  }

  @override
  String walletDebtCap(String amount) {
    return 'Closes automatically at $amount owed';
  }

  @override
  String get walletTopupAction => 'I sent a top-up';

  @override
  String get walletTopupHelp =>
      'Send the amount to the platform, then tell us the amount and your transfer reference. The platform checks it and credits your account.';

  @override
  String get walletTopupHelpNoDestination =>
      'Already sent a top-up? Tell us the amount and your transfer reference here. The platform checks it and credits your account. Send new top-ups only after the payment details show.';

  @override
  String get walletTopupAmount => 'Amount';

  @override
  String get walletTopupRef => 'Transfer reference';

  @override
  String get walletTopupSent =>
      'Top-up request sent. It will be credited after review.';

  @override
  String get walletTopupPending => 'Waiting for review';

  @override
  String get walletTopupApproved => 'Credited';

  @override
  String get walletTopupRejected => 'Rejected';

  @override
  String get commissionTopupsTitle => 'Commission top-ups';

  @override
  String get commissionTopupsEmpty => 'No commission top-ups here';

  @override
  String get commissionTopupApproveTitle => 'Approve top-up';

  @override
  String get commissionTopupRejectTitle => 'Reject top-up';

  @override
  String commissionTopupRequestedLine(Object amount, Object symbol) {
    return 'Requested: $amount $symbol';
  }

  @override
  String get commissionTopupCreditedAmount => 'Credited amount';

  @override
  String get commissionTopupReason => 'Reason';

  @override
  String get commissionTopupReasonHint =>
      'Required when crediting less or rejecting';

  @override
  String get commissionTopupReasonRequired =>
      'Add a reason when crediting less or rejecting';

  @override
  String commissionTopupReasonLine(Object reason) {
    return 'Note: $reason';
  }

  @override
  String get commissionTopupReplyAttach =>
      'Attach a reply screenshot (optional)';

  @override
  String get commissionTopupReplyChange => 'Change the reply screenshot';

  @override
  String commissionTopupCreditedOf(
    Object credited,
    Object requested,
    Object symbol,
  ) {
    return 'Credited $credited of $requested $symbol';
  }

  @override
  String commissionTopupPriorClaims(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'The same reference was used in $count earlier reviewed requests',
      one: 'The same reference was used in 1 earlier reviewed request',
    );
    return '$_temp0';
  }

  @override
  String get commissionTopupProofView => 'View proof';

  @override
  String get commissionTopupProofTitle => 'Proof';

  @override
  String get commissionTopupCreditScale => 'Use at most 2 decimals.';

  @override
  String get commissionTopupCreditTooHigh =>
      'The credit can\'t be more than the requested amount.';

  @override
  String get commissionTopupErrInvalidAmount =>
      'That amount isn\'t valid. Check it and try again.';

  @override
  String get commissionTopupErrReasonRequired => 'Add a reason first.';

  @override
  String get commissionTopupErrInvalidProof =>
      'The reply screenshot couldn\'t be verified. Attach it again.';

  @override
  String get commissionTopupErrForbidden => 'You can\'t review this request.';

  @override
  String get commissionTopupReplyView => 'View reply';

  @override
  String get commissionTopupSaved => 'Review saved';

  @override
  String get commissionTopupConfirmTitle => 'Confirm the review';

  @override
  String commissionTopupConfirmShop(Object name) {
    return 'Store: $name';
  }

  @override
  String commissionTopupConfirmRef(Object reference) {
    return 'Reference: $reference';
  }

  @override
  String commissionTopupConfirmRequested(Object requested, Object symbol) {
    return 'Requested: $requested $symbol';
  }

  @override
  String commissionTopupConfirmCredit(Object credited, Object symbol) {
    return 'Credit to the store: $credited $symbol';
  }

  @override
  String commissionTopupConfirmCreditLower(Object credited, Object symbol) {
    return 'Credit to the store: $credited $symbol (less than requested)';
  }

  @override
  String get commissionTopupConfirmRejectNote => 'This top-up will be rejected';

  @override
  String get commissionTopupProofFailed =>
      'Couldn\'t open the proof. Try again.';

  @override
  String commissionTopupFailed(Object code) {
    return 'Review failed ($code)';
  }

  @override
  String get walletTopupsTitle => 'Top-up requests';

  @override
  String walletTopupCreditedOf(Object credited, Object requested) {
    return 'Credited $credited of the requested $requested';
  }

  @override
  String walletTopupReason(Object reason) {
    return 'Note: $reason';
  }

  @override
  String get walletTopupViewReply => 'View the reply';

  @override
  String get walletTopupReplyUnavailable => 'Could not open the reply';

  @override
  String get walletLedgerTitle => 'Account history';

  @override
  String get walletLedgerEmpty => 'No entries yet';

  @override
  String get walletKindTopup => 'Top-up';

  @override
  String get walletKindCommission => 'Order commission';

  @override
  String get walletKindDelivery => 'Delivery commission';

  @override
  String get walletKindReversal => 'Commission returned';

  @override
  String get walletKindAdjust => 'Adjustment';

  @override
  String get walletLocked =>
      'Your shop is locked because the commission account is overdue.';

  @override
  String get walletDebt =>
      'Clear your commission account before changing this.';

  @override
  String get handoffConfirm => 'I handed over the delivery fee';

  @override
  String get handoffConfirmDriver => 'I received the delivery fee';

  @override
  String get handoffConfirmBody => 'Confirm only when the money changed hands.';

  @override
  String get handoffComplain => 'Report a problem';

  @override
  String get handoffReasonHint => 'What went wrong?';

  @override
  String get handoffDone => 'Saved';

  @override
  String get handoffComplaintSent => 'Report sent to the platform.';

  @override
  String get handoffUnderReview => 'Report sent. The platform is reviewing it.';

  @override
  String get handoffWaitingOther =>
      'You confirmed. Waiting for the other side to confirm.';

  @override
  String get handoffAwaitDriver =>
      'Waiting for you: confirm once the merchant paid you the delivery fee.';

  @override
  String get handoffAwaitMerchant =>
      'Waiting for you: confirm once you paid the driver the delivery fee.';

  @override
  String get handoffLoadFailed => 'Could not load delivery fee confirmations.';

  @override
  String get handoffErrNotFound => 'This delivery fee record was not found.';

  @override
  String get handoffErrState =>
      'This delivery fee record already changed. Showing the latest state.';

  @override
  String get handoffReasonShort => 'At least 3 characters.';

  @override
  String handoffShopLabel(String shop) {
    return 'Shop: $shop';
  }

  @override
  String get handoffScopeUnknown =>
      'Delivery fee confirmations are being updated. Retry in a moment.';

  @override
  String get walletAmountInvalid =>
      'Enter an amount above zero, such as 200 or 150.50.';

  @override
  String get walletErrPending =>
      'You already have several top-up requests waiting. Wait for review first.';

  @override
  String get walletErrProof => 'The attached proof is not valid.';

  @override
  String get walletErrNoMerchant => 'No shop found for this account.';

  @override
  String get walletAccountInstapay => 'InstaPay';

  @override
  String get walletAccountVodafone => 'Vodafone Cash';

  @override
  String get walletAccountsUnavailable =>
      'Payment details unavailable. Pull to refresh.';

  @override
  String get walletErrKeyStore =>
      'Could not save this request safely on this device, so nothing was sent. Free some storage and try again.';

  @override
  String get walletPayeeCopy => 'Copy';

  @override
  String get walletPayeeCopied => 'Copied';

  @override
  String get walletGraceNeutral =>
      'Pay the amount you owe to keep your shop open.';

  @override
  String get merchantRemoved => 'Merchant removed';

  @override
  String get complaintDelete => 'Delete complaint';

  @override
  String get complaintDeleteConfirmTitle => 'Delete this complaint?';

  @override
  String get complaintDeleteConfirmBody =>
      'The complaint and its notifications will be removed for good. A linked chat or sanction stays, but is no longer linked to it.';

  @override
  String get complaintDeleted => 'Complaint deleted';

  @override
  String get complaintDeleteFailed =>
      'Could not delete the complaint. Please try again.';

  @override
  String get complaintStatusSaved => 'Status updated';

  @override
  String get complaintNoteAdded => 'Note added';

  @override
  String get complaintDeleteNoPermission =>
      'You do not have permission to delete this complaint.';

  @override
  String get complaintDecisionLabel => 'Decision for the customer';

  @override
  String get complaintDecisionHint =>
      'The customer sees this text. Internal admin notes stay private.';

  @override
  String get complaintResolutionNote => 'Resolution';

  @override
  String get complaintUnderReview => 'Under review';

  @override
  String get myRolesTitle => 'Your accounts';

  @override
  String get myRolesExplain =>
      'You can use Delwaqty in more than one way with the same login. To switch, open the other Delwaqty app and sign in with the same account.';

  @override
  String get myRolesSignInWith => 'Sign in with:';

  @override
  String get myRolesMainAccount => 'This is your main account';

  @override
  String myRolesOpenApp(String app) {
    return 'Open the $app app';
  }

  @override
  String get myRolesAppCustomer => 'Delwaqty';

  @override
  String get myRolesAppDriver => 'Delwaqty Delivery';

  @override
  String get myRolesAppProvider => 'Delwaqty Merchant';

  @override
  String myRolesOpenAppStore(String app) {
    return 'Open the $app app. Your store dashboard is there.';
  }

  @override
  String get permMemberView => 'See members';

  @override
  String get permMemberViewTimeline => 'See a member\'s history';

  @override
  String get permMemberViewComplaints => 'See a member\'s complaints';

  @override
  String get permMemberViewDocuments => 'See a member\'s documents';

  @override
  String get permMemberViewLocation => 'See a member\'s location';

  @override
  String get permMemberViewChatHistory => 'Read a member\'s chats';

  @override
  String get permMemberWarn => 'Warn members';

  @override
  String get permMemberRestrict => 'Restrict members';

  @override
  String get permMemberSuspend => 'Suspend members';

  @override
  String get permMemberModerate => 'Review member requests';

  @override
  String get permMemberBan => 'Ban members';

  @override
  String get permMemberDelete => 'Delete members';

  @override
  String get permOrderView => 'See orders';

  @override
  String get permOrderManage => 'Manage orders';

  @override
  String get permOrderDispatch => 'Send orders to drivers';

  @override
  String get permOrderCancel => 'Cancel orders';

  @override
  String get permMerchantView => 'See merchants';

  @override
  String get permMerchantEdit => 'Edit merchants';

  @override
  String get permMerchantApprove => 'Approve merchants';

  @override
  String get permMerchantSuspend => 'Suspend merchants';

  @override
  String get permPharmacyLicenseApprove => 'Approve pharmacy licenses';

  @override
  String get permDriverView => 'See drivers';

  @override
  String get permDriverApprove => 'Approve drivers';

  @override
  String get permDriverVerify => 'Verify drivers';

  @override
  String get permDriverSuspend => 'Suspend drivers';

  @override
  String get permOfferCreate => 'Create offers';

  @override
  String get permOfferReview => 'Review offers';

  @override
  String get permOfferApprove => 'Approve offers';

  @override
  String get permOfferPublish => 'Publish offers';

  @override
  String get permFinancialView => 'See the money screens';

  @override
  String get permFinancialSettlementApprove => 'Approve settlements';

  @override
  String get permFinancialTopupApprove => 'Approve top-ups';

  @override
  String get permFinancialWalletManage => 'Manage wallets';

  @override
  String get permFinancialCollect => 'Collect cash';

  @override
  String get permPlatformRevenue => 'See platform revenue';

  @override
  String get permEscalationView => 'See escalated cases';

  @override
  String get permEscalationResolve => 'Resolve escalated cases';

  @override
  String get permEmergencyView => 'See emergencies';

  @override
  String get permEmergencyAudio => 'Listen to emergency audio';

  @override
  String get permAdminCreate => 'Create admins';

  @override
  String get permAdminAssign => 'Assign admins';

  @override
  String get permAdminRoleAssign => 'Change admin roles';

  @override
  String get permAdminRegionAssign => 'Set admin areas';

  @override
  String get permAdminSupervisorAssign => 'Set who an admin reports to';

  @override
  String get permAdminSuspend => 'Suspend admins';

  @override
  String get permAnalyticsView => 'See reports';

  @override
  String get permAuditLogView => 'See the activity log';

  @override
  String get permSettingsView => 'See settings';

  @override
  String get permSettingsEdit => 'Change settings';

  @override
  String get permVerificationGrant => 'Give the verified badge';

  @override
  String get permGroupMembers => 'Members';

  @override
  String get permGroupOrders => 'Orders';

  @override
  String get permGroupMerchants => 'Merchants';

  @override
  String get permGroupDrivers => 'Drivers';

  @override
  String get permGroupOffers => 'Offers';

  @override
  String get permGroupFinance => 'Money';

  @override
  String get permGroupSupport => 'Support and emergencies';

  @override
  String get permGroupAdmins => 'Admins';

  @override
  String get permGroupPlatform => 'Reports and settings';

  @override
  String permGroupCount(int granted, int total) {
    return '$granted of $total on';
  }

  @override
  String get permOwnerOnlyHint =>
      'Some permissions (money, bans, deleting, admin management and others) can only be changed by the account owner.';

  @override
  String get permNeedAreaFirst =>
      'Choose this admin\'s area first, then try again.';

  @override
  String get permNothingToRevoke =>
      'You can\'t remove this permission. The owner set it, or it is outside your area.';

  @override
  String get permNotHeld => 'You can only give permissions you have yourself.';

  @override
  String get permAreaOutOfScope => 'That area is outside your area.';

  @override
  String get permNotYourAdmin => 'This admin is not under you.';

  @override
  String permPartialFail(int count, String names) {
    return 'The role was saved, but $count permission changes did not go through: $names.';
  }

  @override
  String permGroupCountLocked(int granted, int total, int locked) {
    return '$granted of $total on · $locked owner only';
  }

  @override
  String get permStateOn => 'On';

  @override
  String get permStateOff => 'Off';

  @override
  String get permStateOwnerOnly => 'Owner only';

  @override
  String get permLockedReason =>
      'Only the account owner can change this permission.';

  @override
  String get permSearchEmpty => 'No permission matches your search.';

  @override
  String get permConfirmTitle => 'Give this permission?';

  @override
  String permConfirmBody(String name) {
    return '\"$name\" gives access to money or to managing other admins. Are you sure?';
  }

  @override
  String get permConfirmYes => 'Yes, give it';

  @override
  String permGroupAllLocked(int locked) {
    return '$locked owner only';
  }

  @override
  String get permDifferentScope =>
      'This permission already exists for this admin in a different area. Remove it there first.';

  @override
  String get permStateOnOwnerOnly => 'On · owner only';

  @override
  String get idVerificationTitle => 'ID verification';

  @override
  String get idVerificationNone => 'Not submitted';

  @override
  String get idVerificationNoneSubtitle =>
      'Take a photo of your ID and send it';

  @override
  String get idVerificationPending => 'Under review';

  @override
  String get idVerificationPendingSubtitle => 'We\'re reviewing your request';

  @override
  String get idVerificationVerified => 'Verified';

  @override
  String get idVerificationVerifiedSubtitle => 'Your account is verified';

  @override
  String get idVerificationRejected => 'Rejected';

  @override
  String idVerificationRejectedReason(String reason) {
    return 'Rejected: $reason';
  }

  @override
  String get idVerificationSheetIntro =>
      'Take a photo of your national ID and your account gets verified';

  @override
  String get idVerificationPickPhoto => 'Photograph the ID';

  @override
  String get idVerificationRetakePhoto => 'Retake the photo';

  @override
  String get idVerificationPrivacy => 'Only the admin team can see the photo';

  @override
  String get idVerificationSubmit => 'Send request';

  @override
  String get idVerificationSuccessTitle => 'Request received';

  @override
  String get idVerificationSuccessBody =>
      'We\'ll review the photo and get back to you soon';

  @override
  String get idVerificationAlreadyPending =>
      'You already have a request under review';

  @override
  String get idVerificationAlreadyVerified =>
      'Your account is already verified';

  @override
  String get idVerificationSubmitFailed =>
      'The request didn\'t go through. Try again';

  @override
  String get idVerificationUnsupportedType =>
      'This file type isn\'t supported. Choose a photo';

  @override
  String get idVerificationTooLarge =>
      'The file is too big. It must be 10 MB or less';

  @override
  String get workRequestsTabApplications => 'Applications';

  @override
  String get workRequestsTabIdVerifications => 'ID verification';

  @override
  String get idVerificationsEmpty => 'No verification requests here';

  @override
  String get idVerificationRejectReasonHint =>
      'Write the rejection reason here';

  @override
  String get idVerificationReasonShownToCustomer =>
      'The customer will see this reason';

  @override
  String get driverNotOperational =>
      'Your account cannot make deliveries right now. Contact support.';

  @override
  String get rolesMatrixTitle => 'Roles and permissions';

  @override
  String get rolesMatrixIntro =>
      'The owner holds every permission. Other admins hold the default set for their own level inside their own region and branch, plus whatever the owner or their supervisor grants. The defaults differ by level: a village admin gets orders in his village, a center or governorate admin the operating set, so the default column is the one for your own level. An owner denial removes a permission even when the default would give it, and a grant does not clear a denial. The server enforces all of this; this page only shows it.';

  @override
  String get rolesMatrixColPermission => 'Permission';

  @override
  String get rolesMatrixColOwner => 'Owner';

  @override
  String get rolesMatrixColAdmin => 'Default for your level';

  @override
  String get rolesMatrixColGrant => 'Who can grant it';

  @override
  String get rolesMatrixColYouHold => 'You hold';

  @override
  String get rolesMatrixYouHoldYes => 'Yes';

  @override
  String get rolesMatrixYouHoldNo => 'No';

  @override
  String get rolesMatrixYouHoldFailed =>
      'Your own permissions could not be read, so the column showing what you hold is hidden.';

  @override
  String get permissionReachMemberChanged =>
      'The member changed while this was open, so nothing was changed. Open it again for the member you meant.';

  @override
  String get permissionReachReplaceEverywhere =>
      'This permission currently applies everywhere. Adding a region replaces that: the admin keeps it in that region only, not everywhere.';

  @override
  String get permissionReachReplaceFailedRestored =>
      'The region grant failed, so the everywhere grant was put back. Nothing changed.';

  @override
  String get permissionReachReplaceFailedLost =>
      'The region grant failed and the everywhere grant could not be put back. This admin has lost the permission; give it again.';

  @override
  String get permissionReachChanged =>
      'These grants changed while you were confirming, so nothing was removed. Check the list and confirm again.';

  @override
  String get rolesMatrixYes => 'Yes';

  @override
  String get rolesMatrixIfGranted => 'Only if granted';

  @override
  String get rolesMatrixOwnerOnly => 'Owner only';

  @override
  String get rolesMatrixOwnerOrSupervisor => 'Owner or supervisor';

  @override
  String get rolesMatrixLoadFailed =>
      'Could not load the permissions table. Try again.';

  @override
  String get extraRolesTitle => 'Extra app roles';

  @override
  String get extraRoleMerchant => 'Merchant';

  @override
  String get extraRoleDriver => 'Driver';

  @override
  String get extraRoleDelivery => 'Delivery captain';

  @override
  String get extraRoleProvider => 'Merchant (services)';

  @override
  String get extraRoleRemoveTitle => 'Remove this role?';

  @override
  String get extraRoleRemoveBody =>
      'The member will no longer be able to switch to this app.';

  @override
  String get extraRoleAdded => 'Role added';

  @override
  String get extraRoleRemoved => 'Role removed';

  @override
  String get extraRoleRemoveConfirm => 'Remove';

  @override
  String get permAdminCreateNotGranted =>
      'You need the owner to give you the permission to create admins first.';

  @override
  String get capEditorOpen => 'Roles and capabilities';

  @override
  String get capEditorTitle => 'Roles and capabilities';

  @override
  String get capEditorRolesTitle => 'Roles';

  @override
  String get capEditorCapsTitle => 'Capabilities';

  @override
  String get capEditorDefaultNote =>
      'Capabilities that come with the admin role by default are shown as on and can\'t be switched off here.';

  @override
  String get capEditorNotAdmin =>
      'This member is not an admin yet. Make them an admin first, then grant capabilities.';

  @override
  String get capEditorNoAccess =>
      'You can\'t view this member\'s capabilities.';

  @override
  String get capEditorLoadFailedTitle => 'Couldn\'t load capabilities';

  @override
  String get capEditorLoadFailedBody => 'Check your connection and try again.';

  @override
  String capEditorScopeArea(String area) {
    return 'Changes apply to: $area';
  }

  @override
  String get capEditorScopeAll => 'Changes apply everywhere';

  @override
  String capEditorSave(int count) {
    return 'Save changes ($count)';
  }

  @override
  String get capEditorSaveNone => 'No changes';

  @override
  String get capEditorDiscard => 'Discard';

  @override
  String get capEditorSaved => 'Capabilities updated';

  @override
  String capEditorPartial(int failed, int total) {
    return '$failed of $total changes were refused. The rest were saved.';
  }

  @override
  String capEditorPending(int count) {
    return '$count unsaved';
  }

  @override
  String get capEditorLeaveTitle => 'Leave without saving?';

  @override
  String get capEditorLeaveBody => 'Your unsaved changes will be lost.';

  @override
  String get capEditorLeaveYes => 'Leave';

  @override
  String get capEditorStateDefault => 'On by default';

  @override
  String get storeShareTitle => 'Share the store';

  @override
  String get storeShareScan => 'Scan the code to open the store in Delwaqty';

  @override
  String get storeShareCopyLink => 'Copy link';

  @override
  String get storeShareCopied => 'Link copied';

  @override
  String get acceptDeliveries => 'Accept deliveries';

  @override
  String get acceptingDeliveries => 'You accept new deliveries';

  @override
  String get notAcceptingDeliveries => 'You don\'t accept new deliveries';

  @override
  String get driverApplicationTitle => 'Driver application';

  @override
  String get plateOnRegistration => 'Plate on the registration';

  @override
  String get plateOnProfile => 'Plate on the profile';

  @override
  String get plateMismatch =>
      'The plate on the profile does not match the registration photo';

  @override
  String get duplicateIdentityBanner => 'Possible duplicate captain';

  @override
  String get duplicatePhoneMatches =>
      'Another captain has the same phone number';

  @override
  String get duplicateNationalIdMatches =>
      'Another captain has the same national ID';

  @override
  String get identityReviewTitle => 'Review identity';

  @override
  String get nationalIdHint => '14 digits, typed from the photo';

  @override
  String get nationalIdInvalid => 'The national ID must be 14 digits';

  @override
  String get nationalIdRequired =>
      'Record the national ID number before approving';

  @override
  String get identityDocumentMissing => 'No identity document on file';

  @override
  String get duplicateNationalId =>
      'This national ID already belongs to another captain';

  @override
  String get duplicateIdentity =>
      'Another captain already has this phone or national ID';

  @override
  String get identityOnFile => 'Identity document';

  @override
  String get identityGraceUntil => 'Identity grace until';

  @override
  String get identitySuspended =>
      'New offers are stopped until the identity is approved';

  @override
  String get backgroundCheckTitle => 'Background check';

  @override
  String get backgroundCheckNotChecked => 'Not checked';

  @override
  String get backgroundCheckInProgress => 'In progress';

  @override
  String get backgroundCheckClean => 'Checked - clear';

  @override
  String get backgroundCheckNotClean => 'Checked - not clear';

  @override
  String get backgroundCheckRecord => 'Record background check';

  @override
  String get backgroundCheckStatus => 'Result';

  @override
  String get backgroundCheckNote => 'Note';

  @override
  String get backgroundNoteMissing =>
      'A note is required for a background check';

  @override
  String get rejectReasonMissing => 'A reason is required to reject';

  @override
  String get insuranceExpires => 'Expires';

  @override
  String get insuranceExpired => 'Insurance expired';

  @override
  String get readyToApproveHint =>
      'The application is missing required documents';

  @override
  String get activeVehicleRequired => 'An active vehicle is required';

  @override
  String get driverNotFound => 'Captain not found';

  @override
  String get noPermission => 'You do not have permission for this';

  @override
  String get backgroundStatusInvalid => 'Pick a valid background check result';

  @override
  String get notRecorded => 'Not recorded';

  @override
  String get rereviewRequired => 'Needs re-review';

  @override
  String get expiryRequired => 'Set the document expiry before approving';

  @override
  String get plateShared => 'This plate is also on another captain\'s vehicle';

  @override
  String get documentExpiryMissing => 'No expiry set';

  @override
  String get offersOnHold =>
      'Add a phone number or renew your document to turn offers back on';

  @override
  String get addPhoneNumber => 'Add phone number';

  @override
  String get renewDocument => 'Renew document';

  @override
  String get setExpiryDate => 'Set expiry';

  @override
  String get missingDocuments => 'Missing documents';

  @override
  String homeMoreCategories(int count) {
    return '+$count';
  }

  @override
  String get customerRefusedAction => 'Customer refused the delivery';

  @override
  String get customerRefusedTitle => 'Customer refused the delivery';

  @override
  String get customerRefusedBody =>
      'The customer will not take the order. The delivery fee stays with them, the rest is refunded, and the platform pays you the delivery fee.';

  @override
  String get customerRefusedNoteHint => 'Note (optional, up to 300 characters)';

  @override
  String get customerRefusedRecorded =>
      'Recorded. The delivery fee is counted for you and the platform pays it.';

  @override
  String get customerRefusedAlready =>
      'This refusal was already reported. Nothing else was done.';

  @override
  String get customerRefusedFeeHeld =>
      'Reported. Your delivery fee is held pending a decision, so it is not counted for you yet.';

  @override
  String get customerRefusedDeliveryProven =>
      'The customer scanned the delivery code, so the order counts as delivered. A refusal cannot be reported.';

  @override
  String get customerRefusedFailed =>
      'Could not record the refusal. Try again.';

  @override
  String get insInsuranceIsStoppedRightNow => 'Insurance is stopped right now.';

  @override
  String get insTheAmountIsNotValid => 'The amount is not valid.';

  @override
  String get insAddTheTransferScreenshotFirst =>
      'Add the transfer screenshot first.';

  @override
  String get insTheTransferImageWasNot =>
      'The transfer image was not accepted. Upload it again.';

  @override
  String get insTheAmountIsBelowThe =>
      'The amount is below the minimum insurance.';

  @override
  String get insYouHaveTooManyTop =>
      'You have too many top-up requests still under review. Wait until they finish.';

  @override
  String get insThereIsNoFreeBalance => 'There is no free balance to settle.';

  @override
  String get insYouAlreadyHaveASettlement =>
      'You already have a settlement request under review.';

  @override
  String get insEnterTheAccountNumberThe =>
      'Enter the account number the money should go to.';

  @override
  String get insTheTimeYouPickedHas =>
      'The time you picked has already passed.';

  @override
  String get insTheHalfHourForEditing => 'The half hour for editing is over.';

  @override
  String get insThisOrderHasNoCaptain => 'This order has no captain yet.';

  @override
  String get insThisOrderIsInsideA =>
      'This order is inside a batch. Accept it from the batch screen.';

  @override
  String get insNotAMerchant => 'This account is not a merchant.';

  @override
  String get insNotACaptain => 'This account is not a captain.';

  @override
  String get insTheOrderChangedRefreshThe =>
      'The order changed. Refresh the screen.';

  @override
  String get insSomethingWentWrongTryAgain =>
      'Something went wrong. Try again.';

  @override
  String get insCaptain => 'Captain';

  @override
  String get insMerchant => 'Merchant';

  @override
  String get insCancel => 'Cancel';

  @override
  String get insConfirm => 'Confirm';

  @override
  String get insInsuranceManagement => 'Insurance management';

  @override
  String get insTryAgain => 'Try again';

  @override
  String get insInsuranceIsOn => 'Insurance is on';

  @override
  String get insStoppedBalancesStillOut =>
      'Insurance is stopped (balances can still be withdrawn through settlement)';

  @override
  String insCaptainsMoneyEgpMerchantsMoney(String p1, String p2) {
    return 'Captains\' money: $p1 EGP · Merchants\' money: $p2 EGP';
  }

  @override
  String get insTopUpRequests => 'Top-up requests';

  @override
  String get insOnlyTheOwnerCanApprove => 'Only the owner can approve top-ups.';

  @override
  String insPartyLine(String p1, String p2, String p3) {
    return '$p1: $p2 · $p3 EGP';
  }

  @override
  String insReferenceNumber(String p1) {
    return 'Reference number: $p1';
  }

  @override
  String get insTopUpApproved => 'Top-up approved.';

  @override
  String get insRejectTopUp => 'Reject top-up';

  @override
  String get insReason => 'Reason';

  @override
  String get insTopUpRejected => 'Top-up rejected.';

  @override
  String get insSettlementRequests => 'Settlement requests';

  @override
  String insAccountRequestedTime(String p1, String p2) {
    return 'Account: $p1\nRequested time: $p2';
  }

  @override
  String get insApproveSettlement => 'Approve settlement';

  @override
  String get insTransferTimeForExampleToday =>
      'Transfer time (for example: today after the afternoon prayer)';

  @override
  String get insSettlementApproved => 'Settlement approved.';

  @override
  String get insPostponeSettlement => 'Postpone settlement';

  @override
  String get insReasonForPostponing => 'Reason for postponing';

  @override
  String get insSettlementPostponed => 'Settlement postponed.';

  @override
  String get insTransfersWaiting => 'Transfers waiting';

  @override
  String insAccountPromisedTime(String p1, String p2) {
    return 'Account: $p1\nPromised time: $p2';
  }

  @override
  String get insTransferRecorded => 'Transfer recorded.';

  @override
  String get insRejectTransfer => 'Reject transfer';

  @override
  String get insTransferRejected => 'Transfer rejected.';

  @override
  String get insOrdersWithoutFullCover14 =>
      'Orders without full cover (14 days)';

  @override
  String insOrdersShortByEgp(String p1, String p2) {
    return '$p1 orders · short by $p2 EGP';
  }

  @override
  String get insCaptainInsurance => 'Captain insurance';

  @override
  String get insShopInsurance => 'Shop insurance';

  @override
  String get insInsurance => 'Insurance';

  @override
  String insBalanceEgp(String p1) {
    return 'Balance $p1 EGP';
  }

  @override
  String insStoppedYourBalanceIsEgp(String p1) {
    return 'Stopped. Your balance is $p1 EGP and you can withdraw it';
  }

  @override
  String insMoneyEgp(String p1) {
    return '$p1 EGP';
  }

  @override
  String get insTopUp => 'Top-up';

  @override
  String get insWithdrawal => 'Withdrawal';

  @override
  String get insHeldForAnOrder => 'Held for an order';

  @override
  String get insHoldReleased => 'Hold released';

  @override
  String get insGuaranteePaidToTheMerchant => 'Guarantee paid to the merchant';

  @override
  String get insRefundToACustomer => 'Refund to a customer';

  @override
  String get insSettlement => 'Settlement';

  @override
  String get insUnderReview => 'Under review';

  @override
  String get insApproved => 'Approved';

  @override
  String get insRejected => 'Rejected';

  @override
  String get insTransferred => 'Transferred';

  @override
  String get insPostponed => 'Postponed';

  @override
  String get insEnterAValidAmount => 'Enter a valid amount.';

  @override
  String get insAttachTheTransferImageFirst =>
      'Attach the transfer image first.';

  @override
  String get insTheTopUpRequestWas =>
      'The top-up request was sent. After review the balance goes up.';

  @override
  String get insSettlementRequestTitle => 'Settlement request';

  @override
  String insAmountLine(String p1) {
    return 'Amount: $p1';
  }

  @override
  String get insAccountNumberForTheTransfer =>
      'Account number for the transfer';

  @override
  String get insNow => 'Now';

  @override
  String get insTomorrow => 'Tomorrow';

  @override
  String get insAnotherDay => 'Another day';

  @override
  String get insContinue => 'Continue';

  @override
  String get insConfirmTheNumber => 'Confirm the number';

  @override
  String insTheMoneyWillBeSent(String p1) {
    return 'The money will be sent to exactly this number:\n$p1\nIs it correct?';
  }

  @override
  String get insFinalConfirmation => 'Final confirmation';

  @override
  String insYouAreAskingToSettle(String p1) {
    return 'You are asking to settle $p1. After the transfer you have a grace period to top up again, otherwise the account stops.';
  }

  @override
  String get insTheSettlementRequestWasSent =>
      'The settlement request was sent. You can edit the number within half an hour.';

  @override
  String get insNo => 'No';

  @override
  String get insYes => 'Yes';

  @override
  String get insEditAccountNumber => 'Edit account number';

  @override
  String get insSave => 'Save';

  @override
  String get insTheNumberWasUpdated => 'The number was updated.';

  @override
  String get insThisServiceIsNotAvailable =>
      'This service is not available right now.';

  @override
  String get insStoppedBanner =>
      'Insurance is stopped right now. Your money is safe and you can request a settlement to withdraw it. There is no top-up or new cover until it runs again.';

  @override
  String get insInsuranceBalance => 'Insurance balance';

  @override
  String insHeldForActiveOrders(String p1) {
    return 'Held for active orders: $p1';
  }

  @override
  String insFreeForNewOrders(String p1) {
    return 'Free for new orders: $p1';
  }

  @override
  String insMinimum(String p1) {
    return 'Minimum: $p1';
  }

  @override
  String get insBelowMinimumCaptain =>
      'Your balance is below the minimum. Top up to take cash orders.';

  @override
  String get insBelowMinimumMerchant =>
      'Your balance is below the minimum. Top up to keep insurance running.';

  @override
  String get insAfterTheLastSettlementThe =>
      'After the last settlement the top-up grace period passed. Top up to the minimum.';

  @override
  String get insTopUpInsurance => 'Top up insurance';

  @override
  String get insInstapay => 'InstaPay';

  @override
  String get insVodafoneCash => 'Vodafone Cash';

  @override
  String get insSendTheAmountToOne =>
      'Send the amount to one of these accounts and upload the transfer screenshot. The balance goes up after the owner reviews it.';

  @override
  String get insAmountEgp => 'Amount (EGP)';

  @override
  String get insReferenceNumberOptional => 'Reference number (optional)';

  @override
  String get insAddTheTransferScreenshot => 'Add the transfer screenshot';

  @override
  String insScreenshotAdded(String p1) {
    return 'Screenshot added: $p1';
  }

  @override
  String get insSendTheTopUpRequest => 'Send the top-up request';

  @override
  String get insWithdrawBalance => 'Withdraw balance';

  @override
  String get insYouCanRequestASettlement =>
      'You can request a settlement of your free balance. The owner reviews it and sets the transfer time.';

  @override
  String get insRequestASettlement => 'Request a settlement';

  @override
  String insSettlementRequestAmount(String p1) {
    return 'Settlement request $p1';
  }

  @override
  String get insEditTheNumber => 'Edit the number';

  @override
  String get insTransfers => 'Transfers';

  @override
  String get insOrdersDeliveredToYouWithout =>
      'Orders delivered to you without full cover';

  @override
  String insShortBy(String p1) {
    return 'Short by $p1';
  }

  @override
  String insFromGoodsValue(String p1, String p2) {
    return 'From $p1 · $p2';
  }

  @override
  String get insActivity => 'Activity';

  @override
  String get insNoActivityYet => 'No activity yet.';

  @override
  String get insAcceptedTheShortfallIsOn =>
      'Accepted. The shortfall is on you if the captain delivers less.';

  @override
  String get insCaptainCoverIncomplete =>
      'The captain\'s insurance does not cover the whole order';

  @override
  String insCoverLine(String p1, String p2, String p3) {
    return 'Covers $p1 of $p2 EGP. Short by $p3 EGP.';
  }

  @override
  String get insYouAcceptedThisDifference => 'You accepted this difference.';

  @override
  String get insAcceptAndCarryTheDifference =>
      'Accept and carry the difference';

  @override
  String pswitchTurnOnQuestion(String p1) {
    return 'Turn on $p1?';
  }

  @override
  String pswitchStopQuestion(String p1) {
    return 'Stop $p1?';
  }

  @override
  String get pswitchReasonRequired => 'Reason (required)';

  @override
  String get pswitchTurnOnAction => 'Turn on';

  @override
  String get pswitchStopAction => 'Stop';

  @override
  String pswitchCaptainsHoldEgp(String p1, String p2) {
    return '$p1 captains hold $p2 EGP';
  }

  @override
  String pswitchMerchantsHoldEgp(String p1, String p2) {
    return '$p1 merchants hold $p2 EGP';
  }

  @override
  String get pswitchPeopleStillHoldMoneyInside =>
      'People still hold money inside this service';

  @override
  String pswitchIfYouStopItTheir(String p1) {
    return '$p1\n\nIf you stop it: their wallet disappears from their app and there is no top-up or new cover. Their money is not touched, and each of them can still open their wallet, request a settlement and withdraw their balance.\n\nContinue stopping it?';
  }

  @override
  String get pswitchNoKeepItRunning => 'No, keep it running';

  @override
  String pswitchStopNamed(String p1) {
    return 'Stop $p1';
  }

  @override
  String pswitchTurnedOnDone(String p1) {
    return '$p1 turned on';
  }

  @override
  String pswitchStoppedDone(String p1) {
    return '$p1 stopped';
  }

  @override
  String get pswitchNothingChangedTryAgain => 'Nothing changed. Try again.';

  @override
  String pswitchLastChange(String p1, String p2) {
    return 'Last change: $p1, $p2';
  }

  @override
  String get pswitchPlatformSwitches => 'Platform switches';

  @override
  String get pswitchRefresh => 'Refresh';

  @override
  String get pswitchCouldNotLoadTheSwitches => 'Could not load the switches';

  @override
  String get pswitchOn => 'On';

  @override
  String get pswitchStopped => 'Stopped';

  @override
  String pswitchWhenOn(String p1) {
    return 'When on: $p1';
  }

  @override
  String pswitchWhenStopped(String p1) {
    return 'When stopped: $p1';
  }

  @override
  String pswitchMoneyHeldRightNowEgp(String p1, String p2) {
    return 'Money held right now: $p1 EGP in $p2 accounts';
  }

  @override
  String get denialCardTitle => 'Denied permissions';

  @override
  String get denialCardEmpty => 'No permission is denied to this admin.';

  @override
  String get denialDeny => 'Deny a permission';

  @override
  String get denialDenyTitle => 'Deny a permission';

  @override
  String get denialDenied => 'Permission denied.';

  @override
  String get denialLift => 'Lift';

  @override
  String get denialLiftTitle => 'Lift a denial';

  @override
  String denialLiftBody(String permission) {
    return 'The denial of $permission for this admin will be lifted. Continue?';
  }

  @override
  String get denialLifted => 'Denial lifted.';

  @override
  String get denialReasonLabel => 'Reason';

  @override
  String get denialReasonHelper =>
      'Write why, so the decision can be understood later';

  @override
  String get denialPermissionLabel => 'Permission';

  @override
  String get denialReplaced =>
      'A newer denial exists for the same permission. Review it and lift again.';

  @override
  String get denialNotIdentified =>
      'The denial you are lifting is not identified. Open the screen again.';

  @override
  String get denialOwnerCannotBeDenied =>
      'A permission cannot be denied to the owner.';

  @override
  String get denialUnknownPermission => 'That permission does not exist.';

  @override
  String get appointmentCardTitle => 'Appointment rights';

  @override
  String get appointmentCardEmpty => 'This admin holds no appointment rights.';

  @override
  String get appointmentGrant => 'Grant a right';

  @override
  String get appointmentGrantTitle => 'Grant an appointment right';

  @override
  String get appointmentGranted => 'Right granted.';

  @override
  String get appointmentRevokePathMissing =>
      'This server cannot take an appointment right back yet, so granting one would be irreversible. Update the server first.';

  @override
  String get appointmentRevoke => 'Revoke';

  @override
  String get appointmentRevokeTitle => 'Revoke an appointment right';

  @override
  String appointmentRevokeBody(String permission, String region) {
    return 'The right to $permission for $region will be revoked from this admin. Continue?';
  }

  @override
  String get appointmentRevoked => 'Right revoked.';

  @override
  String get appointmentAllRegions => 'Every region';

  @override
  String get appointmentUnknownRegion => 'Unknown region';

  @override
  String get appointmentGrantChanged =>
      'That grant was replaced since you opened it. The list has been refreshed; check it before revoking again.';

  @override
  String get ownerCheckFailed =>
      'Could not check whether this is the owner account.';

  @override
  String get appointmentChooseRegion => 'Choose a region';

  @override
  String get appointmentRightLabel => 'Right';

  @override
  String get appointmentNoSuchRight => 'That right is already gone.';

  @override
  String get posCustomersTitle => 'Customers and debts';

  @override
  String get posCustomersEmpty => 'No customers yet. Add the first one below.';

  @override
  String get posCustomersSearchHint => 'Search by name or phone';

  @override
  String get posCustomerNew => 'New customer';

  @override
  String get posCustomerSaved => 'Customer saved';

  @override
  String get posCustomerOwes => 'Owes';

  @override
  String get posCustomerTotalOutstanding => 'Total outstanding';

  @override
  String get posDebtLedgerTitle => 'Account activity';

  @override
  String get posDebtEmpty => 'No activity on this account yet';

  @override
  String get posDebtCharge => 'On credit';

  @override
  String get posDebtPayment => 'Payment';

  @override
  String get posDebtReversal => 'Reversal';

  @override
  String get posCustomerErrorGeneric =>
      'Could not load the customers. Try again.';

  @override
  String get posCustomerErrorSave => 'Could not save the customer. Try again.';

  @override
  String get posCustomerErrorNoShop => 'No shop is linked to your account.';

  @override
  String get posCustomerErrorForbidden =>
      'The customers and debts screen is for the shop owner.';

  @override
  String payoutErrorOverRequestLimit(String amount) {
    return 'A payout request can be at most $amount.';
  }

  @override
  String payoutErrorOverDailyLimit(String limit, String remaining) {
    return 'Today\'s payouts would pass $limit. You have $remaining left today.';
  }

  @override
  String adminPayoutCapsLine(String perRequest, String perDay) {
    return 'Limit: $perRequest per request, $perDay per day.';
  }

  @override
  String get supplyReceiptsTotalLabel => 'Total received';

  @override
  String get supplyReceiptsTotalNote =>
      'Computed from the receipts at read time — not a stored balance';

  @override
  String get supplyReceiptsRangeToday => 'Today';

  @override
  String get supplyReceiptsRangeMonth => 'This month';

  @override
  String get supplyReceiptsRangeAll => 'All';

  @override
  String get supplyReceiptsFresh => 'Up to date';

  @override
  String get supplyReceiptsStale => 'Out of date';

  @override
  String supplyReceiptsLastSync(String when) {
    return 'Last sync: $when';
  }

  @override
  String get supplyReceiptsSection => 'Receipts';

  @override
  String supplyReceiptsCount(int count) {
    return '$count receipts';
  }

  @override
  String get supplyReceiptsEmptyTitle => 'No receipts in this period';

  @override
  String get supplyReceiptsEmptyBody =>
      'No money received in this period yet. That does not mean there were no sales — only that no receipt has been recorded here yet.';

  @override
  String supplyReceiptsOrderRef(String ref) {
    return 'Order #$ref';
  }

  @override
  String supplyReceiptsInvoiceRef(String ref) {
    return 'Invoice #$ref';
  }

  @override
  String get supplyReceiptsNoReference => 'No reference';

  @override
  String supplyReceiptsReference(String ref) {
    return 'Reference: $ref';
  }

  @override
  String get supplyReceiptsWithCaptain => 'Still with the captain';

  @override
  String get supplyReceiptsCaptainTotal => 'Still with the captain';

  @override
  String get supplyReceiptsWithCaptainNote =>
      'Delivery fees not yet paid to the captain. Confirm once you pay them.';

  @override
  String get supplyReceiptsDriverHeading => 'Delivery fees still due to you';

  @override
  String get supplyReceiptsDriverNote =>
      'Delivery fees you have not been paid by the shop yet. Confirm once you receive them.';

  @override
  String get supplyReceiptsMethodVodafoneCash => 'Vodafone Cash';

  @override
  String get supplyReceiptsTotalMixed =>
      'This period holds more than one currency, so there is no single total.';

  @override
  String get supplyReceiptsRangeFailed =>
      'Could not read this period\'s receipts. That is not the same as none arriving.';

  @override
  String get supplyReceiptsRefreshFailed =>
      'The last refresh failed. What you see is the last successful read.';

  @override
  String get supplyReceiptsAmountUnspecified => 'Not specified';

  @override
  String get supplyReceiptsPayerCounter => 'Cashier';

  @override
  String supplyReceiptsCaptainName(String name) {
    return 'Captain $name';
  }

  @override
  String get adminPayoutCapsUnknown =>
      'The payout limit could not be read, so the limit on this approval is unknown.';

  @override
  String get reversalReasonRequired => 'Reversal reason (required)';

  @override
  String get reversalReasonHint =>
      'What changed since the refusal? This is recorded in the audit.';

  @override
  String get remittanceExtNoPendingRequest =>
      'There is no pending extension request on this obligation. Showing the latest state.';

  @override
  String get remittanceExtOverdueRefusal =>
      'The deadline has already passed, so an extension is no longer possible. Hand the cash to the shop as soon as possible.';

  @override
  String get remittanceExtAlreadyRequestedToday =>
      'You already requested an extension today. One request per day.';

  @override
  String get remittanceExtNotFound =>
      'This obligation was not found or is not yours. Showing the latest state.';

  @override
  String get remittanceExtInvalidState =>
      'This obligation is closed or already changed. Showing the latest state.';

  @override
  String get remittanceExtNotMerchant =>
      'Only the shop owner account can grant the extension.';

  @override
  String get remittanceExtNotDriver =>
      'Only the captain account can request the extension.';

  @override
  String get remittanceExtUnauthenticated => 'Sign in again and retry.';

  @override
  String get remittanceExtFailed =>
      'Something went wrong and the request was not carried out. Retry.';

  @override
  String remittanceDueOverdue(String due) {
    return 'Was due $due and is overdue';
  }

  @override
  String remittanceDueBy(String due) {
    return 'Hand over by $due';
  }

  @override
  String remittanceDueByMinutes(String due, int minutes) {
    return 'Hand over by $due · $minutes minutes left';
  }

  @override
  String get remittanceExtGrantConfirmTitle => 'Grant one more hour?';

  @override
  String get remittanceExtRequestConfirmTitle =>
      'Ask the shop for one more hour?';

  @override
  String get remittanceExtGrantConfirmBody =>
      'The captain gets one extra hour on the cash handover deadline. The new deadline will show here after you grant it.';

  @override
  String get remittanceExtRequestConfirmBody =>
      'The shop decides, and the deadline does not move without its approval. One request per day, and only before the deadline passes.';

  @override
  String get remittanceExtGranted =>
      'Extended by one hour. The new deadline is below.';

  @override
  String get remittanceExtRequestSent =>
      'Request sent to the shop. The deadline stays as it is until it approves.';

  @override
  String get remittanceObligationsLoadFailed =>
      'Could not load the cash handover obligations.';

  @override
  String get remittanceCashWithCaptain => 'Cash still with the captain';

  @override
  String get remittanceCashToHandShop => 'Cash to hand to the shop';

  @override
  String get remittanceCashMerchantHint =>
      'The captain hands the cash over within two hours. If he asks for one more hour, you grant it here before the deadline passes.';

  @override
  String get remittanceCashDriverHint =>
      'Hand the shop cash over within two hours. If you need one more hour, ask the shop before the deadline passes.';

  @override
  String remittanceCaptainName(String name) {
    return 'Captain: $name';
  }

  @override
  String remittanceShopName(String name) {
    return 'Shop: $name';
  }

  @override
  String get remittanceOverdueMerchant =>
      'The deadline passed, so no extension is possible. The captain gets no new work until he hands the cash over.';

  @override
  String get remittanceOverdueDriver =>
      'The deadline passed, so no extension is possible. Hand the cash to the shop to take work again.';

  @override
  String get remittanceExtNotRequested =>
      'The captain has not requested an extension on this obligation.';

  @override
  String get remittanceExtWaitingShop =>
      'Extension requested; waiting for the shop. The deadline stays as it is until it approves.';

  @override
  String get remittanceExtCaptainAsked =>
      'The captain asked for one more hour on this deadline.';

  @override
  String get remittanceExtGrantButton => 'Grant one more hour';

  @override
  String get remittanceExtRequestButton => 'Ask the shop for one more hour';

  @override
  String get remittanceQrTitle => 'Hand cash to the merchant';

  @override
  String get remittanceScanHint =>
      'Scan the QR the merchant shows after counting the cash, or type the code. This scan is what closes your obligation.';

  @override
  String get remittanceEnterCode => 'Remittance code';

  @override
  String get remittanceSuccess =>
      'Cash handed over and the obligation is closed.';

  @override
  String get remittanceTokenInvalid =>
      'That code is not valid. Ask the merchant to show a new QR.';

  @override
  String get remittanceTokenExpired =>
      'That QR expired. Ask the merchant to show a new one.';

  @override
  String get remittanceNoObligations =>
      'There is no open cash obligation to settle right now.';

  @override
  String get remittanceAmountTooHigh =>
      'The amount is more than the open obligation. Recount with the merchant.';

  @override
  String get remittanceNotDriver => 'This account is not a captain account.';

  @override
  String get remittanceMerchantTitle => 'Receive cash from the captain';

  @override
  String get remittanceAmountHint =>
      'Count the cash the captain handed over, enter the actual amount, then show the QR for him to scan.';

  @override
  String get remittanceCreateQr => 'Create remittance QR';

  @override
  String get remittanceQrValidHint =>
      'The QR is valid for 10 minutes and single-use.';

  @override
  String get pickupQrTitle => 'Pickup QR for the shop';

  @override
  String get pickupQrShow => 'Show pickup QR to the shop';

  @override
  String get pickupQrCreate => 'Create pickup QR';

  @override
  String get pickupQrHint =>
      'Show this QR to the shop. The cashier, or the merchant from the merchant app, scans it and the delivery starts.';

  @override
  String get pickupQrValidHint =>
      'The QR is valid for 5 minutes and single-use.';

  @override
  String get pickupQrNotReady => 'The order is not ready for pickup yet.';

  @override
  String get pickupQrNotYours => 'This delivery is not assigned to you.';

  @override
  String get pickupQrNoRide =>
      'There is no active delivery to start right now.';

  @override
  String get pickupQrSuspended =>
      'Your account is suspended right now, so this delivery cannot start.';

  @override
  String get pickupQrUseCashierScan =>
      'At this shop the delivery starts when the shop scans your pickup QR, at the cashier or from the merchant app. Show the QR to the shop.';

  @override
  String get pickupQrOrderNotFound =>
      'The order for this delivery was not found.';

  @override
  String pickupQrExpiresIn(String time) {
    return 'The QR expires in $time';
  }

  @override
  String get pickupQrExpired =>
      'This QR expired. Create a new one and show it to the shop.';

  @override
  String get pickupQrStarted => 'The delivery started.';

  @override
  String get merchantScanCaptainQr => 'Scan captain QR';

  @override
  String get merchantScanCaptainQrTitle => 'Scan the captain\'s pickup QR';

  @override
  String get merchantScanCaptainQrAim =>
      'Point the camera at the QR on the captain\'s phone';

  @override
  String get merchantScanCaptainQrManual => 'Code under the captain\'s QR';

  @override
  String get merchantPickupStarted =>
      'The delivery started. The order is out for delivery.';

  @override
  String get merchantPickupNotFound =>
      'This order is not one of your shop\'s orders. Refresh the list and try again.';

  @override
  String get merchantPickupNotAllowed =>
      'This account cannot hand orders to captains at this shop.';

  @override
  String get merchantPickupTokenInvalid =>
      'This QR is not valid. Ask the captain to show a new QR and scan it again.';

  @override
  String get merchantPickupTokenUsed =>
      'This QR was already used. Refresh the list to see the order\'s status.';

  @override
  String get merchantPickupTokenExpired =>
      'This QR expired. Ask the captain to show a new one and scan it straight away.';

  @override
  String get merchantPickupTokenOrderMismatch =>
      'This QR is for another order. Open the right order and scan its captain\'s QR.';

  @override
  String get merchantPickupCaptainMismatch =>
      'The captain showing this QR is not the captain assigned to this order.';

  @override
  String get merchantPickupRideNotReady =>
      'The captain\'s trip cannot start right now. Wait until the captain has arrived, then scan again.';

  @override
  String get merchantPickupOrderNotReady =>
      'The order is not ready to leave yet. Start preparing it first, then scan the captain\'s QR.';

  @override
  String get merchantPickupPriceNotAgreed =>
      'The captain has not accepted the delivery price yet. Wait for the acceptance, then scan.';

  @override
  String get merchantPickupCaptainSuspended =>
      'This captain\'s account is suspended, so the delivery cannot start. The order stays with you.';

  @override
  String get merchantPickupUseCashier =>
      'This shop starts deliveries at the cashier. Scan the captain\'s QR on the cashier program instead.';

  @override
  String get pharmacyLicenseTitle => 'Pharmacy license';

  @override
  String get pharmacyLicenseOpen => 'Pharmacy license';

  @override
  String get pharmacyLicenseIntro =>
      'Only a pharmacy with an approved license proof may sell medicine or use the cashier for it. Submit your license proof here; approval opens the gate, and a rejection tells you why.';

  @override
  String get pharmacyLicenseStatusNone => 'No proof submitted yet';

  @override
  String get pharmacyLicenseStatusSubmitted => 'Under review';

  @override
  String get pharmacyLicenseStatusApproved => 'Approved';

  @override
  String get pharmacyLicenseStatusRevoked => 'Revoked';

  @override
  String get pharmacyLicenseStatusRejected => 'Rejected — submit a new proof';

  @override
  String get pharmacyLicenseStatusExpired => 'Expired — submit a new proof';

  @override
  String get pharmacyLicenseStatusInactive =>
      'The approval is not in force right now — submit a new proof';

  @override
  String get pharmacyLicenseNumber => 'License number';

  @override
  String pharmacyLicenseNumberValue(String number) {
    return 'License number: $number';
  }

  @override
  String pharmacyLicenseExpiresOn(String date) {
    return 'Expires $date';
  }

  @override
  String pharmacyLicenseReason(String reason) {
    return 'Reason: $reason';
  }

  @override
  String get pharmacyLicensePickProof => 'Choose the license proof file';

  @override
  String get pharmacyLicensePickProofFirst =>
      'Enter the license number and choose the proof file first';

  @override
  String get pharmacyLicenseSubmit => 'Submit for review';

  @override
  String get pharmacyLicenseSubmitted => 'Proof submitted for review';

  @override
  String get pharmacyLicenseSubmitConfirmTitle => 'Review before you send';

  @override
  String pharmacyLicenseSubmitConfirmFile(String file) {
    return 'File: $file';
  }

  @override
  String get pharmacyLicenseSubmitConfirmBody =>
      'They will be sent for review. Sure?';

  @override
  String get pharmacyLicenseViewProof => 'View proof';

  @override
  String get pharmacyLicenseInvalidNumber => 'The license number is too short';

  @override
  String get pharmacyLicenseInvalidDocument =>
      'The proof file could not be accepted';

  @override
  String get pharmacyLicenseProofTypeNotAllowed =>
      'That file is not accepted — the proof must be a PDF or an image (JPG, PNG or WebP)';

  @override
  String get pharmacyLicenseProofTooBig =>
      'The file is larger than 10 MB — choose a smaller file';

  @override
  String get pharmacyLicenseNotAllowed =>
      'Only the shop owner can submit the proof';

  @override
  String get pharmacyLicenseFailed => 'Something went wrong. Try again';

  @override
  String get pharmacyLicenseAdminTitle => 'Pharmacy licenses';

  @override
  String get pharmacyLicenseAdminNone => 'Nothing in this queue';

  @override
  String get pharmacyLicenseAdminApprove => 'Approve';

  @override
  String get pharmacyLicenseAdminReject => 'Reject';

  @override
  String get pharmacyLicenseAdminRevoke => 'Revoke';

  @override
  String get pharmacyLicenseAdminReason => 'Reason';

  @override
  String get pharmacyLicenseAdminReasonOptional => 'Reason (optional)';

  @override
  String get pharmacyLicenseAdminExpiryOptional => 'Expiry date (optional)';

  @override
  String get pharmacyLicenseAdminDone => 'Done';

  @override
  String get pharmacyLicenseAdminNotAllowed =>
      'You cannot decide this shop\'s proof';

  @override
  String get pharmacyLicenseAdminReasonRequired => 'A reason is required';

  @override
  String get pharmacyLicenseAdminInvalidExpiry =>
      'The expiry date is already past';

  @override
  String get pharmacyLicenseAdminAlreadyDecided =>
      'This proof was already decided';

  @override
  String get pharmacyLicenseAdminNotSubmitted =>
      'No proof is waiting for this shop';

  @override
  String get pharmacyLicenseAdminNotApproved => 'This license is not approved';

  @override
  String get pharmacyLicenseAdminFailed => 'Something went wrong. Try again';

  @override
  String get pharmacyLicenseAdminVersionChanged =>
      'The proof changed after you saw it — review it again before deciding';

  @override
  String get typePharmacy => 'Pharmacy';

  @override
  String get typeJuiceShop => 'Juice shop';

  @override
  String get typeFood => 'Prepared food';

  @override
  String get typeGeneral => 'General store';

  @override
  String get shopTypeRequestsTitle => 'Shop type requests';

  @override
  String get shopTypeRequestsSubtitle =>
      'Merchants who wrote their activity by hand, waiting for a type decision';

  @override
  String get shopTypeCurrentType => 'Current type:';

  @override
  String get shopTypeRequestedActivity => 'Requested activity';

  @override
  String shopTypeRequestedNameValue(String name) {
    return 'Requested activity: $name';
  }

  @override
  String shopTypeSubmittedAt(String date) {
    return 'Submitted $date';
  }

  @override
  String shopTypeReviewedAt(String date) {
    return 'Reviewed $date';
  }

  @override
  String shopTypeApprovedType(String type) {
    return 'Approved type: $type';
  }

  @override
  String shopTypeReviewNote(String note) {
    return 'Review note: $note';
  }

  @override
  String get shopTypeApproveTitle => 'Approve shop type';

  @override
  String get shopTypeRejectTitle => 'Reject request';

  @override
  String get shopTypeSearchType => 'Search shop types';

  @override
  String get shopTypeNoTypeMatches => 'No shop type matches your search';

  @override
  String get shopTypeNoteOptional => 'Note (optional)';

  @override
  String get shopTypePickTypeRequired => 'Choose a shop type to continue';

  @override
  String get shopTypeConfirmApprove => 'Confirm approval';

  @override
  String get shopTypeConfirmReject => 'Confirm rejection';

  @override
  String get shopTypeApprovedDone => 'Request approved';

  @override
  String get shopTypeRejectedDone => 'Request rejected';

  @override
  String get shopTypeEmptyPending => 'No pending shop type requests';

  @override
  String get shopTypeEmptyApproved => 'No approved shop type requests yet';

  @override
  String get shopTypeEmptyRejected => 'No rejected shop type requests yet';

  @override
  String get shopTypeUnavailableTitle => 'Not available yet';

  @override
  String get shopTypeUnavailableBody =>
      'Shop type requests are not switched on yet. Try again later.';

  @override
  String get shopTypeLoadFailed => 'Could not load shop type requests';

  @override
  String get shopTypeLoadMore => 'Load more';

  @override
  String get shopTypeNotCashierType =>
      'This type cannot be used with the cashier. Choose another type.';

  @override
  String get shopTypeAlreadyDecided =>
      'This request was already decided and has been removed from the list.';

  @override
  String get shopTypeNotFound =>
      'This request no longer exists and has been removed from the list.';

  @override
  String get shopTypeMerchantNotFound =>
      'The merchant no longer exists, so this request has been removed from the list.';

  @override
  String get shopTypeDecideFailed => 'Could not save the decision. Try again.';

  @override
  String get merchantPenaltiesTitle => 'Captain-arrival cancellation fines';

  @override
  String get merchantPenaltiesSubtitle =>
      'Fines for orders cancelled after the captain arrived. Confirm or object before the deadline.';

  @override
  String get merchantPenaltiesEntryHint =>
      'Review fines and confirm or object before the deadline';

  @override
  String get merchantPenaltiesEmpty => 'No fines';

  @override
  String get merchantPenaltiesEmptyHint =>
      'You have no captain-arrival cancellation fines.';

  @override
  String get mpStatePendingAck => 'Waiting for your confirmation';

  @override
  String get mpStateDisputed => 'Your objection is under admin review';

  @override
  String get mpStateEscalated =>
      'Under admin review after the confirmation deadline passed';

  @override
  String get mpStateOutstanding => 'Outstanding — not collected yet';

  @override
  String get mpStateExecuted => 'Executed';

  @override
  String get mpStateCollected => 'Collected';

  @override
  String get mpStateRejected => 'Rejected';

  @override
  String get mpStateWaived => 'Waived';

  @override
  String get mpAckButton => 'Confirm fine';

  @override
  String get mpObjectButton => 'Object';

  @override
  String get mpAckConfirmTitle => 'Confirm this fine?';

  @override
  String get mpAckConfirmBody =>
      'Confirming executes the fine from your wallet. You can object instead if you disagree.';

  @override
  String get mpObjectTitle => 'Object to this fine';

  @override
  String get mpObjectNoteHint => 'Why do you object? (sent to admin review)';

  @override
  String get mpObjectSubmit => 'Send objection';

  @override
  String mpDeadlineRemaining(Object hours, Object minutes) {
    return '${hours}h ${minutes}m left to confirm or object';
  }

  @override
  String get mpDeadlinePassed => 'The confirmation deadline has passed';

  @override
  String mpOrderLabel(Object order) {
    return 'Order $order';
  }

  @override
  String get mpRecordedAt => 'Recorded';

  @override
  String get mpReasonLabel => 'Reason';

  @override
  String get mpCodeExecuted => 'The fine was executed';

  @override
  String get mpCodeDisputed => 'Your objection was sent to admin review';

  @override
  String get mpCodeEscalatedObjectionRecorded =>
      'Your objection was recorded and will be reviewed with the escalation';

  @override
  String get mpCodeInAdminReview => 'This fine is under admin review';

  @override
  String get mpCodeNotPending => 'This fine is not waiting for a decision now';

  @override
  String get mpCodeGenericError => 'Something went wrong. Please try again';

  @override
  String get adminMerchantPenaltiesTitle => 'Merchant fine review';

  @override
  String get adminMpFilterDisputed => 'Objections';

  @override
  String get adminMpFilterEscalated => 'Escalated';

  @override
  String get adminMpFilterAll => 'All';

  @override
  String get adminMpEmpty => 'Nothing to review';

  @override
  String get adminMpEmptyHint => 'No merchant fines match this filter.';

  @override
  String get adminMpAccept => 'Uphold fine';

  @override
  String get adminMpReject => 'Reject fine';

  @override
  String get adminMpDecisionNoteHint => 'Decision note (optional)';

  @override
  String get adminMpDecisionDone => 'Decision saved';

  @override
  String get adminMpDecisionFailed => 'The decision could not be saved';

  @override
  String get adminMpTotalAmount => 'Total fine';

  @override
  String get adminMpCaptainShare => 'Captain share';

  @override
  String get adminMpPlatformShare => 'Platform share';

  @override
  String get adminMpObjectionNote => 'Objection note';

  @override
  String get adminMpEscalationEvidence => 'Escalation evidence';

  @override
  String get adminMpAckDeadline => 'Ack deadline';

  @override
  String get adminMpObjectedAt => 'Objected at';

  @override
  String get adminMpEscalatedAt => 'Escalated at';

  @override
  String get adminMpAckTimeoutLabel => 'Merchant confirmation deadline (hours)';

  @override
  String adminMpAckTimeoutCurrent(Object hours) {
    return 'Current deadline: $hours hours';
  }

  @override
  String get adminMpAckTimeoutUnknown => 'Current deadline is not set';

  @override
  String get adminMpAckTimeoutHint => 'Hours, e.g. 48';

  @override
  String get adminMpAckTimeoutSave => 'Save deadline';

  @override
  String adminMpAckTimeoutSaved(Object hours) {
    return 'Deadline saved: $hours hours';
  }

  @override
  String get adminMpAckTimeoutInvalid => 'Enter a valid number of hours';

  @override
  String get captainCompensationsTitle => 'Cancellation compensations';

  @override
  String get captainCompensationsEmpty =>
      'No compensations yet. When a merchant cancels after you arrive, your compensation appears here.';

  @override
  String get capStatePendingAck => 'Waiting for merchant confirmation';

  @override
  String get capStateDisputed => 'Under admin review';

  @override
  String get capStateEscalated =>
      'Under admin review after the merchant deadline passed';

  @override
  String get capStateOutstanding => 'Confirmed — waiting for collection';

  @override
  String get capStateExecuted => 'Executed';

  @override
  String get capStateRejected => 'Rejected';

  @override
  String get capStateWaived => 'Merchant waived';

  @override
  String get adminMpMerchant => 'Merchant';

  @override
  String get adminMpAcceptedDistance => 'Accepted distance';

  @override
  String get adminMpArrivalDistance => 'Arrival distance at cancellation';

  @override
  String get adminMpEvidenceOrder => 'Order';

  @override
  String get adminMpEvidenceAmount => 'Penalty total';

  @override
  String get adminMpEvidenceCaptainShare => 'Captain share';

  @override
  String get adminMpEvidencePlatformShare => 'Platform share';

  @override
  String get adminMpEvidenceReason => 'Cancellation reason';

  @override
  String get adminMpEvidenceCreatedAt => 'Penalty recorded at';

  @override
  String get adminMpEvidenceDeadline => 'Ack deadline';

  @override
  String get adminMpEvidenceReminderAt => 'Reminder sent at';

  @override
  String get adminMpEvidenceEscalatedAt => 'Escalated at';

  @override
  String get adminMpEvidenceNotifications =>
      'Notifications sent to the merchant';

  @override
  String adminMpEvidenceDistanceKm(String value) {
    return '$value km';
  }

  @override
  String adminMpEvidenceDistanceM(String value) {
    return '$value m';
  }

  @override
  String get adminHandoffFollowups => 'Handoff follow-ups';

  @override
  String get handoffFollowupsEmpty => 'Nothing needs a follow-up';

  @override
  String get handoffFollowupsEmptyBody =>
      'A complaint, or a handoff one side confirmed and the other left for more than 24 hours, shows up here.';

  @override
  String get handoffFollowupOrder => 'Order';

  @override
  String get handoffFollowupResolve => 'Close the follow-up';

  @override
  String get handoffFollowupResolveHint => 'Note (optional)';

  @override
  String get handoffFollowupResolved => 'Follow-up closed';

  @override
  String get handoffStatePending => 'Waiting for both sides';

  @override
  String get handoffStateMerchantConfirmed =>
      'Shop confirmed, waiting for the captain';

  @override
  String get handoffStateDriverConfirmed =>
      'Captain confirmed, waiting for the shop';

  @override
  String get handoffStateComplaint => 'A complaint is filed';

  @override
  String get handoffComplaintFromDriver => 'Complaint filed by the captain';

  @override
  String get handoffComplaintFromMerchant => 'Complaint filed by the shop';

  @override
  String get handoffStateBothConfirmed => 'Both confirmed';

  @override
  String get handoffStateResolved => 'Closed';

  @override
  String get languagePhoneOption => 'Phone language';

  @override
  String get languageFirstRunTitle => 'Choose your language';

  @override
  String get authSignInCancelled => 'Sign-in was cancelled.';

  @override
  String get locationLatitudeLabel => 'Location (Lat)';

  @override
  String get locationLongitudeLabel => 'Location (Lng)';

  @override
  String get unitKilo => 'Kilo';

  @override
  String unitKilos(int count) {
    return '$count kilos';
  }

  @override
  String get unitKiloAndQuarter => 'Kilo and a quarter';

  @override
  String get unitKiloAndHalf => 'Kilo and a half';

  @override
  String get unitThreeQuarterKilo => 'Three quarters of a kilo';

  @override
  String unitGrams(int count) {
    return '$count grams';
  }

  @override
  String unitForAmount(String amount) {
    return 'For $amount EGP';
  }

  @override
  String get unitBundle => 'Bundle';

  @override
  String get unitOnePiece => 'One piece';

  @override
  String unitPack(int count) {
    return 'Pack of $count';
  }

  @override
  String get unitCarton => 'Carton';

  @override
  String get unitLiter => 'Liter';

  @override
  String unitLiters(String count) {
    return '$count liters';
  }

  @override
  String unitApproxKilo(String count) {
    return '≈ $count kg';
  }

  @override
  String unitApproxGrams(int count) {
    return '≈ $count g';
  }
}
