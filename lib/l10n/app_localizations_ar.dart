// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Arabic (`ar`).
class AppLocalizationsAr extends AppLocalizations {
  AppLocalizationsAr([String locale = 'ar']) : super(locale);

  @override
  String get noSavedAddressesMessage =>
      'احفظ بيتك أو شغلك أو أي مكان علشان تطلب أسرع المرة الجاية.';

  @override
  String get accuracyApproximate =>
      'موقعك تقريبي. ظبّط العلامة على الخريطة لو احتجت.';

  @override
  String get appTitle => 'دلوقتي';

  @override
  String get home => 'الرئيسية';

  @override
  String get hello => 'مرحباً';

  @override
  String helloName(String name) {
    return 'مرحباً $name 👋';
  }

  @override
  String get goodEvening => 'مساء الخير';

  @override
  String get fastestWayToOrder => 'أسرع طريقة للطلب من كل خدماتك';

  @override
  String get places => 'مكان';

  @override
  String get freeDeliveryPromoSub => 'على الطلبات فوق 200 ج.م';

  @override
  String get offersPromoSub => 'خصومات حصرية على متاجر مختارة';

  @override
  String get welcome => 'أهلاً';

  @override
  String get login => 'تسجيل الدخول';

  @override
  String get signIn => 'تسجيل الدخول';

  @override
  String get emailOrPhone => 'البريد الإلكتروني أو الهاتف';

  @override
  String get emailOrUsername => 'البريد الإلكتروني أو اسم المستخدم';

  @override
  String get rememberMe => 'تذكرني';

  @override
  String get or => 'أو';

  @override
  String get logout => 'تسجيل الخروج';

  @override
  String get confirmLogout => 'هل أنت متأكد أنك تريد تسجيل الخروج؟';

  @override
  String get register => 'إنشاء حساب';

  @override
  String get createAccount => 'إنشاء حساب جديد';

  @override
  String get fillDetailsToStart => 'أكمل بياناتك للبدء';

  @override
  String get preferencesTitle => 'التفصيلات';

  @override
  String get customizeExperience => 'خصّص تجربتك';

  @override
  String get receiveUpdatesOffers => 'استقبال التحديثات والعروض';

  @override
  String get findNearbyServices => 'إيجاد الخدمات القريبة';

  @override
  String get reviewAndConfirm => 'مراجعة وتأكيد';

  @override
  String get reviewSummaryHint => 'راجع بياناتك قبل ما تعمل حسابك';

  @override
  String get accountTypeLabel => 'نوع الحساب';

  @override
  String get documentsAttached => 'المستندات المرفقة';

  @override
  String get noDocumentsRequired => 'مفيش مستندات مطلوبة';

  @override
  String get email => 'البريد الإلكتروني';

  @override
  String get location => 'الموقع';

  @override
  String get password => 'كلمة المرور';

  @override
  String get forgotPassword => 'نسيت كلمة المرور؟';

  @override
  String get resetPassword => 'إعادة تعيين كلمة المرور';

  @override
  String get settings => 'الإعدادات';

  @override
  String get openSettings => 'فتح الإعدادات';

  @override
  String get profile => 'الملف الشخصي';

  @override
  String get language => 'اللغة';

  @override
  String get theme => 'السمة';

  @override
  String get darkMode => 'الوضع الداكن';

  @override
  String get lightMode => 'الوضع الفاتح';

  @override
  String get systemMode => 'تلقائي';

  @override
  String get save => 'حفظ';

  @override
  String get merchantDeliveryPolicyTitle => 'شروط التوصيل';

  @override
  String get merchantDeliveryPolicySaved => 'اتحدّثت شروط التوصيل';

  @override
  String get merchantDeliveryPolicyFailed => 'معرفناش نحدّث شروط التوصيل';

  @override
  String merchantDeliveryPolicyOpenGroup(int otherStoreCount) {
    return 'المتجر ده عنده عربة مفتوحة وقت تأكيد الطلب. عدد المتاجر الأخرى فيها: $otherStoreCount. استنى لما الطلب يخلص قبل ما تغيّر نوع التوصيل، أو تواصل مع الدعم لو العربة فضلت مفتوحة.';
  }

  @override
  String merchantDeliveryPolicyOpenGroupsWithOthers(int groupCount) {
    return 'عدد العربات المفتوحة للمتجر ده وقت تأكيد الطلب هو $groupCount. متاجر أخرى مشاركة فيها. استنى لما الطلبات تخلص قبل ما تغيّر نوع التوصيل، أو تواصل مع الدعم لو فضلت مفتوحة.';
  }

  @override
  String merchantDeliveryPolicyOpenGroupsOwnStore(int groupCount) {
    return 'عدد العربات المفتوحة للمتجر ده وقت تأكيد الطلب هو $groupCount. كلها خاصة بالمتجر ده بس. استنى لما الطلبات تخلص قبل ما تغيّر نوع التوصيل، أو تواصل مع الدعم لو فضلت مفتوحة.';
  }

  @override
  String merchantDeliveryPolicyRange(String min, String max) {
    return 'من $min لـ $max';
  }

  @override
  String get merchantDeliveryPolicyMinutes => 'دقيقة';

  @override
  String get merchantDeliveryPolicyReasonOptional => 'اختياري';

  @override
  String get cancel => 'إلغاء';

  @override
  String get delete => 'حذف';

  @override
  String get edit => 'تعديل';

  @override
  String get submit => 'إرسال';

  @override
  String get loading => 'بنجهّز…';

  @override
  String get error => 'خطأ';

  @override
  String get success => 'نجاح';

  @override
  String get noData => 'مفيش بيانات';

  @override
  String get retry => 'جرّب تاني';

  @override
  String get confirm => 'تأكيد';

  @override
  String get yes => 'نعم';

  @override
  String get no => 'لا';

  @override
  String get ok => 'موافق';

  @override
  String get appName => 'دلوقتي';

  @override
  String get share => 'مشاركة';

  @override
  String get appNameAr => 'دلوقتي';

  @override
  String get splashTagline => 'كل احتياجاتك... في تطبيق واحد';

  @override
  String get splashTaglineAlt => 'Every need. One app.';

  @override
  String get egyptStatementLead => 'مصر';

  @override
  String get egyptStatementBody => 'دايمًا بتقدم للعالم';

  @override
  String get egyptStatementLeadAlt => 'Egypt.';

  @override
  String get egyptStatementBodyAlt => 'Always moving the world forward.';

  @override
  String get madeInEgypt => 'صنع في مصر';

  @override
  String get madeInEgyptAlt => 'Made in Egypt 🇪🇬';

  @override
  String get splashLoading => 'بنجهّزلك التطبيق…';

  @override
  String get onboardingNext => 'التالي';

  @override
  String get onboardingSkip => 'تخطي';

  @override
  String get onboardingDone => 'ابدأ الآن';

  @override
  String get onboardingTitle1 => 'كل احتياجاتك... في تطبيق واحد';

  @override
  String get onboardingDesc1 =>
      'اطلب الطعام، احجز الخدمات، وتسوق أونلاين من المتاجر القريبة منك. كل ما تحتاجه، في متناول يدك.';

  @override
  String get onboardingTitle2 => 'اطلب الطعام';

  @override
  String get onboardingDesc2 =>
      'تصفح المطاعم، استكشف القوائم، خصّص وجبتك، واحصل على توصيل سريع لبابك.';

  @override
  String get onboardingTitle3 => 'احجز الخدمات';

  @override
  String get onboardingDesc3 =>
      'تنظيف، كهربائي، سباك، تصليح تكييف — احجز محترفين موثوقين في ثوانٍ.';

  @override
  String get onboardingTitle4 => 'تتبع طلبك';

  @override
  String get onboardingDesc4 =>
      'تتبع مباشر، خريطة حية، وقت الوصول للسائق، وإشعارات فورية لكل طلب.';

  @override
  String get onboardingTitle5 => 'ابدأ الآن';

  @override
  String get onboardingDesc5 =>
      'كل شيء يدور حول دلوقتي. تطبيقك الخارق للحياة اليومية.';

  @override
  String get welcomeTitle => 'مرحباً بك في دلوقتي';

  @override
  String get welcomeSubtitle => 'اطلب. تسوق. كله في دلوقتي.';

  @override
  String get welcomeLoginButton => 'لدي حساب بالفعل';

  @override
  String get welcomeRegisterButton => 'إنشاء حساب جديد';

  @override
  String get welcomeGuestButton => 'المتابعة كضيف';

  @override
  String get fullName => 'الاسم الكامل';

  @override
  String get confirmPassword => 'تأكيد كلمة المرور';

  @override
  String get alreadyHaveAccount => 'لدي حساب بالفعل؟';

  @override
  String get dontHaveAccount => 'معندكش حساب؟';

  @override
  String get resetEmailSent => 'كلمة السر اتغيرت. تقدر تسجّل دخول دلوقتي.';

  @override
  String get resetEmailHint =>
      'أدخل رقم هاتفك وأكّد ملكيته عبر واتساب، ثم اختر كلمة مرور جديدة.';

  @override
  String get backToLogin => 'العودة لتسجيل الدخول';

  @override
  String get noConnection => 'مفيش نت';

  @override
  String get connectionRestored => 'النت رجع تاني';

  @override
  String get continueAsGuest => 'المتابعة كضيف';

  @override
  String get getStarted => 'ابدأ';

  @override
  String get appearance => 'المظهر';

  @override
  String get notifications => 'الإشعارات';

  @override
  String get rewards => 'المكافآت';

  @override
  String get rewardsHint => 'مكافآت عيد الميلاد وذكرى الحساب';

  @override
  String get noRewards => 'مفيش مكافآت لسه';

  @override
  String get noRewardsMessage =>
      'تُمنح المكافآت في عيد ميلادك وفي ذكرى حسابك السنوية.';

  @override
  String get rewardBirthday => 'مكافأة عيد الميلاد';

  @override
  String get rewardAnniversary => 'مكافأة ذكرى الحساب';

  @override
  String rewardPeriodBirthday(int year) {
    return 'هدية عيد الميلاد لعام $year';
  }

  @override
  String rewardPeriodAnniversary(int years) {
    return 'معنا منذ $years سنوات';
  }

  @override
  String get rewardStatusGranted => 'ممنوحة';

  @override
  String get rewardStatusClaimed => 'اتستلمت';

  @override
  String get rewardStatusExpired => 'منتهية';

  @override
  String get benefitNone => 'هدية شكر';

  @override
  String get benefitCoupon => 'كوبون';

  @override
  String get benefitPromoCode => 'كود خصم';

  @override
  String get benefitOffer => 'عرض';

  @override
  String get benefitCodeCopy => 'كود خصم';

  @override
  String get benefitFreeDelivery => 'توصيل مجاني';

  @override
  String get back => 'رجوع';

  @override
  String get requiredField => 'مطلوب';

  @override
  String get search => 'بحث';

  @override
  String get searchHint => 'ابحث عن مطعم، منتج، خدمة أو أي شيء...';

  @override
  String get searchNoResults => 'مفيش نتائج';

  @override
  String get searchNoResultsMessage => 'جرّب مصطلح بحث مختلف أو تصفح الفئات.';

  @override
  String get sortBy => 'ترتيب حسب';

  @override
  String get sortByDistance => 'المسافة';

  @override
  String get sortByRating => 'التقييم';

  @override
  String get sortByPrice => 'السعر';

  @override
  String get popular => 'الأشهر';

  @override
  String get restaurants => 'المطاعم';

  @override
  String get grocery => 'البقالة';

  @override
  String get supermarket => 'السوبرماركت';

  @override
  String get fruits => 'فواكه وخضروات';

  @override
  String get meat => 'لحوم ودواجن';

  @override
  String get seafood => 'مأكولات بحرية';

  @override
  String get bakery => 'المخبوزات';

  @override
  String get sweets => 'حلويات ومشروبات';

  @override
  String get flowers => 'ورود وهدايا';

  @override
  String get clothing => 'ملابس';

  @override
  String get shoes => 'أحذية';

  @override
  String get electronics => 'إلكترونيات';

  @override
  String get mobile => 'هواتف محمولة';

  @override
  String get furniture => 'أثاث';

  @override
  String get fashion => 'أزياء';

  @override
  String get appliances => 'أجهزة منزلية';

  @override
  String get homeServices => 'خدمات المنزل';

  @override
  String get cafe => 'مقاهي ومشروبات';

  @override
  String get petShop => 'محل حيوانات أليفة';

  @override
  String get fitness => 'لياقة ونوادي رياضية';

  @override
  String get gas => 'محطات وقود';

  @override
  String get carwash => 'غسيل سيارات';

  @override
  String get delivery => 'التوصيل';

  @override
  String get offers => 'العروض';

  @override
  String get recommended => 'الموصى بها';

  @override
  String get nearby => 'القريبة';

  @override
  String get recentOrders => 'الطلبات الأخيرة';

  @override
  String get viewAll => 'عرض الكل';

  @override
  String get mainCategories => 'الفئات الرئيسية';

  @override
  String get discoverNearby => 'اكتشف بالقرب منك';

  @override
  String get homeHeadline => 'دلوقتي .. كل اللي محتاجه';

  @override
  String get homeHeadlineSub => 'مطاعم • متاجر • خدمات .. وأكثر';

  @override
  String get discoverBest => 'اكتشف الأفضل';

  @override
  String get nearbySubtitle => 'أفضل الخيارات حول موقعك الحالي';

  @override
  String get closest => 'الأقرب';

  @override
  String get topRated => 'الأعلى تقييمًا';

  @override
  String get egyptStatementTitle => 'مصر';

  @override
  String get egyptStatementTagline => 'دائماً بتقدم للعالم';

  @override
  String get greetingSubtitle => 'دائماً معك ... كل احتياجاتك في مكان واحد';

  @override
  String get addToCart => 'أضف للسلة';

  @override
  String get cart => 'سلة المشتريات';

  @override
  String get checkout => 'الدفع';

  @override
  String get placeOrder => 'تأكيد الطلب';

  @override
  String get orderPlaced => 'طلبك راح!';

  @override
  String get orderTracking => 'تتبع الطلب';

  @override
  String get orderHistory => 'سجل الطلبات';

  @override
  String get myOrders => 'طلباتي';

  @override
  String get deliveryAddress => 'عنوان التوصيل';

  @override
  String get paymentMethod => 'طريقة الدفع';

  @override
  String get orderSummary => 'ملخص الطلب';

  @override
  String get subtotal => 'المجموع الفرعي';

  @override
  String get deliveryFee => 'أجرة التوصيل';

  @override
  String get tax => 'الضريبة';

  @override
  String get total => 'الإجمالي';

  @override
  String get estimatedTime => 'الوقت المقدر';

  @override
  String get estimatedArrival => 'الوقت المقدر للوصول';

  @override
  String get minutes => 'دقيقة';

  @override
  String get orderStatus => 'حالة الطلب';

  @override
  String get deliveryStatus => 'حالة التوصيل';

  @override
  String get driverAssignedPending => 'الكابتن هيتعيّن قريب';

  @override
  String get driverSearchRetried => 'بندوّر على كابتن تاني';

  @override
  String get dispatchStuckMessage =>
      'مفيش كابتن قبل لحد دلوقتي. شوف النت وجرّب تاني.';

  @override
  String get deliveryAddressNotFound =>
      'مقدرناش نلاقي العنوان ده. اكتب عنوان أدق.';

  @override
  String get loginRequired => 'سجّل دخول الأول';

  @override
  String get thisDevice => 'الموبايل ده';

  @override
  String get accountDeletionInfo =>
      'سجلت خروج. لو حذف الحساب مكملش، كلمنا على delwaqty.app@gmail.com';

  @override
  String get emptyCart => 'سلتك فارغة';

  @override
  String get emptyCartMessage => 'أضف منتجات من المطاعم والمتاجر للبدء.';

  @override
  String get clearCart => 'تفريغ السلة';

  @override
  String get browseMerchants => 'تصفح المتاجر';

  @override
  String get proceedToCheckout => 'متابعة للدفع';

  @override
  String get noOrders => 'مفيش طلبات لسه';

  @override
  String get noOrdersMessage => 'سيظهر سجل طلباتك هنا.';

  @override
  String get categoriesTitle => 'الفئات';

  @override
  String get workingHours => 'ساعات العمل';

  @override
  String get deliveryTime => 'وقت التوصيل';

  @override
  String get rating => 'التقييم';

  @override
  String get reviews => 'التقييمات';

  @override
  String get menu => 'القائمة';

  @override
  String get details => 'التفاصيل';

  @override
  String get gallery => 'المعرض';

  @override
  String get offersTab => 'العروض';

  @override
  String get branches => 'الفروع';

  @override
  String get addBranch => 'إضافة فرع';

  @override
  String get branchName => 'اسم الفرع';

  @override
  String get phone => 'الهاتف';

  @override
  String get address => 'العنوان';

  @override
  String get selectBranch => 'اختر الفرع';

  @override
  String get applyCoupon => 'تطبيق كود الخصم';

  @override
  String get couponCode => 'كود الخصم';

  @override
  String get removeCoupon => 'إزالة كود الخصم';

  @override
  String get couponApplied => 'كود الخصم اتطبّق';

  @override
  String get couponInvalid => 'كود الخصم غير صالح';

  @override
  String get quantity => 'الكمية';

  @override
  String get specialInstructions => 'تعليمات خاصة';

  @override
  String get specialInstructionsHint => 'عندك حساسية أو تفضيلات؟';

  @override
  String get orderConfirmed => 'الطلب اتأكد';

  @override
  String get orderConfirmedMessage => 'طلبك اتأكد والمطعم بدأ يجهّزه.';

  @override
  String get preparing => 'بيتجهّز';

  @override
  String get ready => 'جاهز';

  @override
  String get outForDelivery => 'في الطريق';

  @override
  String get delivered => 'اتسلّم';

  @override
  String get cancelled => 'ملغي';

  @override
  String get rateOrder => 'تقييم الطلب';

  @override
  String get reorder => 'إعادة الطلب';

  @override
  String get callDriver => 'الاتصال بالسائق';

  @override
  String get chatDriver => 'محادثة الكابتن';

  @override
  String get shareLocation => 'مشاركة الموقع';

  @override
  String get thankYou => 'شكراً لك!';

  @override
  String get orderSuccessMessage => 'طلبك راح. تقدر تتابعه لحظة بلحظة.';

  @override
  String get backToHome => 'العودة للرئيسية';

  @override
  String get trackYourOrder => 'تتبع طلبك';

  @override
  String get itemAddedToCart => 'تمت إضافة المنتج للسلة';

  @override
  String get viewCart => 'عرض السلة';

  @override
  String get selectDeliveryAddress => 'اختر عنوان التوصيل';

  @override
  String get addNewAddress => 'إضافة عنوان جديد';

  @override
  String get addressLabel => 'الاسم (مثال: البيت)';

  @override
  String get addressLocationRequired =>
      'حدد المكان على الخريطة عشان نحفظ العنوان ده.';

  @override
  String get addressSaved => 'العنوان اتحفظ';

  @override
  String get savedAddresses => 'العناوين المحفوظة';

  @override
  String get myAddresses => 'عناويني';

  @override
  String get addAddress => 'إضافة عنوان';

  @override
  String get addressLabelHint => 'الاسم (المنزل، العمل...)';

  @override
  String get setAsDefaultAddress => 'تعيين كافتراضي';

  @override
  String get defaultAddressBadge => 'افتراضي';

  @override
  String get deleteAddressConfirm => 'تحذف العنوان المحفوظ ده؟';

  @override
  String get addressDeleted => 'العنوان اتحذف';

  @override
  String get addressUpdated => 'العنوان اتحدّث';

  @override
  String get noSavedAddresses => 'مفيش عناوين محفوظة لسه';

  @override
  String get addressLine1 => 'العنوان السطر الأول';

  @override
  String get addressLine2 => 'العنوان السطر الثاني';

  @override
  String get city => 'المدينة';

  @override
  String get postalCode => 'الرمز البريدي';

  @override
  String get cashOnDelivery => 'الدفع عند الاستلام';

  @override
  String get cashOnDeliveryHint => 'يتم التحصيل عند التوصيل';

  @override
  String get totalIncludesDelivery => 'الإجمالي شامل التوصيل';

  @override
  String get creditCard => 'بطاقة ائتمان';

  @override
  String get digitalWallet => 'المحفظة الرقمية';

  @override
  String get selectPaymentMethod => 'اختر طريقة الدفع';

  @override
  String get apply => 'تطبيق';

  @override
  String get orderDetails => 'تفاصيل الطلب';

  @override
  String get orderTimeline => 'تسلسل الطلب';

  @override
  String itemCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count منتج',
      many: '$count منتجًا',
      few: '$count منتجات',
      two: 'منتجان',
      one: 'منتج واحد',
      zero: 'لا منتجات',
    );
    return '$_temp0';
  }

  @override
  String get itemCountOther => 'منتجات';

  @override
  String get egp => 'ج.م';

  @override
  String get provTabCashier => 'الكاشير';

  @override
  String get provTabMenu => 'المنيو';

  @override
  String get provManageMenu => 'إدارة المنيو';

  @override
  String get provTabItems => 'الأصناف';

  @override
  String get provManageItems => 'إدارة الأصناف';

  @override
  String get provTabTableBookings => 'حجز الطاولات';

  @override
  String get provTabJobs => 'الطلبات';

  @override
  String get provServiceRequests => 'طلبات الخدمة';

  @override
  String get provTabLessonRequests => 'طلبات الدروس';

  @override
  String get provTabAppointments => 'المواعيد';

  @override
  String get provTabMyServices => 'خدماتي';

  @override
  String get provTabMyLessons => 'دروسي';

  @override
  String get provMyServicesPrices => 'خدماتي وأسعارها';

  @override
  String get provMyLessonsPrices => 'دروسي وأسعارها';

  @override
  String get provPricesAdminManaged =>
      'الأسعار بتتحدد من الإدارة. لو محتاج تعديل كلم الدعم.';

  @override
  String get provEmptyServices => 'لسه مفيش خدمات متسجلة على حسابك';

  @override
  String get provEmptyLessons => 'لسه مفيش دروس متسجلة على حسابك';

  @override
  String get provHourlyRate => 'سعر الساعة';

  @override
  String get provFixedPrice => 'السعر الثابت';

  @override
  String get provPriceNotSet => 'السعر لسه ما اتحددش من الإدارة';

  @override
  String get searchRestaurants => 'ابحث عن مطاعم...';

  @override
  String get searchProducts => 'ابحث عن منتجات...';

  @override
  String get filters => 'الفلاتر';

  @override
  String get openNow => 'مفتوح الآن';

  @override
  String get priceRange => 'نطاق السعر';

  @override
  String get freeDelivery => 'توصيل مجاني';

  @override
  String get minOrder => 'الحد الأدنى';

  @override
  String addMoreToReachMinOrder(String amount, String currency) {
    return 'أضف $amount $currency إضافية للوصول إلى الحد الأدنى للطلب';
  }

  @override
  String get highestRated => 'الأعلى تقييماً';

  @override
  String get discount => 'الخصم';

  @override
  String get enterCouponCode => 'أدخل كود الخصم';

  @override
  String get resolved => 'اتحلّت';

  @override
  String get pending => 'قيد الانتظار';

  @override
  String get confirmed => 'اتأكد';

  @override
  String get pickedUp => 'اتستلم';

  @override
  String get inTransit => 'في الطريق';

  @override
  String get onboardingTitle6 => 'تسوّق أونلاين';

  @override
  String get onboardingDesc6 =>
      'من البقالة للإلكترونيات، والموضة للأثاث — تسوّق من مئات المتاجر واستلم بسرعة.';

  @override
  String get loginWithGoogle => 'المتابعة بحساب Google';

  @override
  String get loginWithApple => 'المتابعة بحساب Apple';

  @override
  String get loginWithFacebook => 'المتابعة بحساب Facebook';

  @override
  String get loginWithPhone => 'المتابعة برقم الهاتف';

  @override
  String get orContinueWith => 'أو تابع عبر';

  @override
  String get agreementPrefix => 'بالمتابعة، أنت توافق على ';

  @override
  String get termsOfService => 'شروط الخدمة';

  @override
  String get and => ' و';

  @override
  String get privacyPolicy => 'سياسة الخصوصية';

  @override
  String get superAppTagline => 'تطبيقك اليومي الشامل';

  @override
  String get allServicesInOneApp => 'كل الخدمات في تطبيق واحد';

  @override
  String get fastDelivery => 'توصيل سريع';

  @override
  String get fastDeliveryDesc => 'استلم طلبك في دقائق';

  @override
  String get trustedMerchants => 'متاجر موثوقة';

  @override
  String get trustedMerchantsDesc => 'فقط متاجر موثّقة وبتقييم عالي';

  @override
  String get liveTracking => 'تتبع مباشر';

  @override
  String get liveTrackingDesc => 'تتبع طلباتك لحظة بلحظة';

  @override
  String get guestMode => 'وضع الزائر';

  @override
  String get guestModeHint =>
      'سجّل الدخول للوصول إلى طلباتك ومفضلتك وملفك الشخصي.';

  @override
  String get noResults => 'مفيش نتائج';

  @override
  String get errorLoading => 'حصلت مشكلة. جرّب تاني.';

  @override
  String get nearbyEmptyHint => 'مفيش محلات قريبة. وسّع البحث شوية.';

  @override
  String get nearbyServiceEmptyHint =>
      'مفيش مزودي خدمات قريبين. وسّع البحث شوية.';

  @override
  String homeDistanceKm(String km) {
    return '$km كم';
  }

  @override
  String homeDistanceMeters(String m) {
    return '$m م';
  }

  @override
  String get homeNearbyWidened =>
      'مفيش أماكن كتير قريبة منك، فدي أقرب الأماكن.';

  @override
  String get checkYourEmail => 'تحقق من بريدك الإلكتروني';

  @override
  String emailConfirmationSent(Object email) {
    return 'بعتنالك رابط تأكيد على $email. بص على الإنبوكس واضغط على الرابط عشان تفعّل حسابك.';
  }

  @override
  String get goToLogin => 'الذهاب لتسجيل الدخول';

  @override
  String get admin => 'مدير';

  @override
  String get discover => 'اكتشف';

  @override
  String get searchMerchantsProducts => 'ابحث عن متاجر ومنتجات...';

  @override
  String get all => 'الكل';

  @override
  String get featured => 'مميزة';

  @override
  String get allMerchants => 'كل المتاجر';

  @override
  String get noMerchantsFound => 'مفيش محلات';

  @override
  String get open => 'مفتوح';

  @override
  String get closed => 'مغلق';

  @override
  String get markAllRead => 'تعيين الكل كمقروء';

  @override
  String get noNotifications => 'مفيش إشعارات';

  @override
  String get noNotificationsMessage =>
      'لا شيء جديد! ستظهر الإشعارات الجديدة هنا.';

  @override
  String get totalUsers => 'إجمالي المستخدمين';

  @override
  String get totalMerchants => 'المتاجر';

  @override
  String get totalOrders => 'إجمالي الطلبات';

  @override
  String get revenue => 'الإيرادات';

  @override
  String get activeDrivers => 'السائقون النشطون';

  @override
  String get recentActivity => 'النشاط الأخير';

  @override
  String get noDataAvailable => 'مفيش بيانات';

  @override
  String get noRecentActivity => 'مفيش نشاط حديث';

  @override
  String get errorLoadingMetrics => 'خطأ في تحميل الإحصائيات';

  @override
  String get errorLoadingActivity => 'خطأ في تحميل النشاط';

  @override
  String get userManagement => 'إدارة المستخدمين';

  @override
  String get searchUsers => 'ابحث عن مستخدمين...';

  @override
  String get addUser => 'إضافة مستخدم مشرف';

  @override
  String get noUsersFound => 'مفيش مستخدمين';

  @override
  String get activate => 'تفعيل';

  @override
  String get suspend => 'إيقاف';

  @override
  String get role => 'الدور';

  @override
  String get create => 'إنشاء';

  @override
  String get orderManagement => 'إدارة الطلبات';

  @override
  String get searchOrders => 'ابحث عن طلبات...';

  @override
  String get filterOrders => 'تصفية الطلبات';

  @override
  String get noOrdersFound => 'مفيش طلبات';

  @override
  String get noOrdersFoundHint => 'ستظهر الطلبات الجديدة هنا';

  @override
  String get markInTransit => 'بدء التوصيل';

  @override
  String get markDelivered => 'تأكيد التوصيل';

  @override
  String get cancelOrder => 'إلغاء الطلب';

  @override
  String get merchantManagement => 'إدارة المتاجر';

  @override
  String get searchMerchantsAdmin => 'ابحث عن متاجر...';

  @override
  String get noMerchantsAdmin => 'مفيش محلات';

  @override
  String get filter => 'تصفية';

  @override
  String get verify => 'توثيق';

  @override
  String get setPending => 'تعيين كـمعلق';

  @override
  String get platformSettings => 'إعدادات المنصة';

  @override
  String get generalSettings => 'الإعدادات العامة';

  @override
  String get supportEmail => 'بريد الدعم الفني';

  @override
  String get maxDriversPerZone => 'الحد الأقصى للسائقين لكل منطقة';

  @override
  String get defaultDeliveryRadiusKm =>
      'الحد الأقصى الافتراضي لنطاق التوصيل (كم)';

  @override
  String get maintenanceMode => 'وضع الصيانة';

  @override
  String get maintenanceModeDesc => 'تعطيل التطبيق مؤقتاً';

  @override
  String get saveSettings => 'حفظ الإعدادات';

  @override
  String get settingsSaved => 'الإعدادات اتحفظت';

  @override
  String get settingsFailed => 'فشل في حفظ الإعدادات';

  @override
  String get account => 'الحساب';

  @override
  String get privacySecurity => 'الخصوصية والأمان';

  @override
  String get helpCenter => 'مركز المساعدة';

  @override
  String get about => 'حول التطبيق';

  @override
  String get version => 'الإصدار 1.0.0';

  @override
  String get legal => 'القانونية';

  @override
  String get verified => 'موثق';

  @override
  String get riyadhSaudiArabia => 'الرياض، المملكة العربية السعودية';

  @override
  String get searchingForLocation => 'بندوّر على الموقع…';

  @override
  String get locationUnavailable => 'الموقع مش متاح';

  @override
  String get dineIn => 'صالة الطعام';

  @override
  String get takeaway => 'طلبات خارجية';

  @override
  String get reserveATable => 'احجز طاولة';

  @override
  String get noBranches => 'مفيش فروع متاحة';

  @override
  String get primaryBranch => 'الفرع الرئيسي';

  @override
  String get distanceAway => 'بعيد';

  @override
  String get km => 'كم';

  @override
  String get prepTime => 'وقت التحضير';

  @override
  String avgPrepTime(Object minutes) {
    return 'متوسط $minutes دقيقة';
  }

  @override
  String opensAt(Object time) {
    return 'يفتح الساعة $time';
  }

  @override
  String closesAt(Object time) {
    return 'يغلق الساعة $time';
  }

  @override
  String get closedToday => 'مغلق اليوم';

  @override
  String get openToday => 'مفتوح اليوم';

  @override
  String get selectDate => 'اختر التاريخ';

  @override
  String get selectTime => 'اختر الوقت';

  @override
  String get partySize => 'عدد الأشخاص';

  @override
  String get guests => 'ضيوف';

  @override
  String get availableSlots => 'الأوقات المتاحة';

  @override
  String get noSlotsAvailable => 'مفيش أوقات متاحة لهذا التاريخ';

  @override
  String get confirmReservation => 'تأكيد الحجز';

  @override
  String get reservationConfirmed => 'الحجز اتأكد!';

  @override
  String get reservationPending => 'الحجز قيد الانتظار';

  @override
  String get reservationCancelled => 'الحجز اتلغى';

  @override
  String get cancelReservation => 'إلغاء الحجز';

  @override
  String get modifyReservation => 'تعديل الحجز';

  @override
  String get specialRequests => 'طلبات خاصة';

  @override
  String get specialRequestsHint =>
      'عندك احتياجات غذائية أو تفضيلات في القعدة؟';

  @override
  String get duration => 'المدة';

  @override
  String minutesValue(Object value) {
    return '$value دقيقة';
  }

  @override
  String get myReservations => 'حجوزاتي';

  @override
  String get noReservations => 'مفيش حجوزات لسه';

  @override
  String get noReservationsMessage => 'احجز طاولة في مطعمك المفضل.';

  @override
  String get upcomingReservations => 'القادمة';

  @override
  String get pastReservations => 'السابقة';

  @override
  String get activeOffers => 'العروض النشطة';

  @override
  String get noOffersAvailable => 'مفيش عروض متاحة';

  @override
  String validUntil(Object date) {
    return 'صالح حتى $date';
  }

  @override
  String minOrderRequired(Object amount, Object currency) {
    return 'الحد الأدنى للطلب $amount $currency';
  }

  @override
  String get useOffer => 'استخدم العرض';

  @override
  String get offerExpired => 'انتهى العرض';

  @override
  String get automaticOffers => 'عروض تلقائية';

  @override
  String percentageOff(Object value) {
    return 'خصم $value%';
  }

  @override
  String fixedOff(Object amount, Object currency) {
    return 'خصم $amount $currency';
  }

  @override
  String get deliveryZones => 'مناطق التوصيل';

  @override
  String get deliveryAvailableFeeAtCheckout =>
      'التوصيل متاح للمحل ده — أجرة التوصيل ووقته بيظهروا وقت تأكيد الطلب';

  @override
  String get deliversTo => 'يوصل إلى';

  @override
  String zoneDeliveryFee(Object currency, Object fee) {
    return 'التوصيل: $fee $currency';
  }

  @override
  String zoneMinOrder(Object amount, Object currency) {
    return 'الحد الأدنى: $amount $currency';
  }

  @override
  String estimatedDeliveryTime(Object minutes) {
    return '≈$minutes دقيقة';
  }

  @override
  String get chooseOptions => 'اختر الخيارات';

  @override
  String get requiredOption => 'مطلوب';

  @override
  String get optionalOption => 'اختياري';

  @override
  String get selectOne => 'اختر واحداً';

  @override
  String selectUpTo(Object count) {
    return 'اختر حتى $count';
  }

  @override
  String additionalCost(Object amount, Object currency) {
    return '+$amount $currency';
  }

  @override
  String get searchMenu => 'ابحث في القائمة...';

  @override
  String get noProductsInCategory => 'مفيش منتجات في التصنيف ده';

  @override
  String get popularItems => 'الأكثر طلباً';

  @override
  String get mostRequested => 'الأكثر طلباً';

  @override
  String get allCategories => 'الكل';

  @override
  String get outOfStock => 'نفذ من المخزون';

  @override
  String get inStock => 'متوفر';

  @override
  String get writeReview => 'اكتب تقييم';

  @override
  String get ratingBreakdown => 'توزيع التقييمات';

  @override
  String ratingBreakdownIncludesProducts(Object count) {
    return 'يشمل تقييمات المطعم والمنتجات ($count)';
  }

  @override
  String basedOnReviews(Object count) {
    return 'على أساس تقييمات العملاء ($count)';
  }

  @override
  String get noReviewsYet => 'مفيش تقييمات لسه';

  @override
  String get noComment => 'بدون تعليق';

  @override
  String get beTheFirst => 'كن أول من يقيّم!';

  @override
  String get yourRating => 'تقييمك';

  @override
  String get yourReview => 'تعليقك';

  @override
  String get submitReview => 'إرسال التقييم';

  @override
  String get reviewAlreadySubmitted => 'إنت قيّمت الطلب ده قبل كده.';

  @override
  String get reviewSubmitted => 'التقييم اتبعت. شكراً!';

  @override
  String get reviewNeedsDeliveredOrder =>
      'تقدر تقيّم المتجر بعد ما يوصلك أول طلب منه.';

  @override
  String get reviewAlreadyRatedStore => 'إنت قيّمت المتجر ده قبل كده.';

  @override
  String get serviceReviewNeedsCompletedBooking =>
      'تقدر تقيّم الخدمة بعد ما يكتمل أول حجز ليك.';

  @override
  String get selectBranchFirst => 'اختار الفرع الأول';

  @override
  String get today => 'اليوم';

  @override
  String get tomorrow => 'غداً';

  @override
  String get fullMenu => 'القائمة الكاملة';

  @override
  String get viewFullMenu => 'عرض القائمة الكاملة';

  @override
  String get allOffers => 'كل العروض';

  @override
  String get allReviews => 'كل التقييمات';

  @override
  String get contactInfo => 'معلومات الاتصال';

  @override
  String get directions => 'الاتجاهات';

  @override
  String get shareRestaurant => 'مشاركة المطعم';

  @override
  String get reportRestaurant => 'إبلاغ';

  @override
  String get merchantDashboard => 'لوحة التحكم';

  @override
  String get overview => 'نظرة عامة';

  @override
  String get days => 'أيام';

  @override
  String get analytics => 'التحليلات';

  @override
  String get quickActions => 'إجراءات سريعة';

  @override
  String get todayOrders => 'طلبات اليوم';

  @override
  String get viewOrders => 'عرض الطلبات';

  @override
  String get manageProducts => 'إدارة المنتجات';

  @override
  String get createOffer => 'إنشاء عرض';

  @override
  String get manageOffers => 'إدارة العروض';

  @override
  String get yourOffers => 'عروضك';

  @override
  String get addOffer => 'إضافة عرض';

  @override
  String get editOffer => 'تعديل العرض';

  @override
  String get deleteOffer => 'حذف العرض';

  @override
  String get offerTitle => 'عنوان العرض';

  @override
  String get enterOfferTitle => 'أدخل عنوان العرض';

  @override
  String get offerDescription => 'الوصف (اختياري)';

  @override
  String get enterOfferDescription => 'أدخل وصف العرض';

  @override
  String get discountType => 'نوع الخصم';

  @override
  String get percentage => 'نسبة مئوية';

  @override
  String get fixedAmount => 'مبلغ ثابت';

  @override
  String get discountValue => 'قيمة الخصم';

  @override
  String get enterDiscountValue => 'أدخل قيمة الخصم';

  @override
  String get minimumOrder => 'أقل طلب';

  @override
  String get enterMinimumOrder => 'أدخل الحد الأدنى لمبلغ الطلب';

  @override
  String get maximumDiscount => 'الحد الأقصى للخصم (اختياري)';

  @override
  String get enterMaximumDiscount => 'أدخل الحد الأقصى للخصم';

  @override
  String get startDate => 'تاريخ البداية';

  @override
  String get endDate => 'تاريخ النهاية';

  @override
  String get activateOffer => 'تفعيل العرض';

  @override
  String get deactivateOffer => 'إلغاء تفعيل العرض';

  @override
  String get confirmDeleteOffer => 'متأكد إنك تحذف العرض ده؟';

  @override
  String get offerCreated => 'العرض اتعمل';

  @override
  String get offerUpdated => 'العرض اتحدّث';

  @override
  String get offerDeleted => 'العرض اتحذف';

  @override
  String get noOffersYet => 'مفيش عروض لسه';

  @override
  String get noOffersMessage => 'أنشئ عرضك الأول لجذب العملاء';

  @override
  String get searchOffers => 'بحث في العروض...';

  @override
  String get orders => 'الطلبات';

  @override
  String get accepted => 'مقبول';

  @override
  String get customer => 'العميل';

  @override
  String get accept => 'قبول';

  @override
  String get reject => 'رفض';

  @override
  String get startPreparing => 'بدء التحضير';

  @override
  String get markReady => 'تعيين كجاهز';

  @override
  String get editProduct => 'تعديل المنتج';

  @override
  String get addProduct => 'إضافة منتج';

  @override
  String get productPrice => 'السعر';

  @override
  String get comparePrice => 'السعر القديم (قبل الخصم)';

  @override
  String get productDescription => 'الوصف';

  @override
  String get productCategory => 'الفئة';

  @override
  String get productStock => 'الكمية المتاحة';

  @override
  String get productAvailable => 'متاح للعملاء';

  @override
  String get productImageUrl => 'رابط الصورة (اختياري)';

  @override
  String get saveProduct => 'حفظ المنتج';

  @override
  String get productSaved => 'المنتج اتحفظ';

  @override
  String get productSaveFailed => 'مقدرناش نحفظ. جرّب تاني';

  @override
  String get saveChanges => 'حفظ التغييرات';

  @override
  String get invalidImageUrl => 'رابط الصورة غير صالح';

  @override
  String get addProductImage => 'إضافة صورة المنتج';

  @override
  String get productName => 'اسم المنتج';

  @override
  String get enterProductName => 'أدخل اسم المنتج';

  @override
  String get fieldRequired => 'الحقل ده مطلوب';

  @override
  String get description => 'الوصف';

  @override
  String get enterDescription => 'أدخل الوصف';

  @override
  String get price => 'السعر';

  @override
  String get invalidPrice => 'اكتب سعر صحيح';

  @override
  String get category => 'القسم';

  @override
  String get enterCategory => 'أدخل القسم';

  @override
  String get imageUrl => 'رابط الصورة';

  @override
  String get available => 'متاح';

  @override
  String get unavailable => 'مش متاح';

  @override
  String get productAvailableHint => 'تفعيل توفر المنتج';

  @override
  String get featuredProductHint => 'اعرض المنتج ده في الصفحة الرئيسية';

  @override
  String get productUpdated => 'المنتج اتحدّث';

  @override
  String get productCreated => 'المنتج اتعمل';

  @override
  String get noProductsFound => 'مفيش منتجات';

  @override
  String get noResultsFound => 'مفيش نتائج';

  @override
  String get deleteProduct => 'حذف المنتج';

  @override
  String get areYouSureYouWantToDelete => 'هل أنت متأكد أنك تريد حذف';

  @override
  String get areYouSureYouWantToLogout => 'هل أنت متأكد أنك تريد تسجيل الخروج؟';

  @override
  String get productDeleted => 'المنتج اتحذف';

  @override
  String get reservationDetails => 'تفاصيل الحجز';

  @override
  String partyOf(Object count) {
    return 'طاقم $count أشخاص';
  }

  @override
  String atTime(Object time) {
    return 'الساعة $time';
  }

  @override
  String onDate(Object date) {
    return 'بتاريخ $date';
  }

  @override
  String table(Object number) {
    return 'طاولة $number';
  }

  @override
  String get seatInfo => 'معلومات الجلوس';

  @override
  String get noItems => 'مفيش منتجات';

  @override
  String get addItem => 'اضف صنف';

  @override
  String get removeItem => 'حذف';

  @override
  String maxQuantity(Object quantity) {
    return 'الحد الأقصى $quantity';
  }

  @override
  String minQuantity(Object quantity) {
    return 'الحد الأدنى $quantity';
  }

  @override
  String get monday => 'الإثنين';

  @override
  String get tuesday => 'الثلاثاء';

  @override
  String get wednesday => 'الأربعاء';

  @override
  String get thursday => 'الخميس';

  @override
  String get friday => 'الجمعة';

  @override
  String get saturday => 'السبت';

  @override
  String get sunday => 'الأحد';

  @override
  String get tryDifferentDate => 'جرّب تاريخاً أو عدد أشخاص مختلفاً.';

  @override
  String get perGuest => 'للشخص';

  @override
  String get myFavorites => 'المفضلة عندي';

  @override
  String get favoriteMerchants => 'المتاجر';

  @override
  String get favoriteProviders => 'الخدمات';

  @override
  String get favoriteProducts => 'المنتجات';

  @override
  String get noFavorites => 'مفيش مفضلة لسه';

  @override
  String get noFavoritesMessage =>
      'اضغط على أيقونة القلب على أي متجر أو منتج وحفظه هنا.';

  @override
  String get noFavoriteProvidersMessage =>
      'اضغط على أيقونة القلب على أي مزود خدمة واحفظه هنا.';

  @override
  String get noFavoriteMerchantsMessage =>
      'اضغط على أيقونة القلب على أي متجر واحفظه هنا.';

  @override
  String get noFavoriteProductsMessage =>
      'اضغط على أيقونة القلب على أي منتج واحفظه هنا.';

  @override
  String get addedToFavorites => 'تمت الإضافة للمفضلة';

  @override
  String get removedFromFavorites => 'تمت الإزالة من المفضلة';

  @override
  String get favoritesTab => 'المفضلة';

  @override
  String get noGalleryImages => 'مفيش صور في المعرض لسه.';

  @override
  String get addOns => 'إضافات';

  @override
  String get orderCompletedTitle => 'طلبك راح!';

  @override
  String get orderCompletedMessage => 'طلبك راح. تقدر تتابعه لحظة بلحظة.';

  @override
  String estimatedArrivalTime(Object minutes) {
    return 'الوصول المتوقع: $minutes دقيقة';
  }

  @override
  String get glassCardLabel => 'بطاقة زجاجية';

  @override
  String get skeletonLoading => 'بنجهّز…';

  @override
  String get menuCategories => 'الأقسام';

  @override
  String get popularFirst => 'الأكثر شعبية أولاً';

  @override
  String get priceLowToHigh => 'السعر: من الأقل إلى الأعلى';

  @override
  String get priceHighToLow => 'السعر: من الأعلى إلى الأقل';

  @override
  String get filterByCategory => 'تصفية حسب القسم';

  @override
  String itemAddedToCartSuccess(Object name) {
    return 'تمت إضافة $name للسلة';
  }

  @override
  String get viewFullMenuHint => 'تصفح القائمة الكاملة';

  @override
  String get restaurantGallery => 'معرض المطعم';

  @override
  String get shareThisRestaurant => 'شارك المطعم ده مع أصحابك';

  @override
  String get reportIssue => 'الإبلاغ عن مشكلة';

  @override
  String get callRestaurant => 'اتصل بالمطعم';

  @override
  String get wallet => 'المحفظة';

  @override
  String get availableBalance => 'الرصيد المتاح';

  @override
  String get topUp => 'شحن الرصيد';

  @override
  String get transactions => 'المعاملات';

  @override
  String get recentTransactions => 'المعاملات الأخيرة';

  @override
  String get noTransactions => 'مفيش معاملات لسه';

  @override
  String get topUpToGetStarted => 'اشحن محفظتك للبدء';

  @override
  String get walletNoActivity => 'محفظتك لسه مفيهاش حركة.';

  @override
  String get selectAmount => 'اختر المبلغ';

  @override
  String get bankTransfer => 'تحويل بنكي';

  @override
  String get confirmTopUp => 'تأكيد الشحن';

  @override
  String get loginToViewWallet => 'سجل الدخول لعرض محفظتك';

  @override
  String get loginToViewFavorites => 'سجل الدخول لعرض مفضلتك';

  @override
  String get loginToViewReservations => 'سجل الدخول لعرض حجوزاتك';

  @override
  String get loginToViewServiceBookings => 'سجل الدخول لعرض حجوزات الخدمات';

  @override
  String get loginToViewOrders => 'سجل الدخول لعرض طلباتك';

  @override
  String get loginToViewAddresses => 'سجل الدخول لعرض عناوينك المحفوظة';

  @override
  String get driverDashboard => 'لوحة التحكم';

  @override
  String get deliveryAccess => 'صلاحياتك';

  @override
  String get deliveryAccessSubtitle => 'الملف التشغيلى للدليفرى';

  @override
  String get accessManagedInAdmin =>
      'إدارة الأدوار والصلاحيات تتم من دلوقتى Admin.';

  @override
  String get ownerFullControl => 'مالك - تحكم تشغيلى كامل للدليفرى.';

  @override
  String get accessRole => 'الدور الحالى';

  @override
  String get accessStatus => 'الحالة';

  @override
  String get accessUnavailable => 'تفاصيل الصلاحيات مش متاحة دلوقتي.';

  @override
  String get online => 'متصل';

  @override
  String get offline => 'غير متصل';

  @override
  String get totalDeliveries => 'إجمالي التوصيلات';

  @override
  String get earnings => 'الأرباح';

  @override
  String get vehicleInfo => 'معلومات المركبة';

  @override
  String get availableDeliveries => 'التوصيلات المتاحة';

  @override
  String get todayRevenue => 'إيرادات اليوم';

  @override
  String get pendingOrders => 'الطلبات المعلقة';

  @override
  String get inProgress => 'شغّال دلوقتي';

  @override
  String fieldRequiredWithName(Object field) {
    return '$field مطلوب';
  }

  @override
  String get emailRequired => 'البريد الإلكتروني مطلوب';

  @override
  String get emailInvalid => 'أدخل عنوان بريد إلكتروني صحيح';

  @override
  String get phoneRequired => 'رقم الهاتف مطلوب';

  @override
  String get phoneInvalid => 'أدخل رقم هاتف صحيح';

  @override
  String get passwordRequired => 'كلمة المرور مطلوبة';

  @override
  String get passwordTooShort => 'كلمة السر لازم 8 حروف على الأقل';

  @override
  String fieldMustBeAtLeast(Object field, Object min) {
    return 'يجب أن يكون $field $min أحرف على الأقل';
  }

  @override
  String fieldMustBeAtMost(Object field, Object max) {
    return 'يجب ألا يتجاوز $field $max حرف';
  }

  @override
  String get passwordsDoNotMatch => 'كلمتا المرور غير متطابقتين';

  @override
  String get security => 'الأمان';

  @override
  String get privacy => 'الخصوصية';

  @override
  String get changePassword => 'تغيير كلمة المرور';

  @override
  String get loginActivity => 'نشاط تسجيل الدخول';

  @override
  String get dataPrivacy => 'البيانات والخصوصية';

  @override
  String get locationSharing => 'مشاركة الموقع';

  @override
  String get notificationPreferences => 'تفضيلات الإشعارات';

  @override
  String get sharePhoneWithCaptain => 'شارك رقمي مع الكابتن';

  @override
  String get sharePhoneWithCaptainSubtitle =>
      'مقفول في الأساس. لو فتحته، رقمك يظهر للكابتن والمتجر أثناء توصيل الطلب.';

  @override
  String get phoneShareTitle => 'نشارك رقمك مع الكابتن؟';

  @override
  String get phoneShareBody =>
      'الكابتن يقدر يتصل بك لو ما لقى العنوان. نشاركه للطلب ده بس.';

  @override
  String get phoneShareAction => 'شارك رقمي';

  @override
  String get phoneShareNotNow => 'مش دلوقتي';

  @override
  String get phoneShareDone => 'تمت مشاركة رقمك مع الكابتن للطلب ده.';

  @override
  String get captainSharePhoneSetting => 'شارك رقمي مع العميل';

  @override
  String get captainSharePhoneSettingSubtitle =>
      'مقفول في الأساس. لو فتحته، رقمك يظهر للعميل أثناء التوصيل.';

  @override
  String get captainPhoneShareTitle => 'نشارك رقمك مع العميل؟';

  @override
  String get captainPhoneShareBody =>
      'العميل يقدر يتصل بيك لو ملقاش مكان الاستلام. بنشاركه للطلب ده بس.';

  @override
  String get captainPhoneShareDone => 'رقمك اتشارك مع العميل للطلب ده.';

  @override
  String get currentLocation => 'الموقع الحالي';

  @override
  String get whereTo => 'إلى أين؟';

  @override
  String get work => 'العمل';

  @override
  String get economy => 'اقتصادي';

  @override
  String get comfort => 'مريح';

  @override
  String get premium => 'فاخر';

  @override
  String get rateDriverPrompt => 'كيف كان السائق؟';

  @override
  String get addFeedback => 'أضف ملاحظاتك...';

  @override
  String get submitRating => 'إرسال التقييم';

  @override
  String get pickup => 'نقطة الانطلاق';

  @override
  String get dropoff => 'الوجهة';

  @override
  String get distance => 'المسافة';

  @override
  String get time => 'الوقت';

  @override
  String get type => 'النوع';

  @override
  String get close => 'إغلاق';

  @override
  String get driverArriving => 'الكابتن يقترب';

  @override
  String get arrived => 'وصلنا';

  @override
  String get driverEnRoute => 'الكابتن في طريقه إليك';

  @override
  String get cancelReasonWrongAddress => 'العنوان كان غلط';

  @override
  String get cancelReasonChangedMind => 'غيرت رأيي';

  @override
  String get cancelReasonDriverDelay => 'الكابتن يستغرق وقتاً طويلاً';

  @override
  String get cancelReasonOther => 'سبب آخر';

  @override
  String get cheapest => 'الأرخص سعراً';

  @override
  String get medium => 'سيارة متوسطة الحجم';

  @override
  String get luxury => 'سيارة فاخرة';

  @override
  String get enterDestination => 'أدخل عنوان وجهتك';

  @override
  String get savedPlace => 'مكان محفوظ';

  @override
  String get setDestination => 'تحديد الوجهة';

  @override
  String get destination => 'الوجهة';

  @override
  String get matched => 'لقينا كابتن';

  @override
  String get pleaseLogIn => 'سجّل دخول';

  @override
  String errorWithMessage(Object message) {
    return 'خطأ: $message';
  }

  @override
  String get becomeADriver => 'كن سائقاً';

  @override
  String get joinFleetSubtitle => 'انضم إلى أسطولنا وابدأ في الكسب';

  @override
  String get registerNow => 'سجّل الآن';

  @override
  String get notSet => 'غير محدد';

  @override
  String get clear => 'مسح';

  @override
  String get dateOfBirth => 'تاريخ الميلاد';

  @override
  String get dateOfBirthPrivacy =>
      'تاريخ ميلادك خاص. يُستخدم فقط لمنح مكافآت عيد الميلاد ولا يُعرض أبداً للمستخدمين الآخرين.';

  @override
  String get verificationRejectedTitle => 'التوثيق اترفض';

  @override
  String get verificationRejectedMessage =>
      'مستندات تسجيلك اترفضت. كلم الدعم نساعدك، أو جرّب تسجّل تاني.';

  @override
  String verificationRejectionReason(Object reason) {
    return 'السبب: $reason';
  }

  @override
  String get verificationRejectReasonTitle => 'سبب الرفض';

  @override
  String get verificationRejectReasonHint => 'مطلوب. السبب ده هيظهر للعضو.';

  @override
  String get reapplyVerification => 'إعادة التقديم';

  @override
  String get reapplyVerificationConfirmation => 'إعادة التقديم بمستندات جديدة؟';

  @override
  String get reapplyVerificationSuccess => 'تمت إعادة إرسال التحقق للمراجعة';

  @override
  String get verificationReapplyFailed =>
      'مقدرناش نبعت التوثيق تاني. جرّب تاني.';

  @override
  String get noDeliveriesAvailable => 'مفيش طلبات توصيل متاحة';

  @override
  String get enterValidAmount => 'أدخل مبلغًا صالحًا أكبر من صفر';

  @override
  String get topUpSuccessful => 'اتشحن';

  @override
  String topUpFailed(Object error) {
    return 'فشل الشحن: $error';
  }

  @override
  String get applePay => 'Apple Pay';

  @override
  String get noTrackingData => 'مفيش بيانات تتبع';

  @override
  String get trackingUpdatesHint => 'ستظهر تحديثات التتبع هنا.';

  @override
  String get user => 'مستخدم';

  @override
  String get justNow => 'الآن';

  @override
  String get currencySymbol => 'ج.م';

  @override
  String amountWithCurrency(Object amount, Object currency) {
    return '$amount $currency';
  }

  @override
  String get goOnline => 'الاتصال بالخدمة';

  @override
  String get goOffline => 'قطع الاتصال';

  @override
  String get youAreOnline => 'أنت متصل الآن';

  @override
  String get youAreOffline => 'أنت غير متصل';

  @override
  String get arrivedAtPickup => 'وصلت إلى نقطة الالتقاء';

  @override
  String get waitingForPassenger => 'بانتظار العميل';

  @override
  String get enterPickupOtp => 'أدخل رمز الالتقاء';

  @override
  String get otpVerification => 'رمز التحقق';

  @override
  String get invalidOtp => 'رمز غير صحيح';

  @override
  String get todayEarnings => 'اليوم';

  @override
  String get weeklyEarnings => 'الأسبوع ده';

  @override
  String get monthlyEarnings => 'الشهر ده';

  @override
  String get withdraw => 'سحب';

  @override
  String get withdrawRequest => 'طلب سحب';

  @override
  String get bonuses => 'المكافآت';

  @override
  String get driverDocuments => 'المستندات';

  @override
  String get drivingLicense => 'رخصة القيادة';

  @override
  String get vehicleRegistration => 'استمارة المركبة';

  @override
  String get identityDocument => 'إثبات الهوية';

  @override
  String get uploadDocument => 'رفع مستند';

  @override
  String get verificationPending => 'قيد المراجعة';

  @override
  String get rejected => 'مرفوض';

  @override
  String get deliveryHub => 'طلبات التوصيل';

  @override
  String get vehicleManagement => 'إدارة المركبة';

  @override
  String get addVehicle => 'إضافة مركبة';

  @override
  String get vehicleModel => 'طراز المركبة';

  @override
  String get vehiclePlateLabel => 'رقم اللوحة';

  @override
  String get vehicleColorLabel => 'اللون';

  @override
  String get searchingForDriver => 'بندوّر على كابتن قريب…';

  @override
  String get driverOnTheWay => 'الكابتن في الطريق إليك';

  @override
  String get driverArrived => 'وصل الكابتن';

  @override
  String get distanceLabel => 'المسافة';

  @override
  String get minutesShort => 'دقيقة';

  @override
  String get kmShort => 'كم';

  @override
  String get savedPlaces => 'الأماكن المحفوظة';

  @override
  String get addHome => 'إضافة المنزل';

  @override
  String get addWork => 'إضافة العمل';

  @override
  String get homeAddress => 'المنزل';

  @override
  String get workAddress => 'العمل';

  @override
  String get favoritePlaces => 'الأماكن المفضلة';

  @override
  String get searchDestination => 'إلى أين؟';

  @override
  String get confirmPickup => 'تأكيد نقطة الالتقاء';

  @override
  String get promoCode => 'رمز الخصم';

  @override
  String get applyPromo => 'تطبيق';

  @override
  String get promoApplied => 'كود الخصم اتطبّق';

  @override
  String get promoInvalid => 'رمز خصم غير صحيح';

  @override
  String get copyCode => 'انسخ الكود';

  @override
  String get codeCopied => 'الكود اتنسخ';

  @override
  String get dataExported => 'بياناتك اتنسخت للحافظة';

  @override
  String get cash => 'نقداً';

  @override
  String get card => 'بطاقة';

  @override
  String get rateYourDriver => 'قيّم سائقك';

  @override
  String get complaint => 'شكوى';

  @override
  String get fileComplaint => 'تقديم شكوى';

  @override
  String get support => 'الدعم';

  @override
  String get favoriteDrivers => 'السائقون المفضلون';

  @override
  String daysAgo(Object count) {
    return 'منذ $count يوم';
  }

  @override
  String hoursAgo(Object count) {
    return 'منذ $count ساعة';
  }

  @override
  String minutesAgo(Object count) {
    return 'منذ $count دقيقة';
  }

  @override
  String get weekdayMon => 'الإثنين';

  @override
  String get weekdayTue => 'الثلاثاء';

  @override
  String get weekdayWed => 'الأربعاء';

  @override
  String get weekdayThu => 'الخميس';

  @override
  String get weekdayFri => 'الجمعة';

  @override
  String get weekdaySat => 'السبت';

  @override
  String get weekdaySun => 'الأحد';

  @override
  String get comingSoon => 'قريباً';

  @override
  String get builtWithLove => 'صُنع بحب من فريق دلوقتي';

  @override
  String get dataCreditsTitle => 'مصادر البيانات';

  @override
  String get dataCreditsBody =>
      'حدود وأسماء المناطق: OCHA COD-AB مصر (CC BY-IGO)\nأسماء الأماكن: GeoNames (CC BY 4.0) ومساهمو OpenStreetMap (ODbL)';

  @override
  String get pageNotFound => 'الصفحة غير موجودة';

  @override
  String get driverFound => 'لقينا كابتن!';

  @override
  String get noDriversFound =>
      'مفيش كباتن متاحين قريب منك. جرّب تاني بعد شوية.';

  @override
  String get pickupCode => 'رمز الركوب';

  @override
  String get shareCodeWithDriver => 'شارك الرمز ده مع الكابتن وقت الركوب';

  @override
  String get luggage => 'الأمتعة';

  @override
  String get choosePayment => 'طريقة الدفع';

  @override
  String get promoRemoved => 'تمت إزالة الكوبون';

  @override
  String get confirmDestination => 'تأكيد الوجهة';

  @override
  String get waitingForAcceptance => 'بنكلم الكباتن القريبين…';

  @override
  String driversNearby(Object count) {
    return '$count سائقون بالقرب منك';
  }

  @override
  String get yourDriver => 'سائقك';

  @override
  String get vehicleDetails => 'تفاصيل المركبة';

  @override
  String arrivesInMinutes(Object minutes) {
    return 'يصل خلال $minutes دقيقة';
  }

  @override
  String get loadingMap => 'بنحمّل الخريطة…';

  @override
  String seatsAndBags(Object bags, Object seats) {
    return '$seats مقاعد، $bags حقائب';
  }

  @override
  String seatsOnly(Object seats) {
    return '$seats مقاعد';
  }

  @override
  String get documents => 'المستندات';

  @override
  String get performance => 'الأداء';

  @override
  String get ratings => 'التقييمات';

  @override
  String get navigate => 'التنقل';

  @override
  String get arrive => 'وصلت';

  @override
  String get incomingRequest => 'طلب رحلة وارد';

  @override
  String get estimatedEarnings => 'الأرباح المتوقعة';

  @override
  String get acceptanceRate => 'معدل القبول';

  @override
  String get pendingWithdrawals => 'سحوبات معلقة';

  @override
  String get withdrawFunds => 'سحب الأموال';

  @override
  String get requestWithdrawal => 'طلب سحب';

  @override
  String get withdrawalRequested => 'السحب اتطلب';

  @override
  String get earningsCredited => 'تمت إضافة الأرباح';

  @override
  String get waitingForRides => 'بانتظار طلبات التوصيل';

  @override
  String get goOnlineToReceive => 'اتصل بالإنترنت لاستقبال طلبات الرحلات';

  @override
  String get arrivingAtPickup => 'التوجه إلى نقطة الالتقاء';

  @override
  String get enterOtpToStart => 'أدخل رمز العميل لبدء التوصيل';

  @override
  String get confirmArrival => 'لقد وصلت';

  @override
  String get away => 'بعيد';

  @override
  String get plateNumber => 'رقم اللوحة';

  @override
  String get vehicleMake => 'الصنع';

  @override
  String get phoneNumber => 'رقم الهاتف';

  @override
  String get seats => 'المقاعد';

  @override
  String get withdrawalMethod => 'طريقة السحب';

  @override
  String get minimumFareNotMet => 'الحد الأدنى للتوصيل غير مكتمل';

  @override
  String get amountExceedsBalance => 'المبلغ يتجاوز الرصيد';

  @override
  String get enterAmount => 'أدخل المبلغ';

  @override
  String get earningsHistory => 'سجل الأرباح';

  @override
  String get trip => 'رحلة';

  @override
  String get bonus => 'مكافأة';

  @override
  String get withdrawalType => 'سحب';

  @override
  String get adjustment => 'تسوية';

  @override
  String get driverBusy => 'عندك رحلة شغالة بالفعل';

  @override
  String get done => 'خلص';

  @override
  String get recentSearches => 'الأخيرة';

  @override
  String get favorites => 'المفضلة';

  @override
  String get airport => 'المطار';

  @override
  String get hospital => 'المستشفى';

  @override
  String get shopping => 'تسوق';

  @override
  String get more => 'المزيد';

  @override
  String get searchResults => 'النتائج';

  @override
  String get searchOnMap => 'تحديد على الخريطة';

  @override
  String get chooseOnMap => 'الاختيار على الخريطة';

  @override
  String get saveThisPlace => 'احفظ المكان ده';

  @override
  String get clearAll => 'مسح الكل';

  @override
  String get networkError => 'خطأ في الشبكة. تحقق من اتصالك.';

  @override
  String get replySent => 'الرد اتبعت';

  @override
  String get updatedSuccessfully => 'اتحدّث';

  @override
  String get tryAgain => 'جرّب تاني';

  @override
  String get addFavorite => 'إضافة للمفضلة';

  @override
  String get removeFavorite => 'إزالة';

  @override
  String get placeSaved => 'المكان اتحفظ';

  @override
  String get locationServicesOff => 'خدمات الموقع متوقفة';

  @override
  String get rateLimitReached => 'طلبات كتير. استنى لحظة';

  @override
  String get confirmLocation => 'تأكيد الموقع';

  @override
  String get setOnMap => 'تحديد على الخريطة';

  @override
  String get searchPlaceholderCity => 'ابحث عن مكان أو عنوان';

  @override
  String get onboardingCompleted => 'التسجيل خلص';

  @override
  String get onboardingTitle => 'تسجيل التوصيل';

  @override
  String get personalInfo => 'المعلومات الشخصية';

  @override
  String get nationalId => 'رقم الهوية الوطنية';

  @override
  String get profilePhoto => 'صورة الملف الشخصي';

  @override
  String get uploadPhoto => 'رفع الصورة';

  @override
  String get uploadDrivingLicense => 'رفع رخصة القيادة';

  @override
  String get uploadVehicleRegistration => 'رفع سجل المركبة';

  @override
  String get insurance => 'التأمين';

  @override
  String get uploadInsurance => 'رفع وثيقة التأمين';

  @override
  String get vehicleCategory => 'فئة المركبة';

  @override
  String get vehicleTukTuk => 'توك توك';

  @override
  String get vehicleTricycle => 'تروسيكل';

  @override
  String get vehicleMotorcycle => 'موتوسيكل';

  @override
  String get vehicleScooter => 'سكوتر';

  @override
  String get vehicleElectricScooter => 'سكوتر كهربائي';

  @override
  String get vehicleMiniScooter => 'ميني سكوتر';

  @override
  String get vehicleBicycle => 'عجلة';

  @override
  String get vehicleCar => 'سيارة';

  @override
  String get vehicleVan => 'فان';

  @override
  String get vehiclePickup => 'بيك أب';

  @override
  String get vehicleLightTransport => 'مركبة نقل خفيفة';

  @override
  String get vehicleYear => 'سنة الصنع';

  @override
  String get vehicleColor => 'لون المركبة';

  @override
  String get next => 'التالي';

  @override
  String get previous => 'السابق';

  @override
  String get submitRegistration => 'إرسال التسجيل';

  @override
  String get registrationSubmitted => 'التسجيل اتبعت';

  @override
  String get registrationPendingApproval => 'تسجيلك في انتظار موافقة الإدارة';

  @override
  String get editVehicle => 'تعديل المركبة';

  @override
  String get vehicleActive => 'نشط';

  @override
  String get vehicleInactive => 'غير نشط';

  @override
  String get vehicleVerified => 'اتأكد';

  @override
  String get vehicleNotVerified => 'لسه ماتأكدش';

  @override
  String get noVehicles => 'لسه مفيش مركبات مسجلة';

  @override
  String get documentManagement => 'إدارة المستندات';

  @override
  String get vehiclePhoto => 'صورة المركبة';

  @override
  String get documentPending => 'قيد المراجعة';

  @override
  String get documentVerified => 'اتأكد';

  @override
  String get documentRejected => 'مرفوض';

  @override
  String get noDocuments => 'لسه مفيش مستندات مرفوعة';

  @override
  String get replaceDocument => 'استبدال المستند';

  @override
  String get expiresOn => 'ينتهي في';

  @override
  String get rejectionReason => 'سبب الرفض';

  @override
  String get walletBreakdown => 'تفاصيل المحفظة';

  @override
  String get bonusBalance => 'المكافآت';

  @override
  String get incentiveBalance => 'الحوافز';

  @override
  String get totalWithdrawn => 'إجمالي المسحوب';

  @override
  String get cancellationRate => 'معدل الإلغاء';

  @override
  String stepOf(Object current, Object total) {
    return 'الخطوة $current من $total';
  }

  @override
  String get tapToUpload => 'اضغط للرفع';

  @override
  String get uploadComingSoon => 'وظيفة الرفع ستكون متاحة قريباً';

  @override
  String get tawsila => 'توصيلة';

  @override
  String get tawsilaDesc => 'احجز رحلتك في أي وقت';

  @override
  String get directDelivery => 'دليفرى';

  @override
  String get whereToDeliver => 'وين المطلوب توصيله؟';

  @override
  String get pickupFrom => 'يلاخد منين؟';

  @override
  String get describeYourOrder => 'وصف الطلب';

  @override
  String get requestDelivery => 'طلب توصيل';

  @override
  String get superAdmin => 'مدير عام';

  @override
  String get deliverTo => 'وصّل إلى';

  @override
  String get setMyLocation => 'حدد موقعي';

  @override
  String get placeDescription => 'اشرح عنوان المكان';

  @override
  String get placeDescriptionHint => 'مثال: جنب السوبر ماركت، عماره ٥، شقه ٣';

  @override
  String get customerPhone => 'رقم التليفون';

  @override
  String get customerPhoneHint => 'رقم تليفونك للسائق';

  @override
  String get saveNumber => 'حفظ الرقم';

  @override
  String get numberSaved => 'الرقم اتحفظ';

  @override
  String get shoppingList => 'قائمة التسوق';

  @override
  String get itemName => 'اسم الصنف';

  @override
  String get itemPrice => 'السعر التقديري';

  @override
  String get itemQuantity => 'العدد';

  @override
  String get approvePurchase => 'موافقة على الشراء';

  @override
  String get rejectPurchase => 'رفض';

  @override
  String get totalCost => 'التكلفة الإجمالية';

  @override
  String get serviceFee => 'رسوم الخدمة';

  @override
  String get grandTotal => 'الإجمالي الكلي';

  @override
  String get invoice => 'الفاتورة';

  @override
  String get invoiceDetails => 'تفاصيل الفاتورة';

  @override
  String get previousOrders => 'طلباتي السابقة';

  @override
  String get noPreviousOrders => 'مفيش طلبات سابقة';

  @override
  String get priceListReceived => 'استلام قائمة الأسعار';

  @override
  String get priceListDescription => 'راجع التكاليف ووافق عليها';

  @override
  String get orderItems => 'أغراض الطلب';

  @override
  String get priceBreakdown => 'تفاصيل الأسعار';

  @override
  String get deliveryCostLabel => 'التوصيل';

  @override
  String get serviceFeeLabel => 'الخدمة';

  @override
  String get errorLoadingData => 'خطأ في تحميل البيانات';

  @override
  String get family => 'عائلتي';

  @override
  String get friend => 'صديق';

  @override
  String get colleague => 'زميل';

  @override
  String get other => 'آخر';

  @override
  String get call => 'مكالمة';

  @override
  String get pushNotification => 'إشعار';

  @override
  String get both => 'الاثنين';

  @override
  String get deleteContact => 'حذف جهة الاتصال';

  @override
  String deleteContactConfirmation(Object name) {
    return 'هل تريد حذف $name من جهات اتصالك الموثوقة؟';
  }

  @override
  String get editContact => 'تعديل جهة الاتصال';

  @override
  String get name => 'الاسم';

  @override
  String get emailOptional => 'البريد الإلكتروني (اختياري)';

  @override
  String get relationship => 'العلاقة';

  @override
  String get notificationMethod => 'طريقة الإخطار';

  @override
  String get notificationsDisabled => 'معطل';

  @override
  String get editLabel => 'تعديل';

  @override
  String get saveLabel => 'حفظ';

  @override
  String get deleteLabel => 'حذف';

  @override
  String get unitKg => 'كيلو';

  @override
  String get unitPiece => 'وحده';

  @override
  String get unitNone => 'بدون';

  @override
  String get pieceUnitBox => 'علبة';

  @override
  String get pieceUnitCarton => 'كرتونة';

  @override
  String get pieceUnitLiter => 'لتر';

  @override
  String get selectUnit => 'الوحدة';

  @override
  String get weightNone => 'بدون';

  @override
  String get weightQuarter => 'ربع كيلو';

  @override
  String get weightHalf => 'نص كيلو';

  @override
  String get weightThird => 'تلت كيلو';

  @override
  String get weightThreeQuarters => 'تلت اربع كيلو';

  @override
  String get weightEighth => 'تمن كيلو';

  @override
  String get weightFifth => 'خمس كيلو';

  @override
  String get weightBundle => 'ربطه';

  @override
  String get gettingLocation => 'بنجيب موقعك…';

  @override
  String get locationError => 'مقدرش أحدد موقعك';

  @override
  String get accuracyInsufficient =>
      'الدقة الحالية غير كافية (مطلوب دقة 1 متر). اقترب من النافذة أو توجه لمكان مفتوح ثم أعد المحاولة.';

  @override
  String get improvingAccuracy => 'بنحسّن دقة الموقع…';

  @override
  String get retryLocation => 'جرّب تاني';

  @override
  String get retryNow => 'أعد المحاولة الآن';

  @override
  String get trackingNotFound =>
      'تعذّر العثور على التوصيل. قد يكون قد أُلغي أو أُخفي.';

  @override
  String get trackingLoadTimeout =>
      'ما زال تحميل التوصيل جاريًا. تحقق من اتصالك وحاول مجددًا.';

  @override
  String get yesterday => 'أمس';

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
      'دلوقتي هو تطبيقك الشامل للخدمات والتوصيل. نوصلك بأفضل المطاعم والمتاجر في منطقتك لخدمة سريعة وموثوقة.';

  @override
  String get supportEmailAddress => 'support@delwaqty.com';

  @override
  String get driverManagement => 'إدارة الدليفرى';

  @override
  String get active => 'نشط';

  @override
  String get accountDeactivated => 'الحساب مُعطّل';

  @override
  String get searchDrivers => 'ابحث بالاسم أو رقم الهاتف...';

  @override
  String get noAdminDriversFound => 'مفيش كباتن';

  @override
  String get noDriversMatch => 'مفيش كباتن مطابقين للبحث.';

  @override
  String get suspended => 'موقّف';

  @override
  String get tripsLabel => 'رحلة';

  @override
  String get plateLabel => 'اللوحة:';

  @override
  String get searching => 'بندوّر';

  @override
  String get completed => 'مكتمل';

  @override
  String get seated => 'قعدوا';

  @override
  String get assigned => 'معين';

  @override
  String get deliveryManagement => 'إدارة التوصيلات';

  @override
  String get food => 'طعام';

  @override
  String get parcel => 'طرد';

  @override
  String get package => 'طرد';

  @override
  String get noDeliveriesFound => 'مفيش توصيلات';

  @override
  String get noDeliveriesCreated => 'لسه مفيش توصيلات.';

  @override
  String get noDeliveriesSelectedType => 'مفيش توصيلات بالنوع المحدد.';

  @override
  String get deliveryNumber => 'توصيلة رقم';

  @override
  String get from => 'من';

  @override
  String get to => 'إلى';

  @override
  String get updateStatus => 'تحديث الحالة';

  @override
  String get markPickedUp => 'تأكيد الاستلام';

  @override
  String get revenueOverview => 'نظرة عامة على الإيرادات';

  @override
  String get revenueChart => 'رسم بياني للإيرادات';

  @override
  String get orderTrends => 'اتجاهات الطلبات';

  @override
  String get zeroOrdersToday => '0 طلبات اليوم';

  @override
  String get peakHours => 'ساعات الذروة';

  @override
  String get topMerchants => 'أفضل المتاجر';

  @override
  String get noDataYet => 'مفيش بيانات لسه';

  @override
  String get merchantPerformancePlaceholder => 'ستظهر بيانات أداء المتاجر هنا.';

  @override
  String get driverPerformance => 'أداء الدليفرى';

  @override
  String get driverPerformancePlaceholder => 'ستظهر مقاييس أداء الدليفرى هنا.';

  @override
  String get typeSupermarket => 'سوبرماركت';

  @override
  String get typeFruits => 'فواكه وخضروات';

  @override
  String get typeMeat => 'لحوم';

  @override
  String get typeSeafood => 'مأكولات بحرية';

  @override
  String get typeSweets => 'حلويات';

  @override
  String get typeClothing => 'ملابس';

  @override
  String get typeShoes => 'أحذية';

  @override
  String get typeMobile => 'هواتف';

  @override
  String get typeAppliances => 'أجهزة';

  @override
  String get typeCafe => 'مقهى';

  @override
  String get typePetShop => 'حيوانات أليفة';

  @override
  String get typeFitness => 'لياقة';

  @override
  String get typeGas => 'وقود';

  @override
  String get typeCarwash => 'غسيل سيارات';

  @override
  String get typePerfumes => 'عطور';

  @override
  String get typeAdvertising => 'إعلان وترويج';

  @override
  String get typeSpices => 'عطارة';

  @override
  String get typeDairy => 'البان';

  @override
  String get typeAccessories => 'إكسسوارات حريمي';

  @override
  String get typeButcher => 'جزارة';

  @override
  String get typeVegetables => 'خضراوات وفواكة';

  @override
  String get tosLastUpdated => 'آخر تحديث: 1 يناير 2025';

  @override
  String get tosSection1Title => '1. قبول الشروط';

  @override
  String get tosSection1Body =>
      'باستخدام تطبيق دلوقتي أو الوصول إليه، أنت توافق على الالتزام بهذه الشروط والأحكام. إذا كنت لا توافق على هذه الشروط، يرجى عدم استخدام خدماتنا. نحتفظ بحق تعديل هذه الشروط في أي وقت، واستخدامك المستمر للخدمة يشكل قبولاً لأي تغييرات.';

  @override
  String get tosSection2Title => '2. وصف الخدمة';

  @override
  String get tosSection2Body =>
      'توفر دلوقتي منصة حسب الطلب تربط المستخدمين بالمطاعم والمتاجر ومزودي خدمات التوصيل المحليين لتوصيل الطعام، وتوصيل الطلبات، وخدمات التوصيل. نعمل كوسيط بين العملاء ومزودي الخدمات ولا نقدم خدمات التوصيل بأنفسنا.';

  @override
  String get tosSection3Title => '3. حسابات المستخدمين';

  @override
  String get tosSection3Body =>
      'يجب عليك إنشاء حساب لاستخدام خدمات دلوقتي. أنت مسؤول عن الحفاظ على سرية بيانات تسجيل دخول حسابك وجميع الأنشطة التي تحدث تحت حسابك. أنت توافق على تقديم معلومات دقيقة وشاملة أثناء التسجيل وتحديث معلومات حسابك. يجب أن يكون عمرك 18 سنة على الأقل لإنشاء حساب.';

  @override
  String get tosSection4Title => '4. الطلبات والمدفوعات';

  @override
  String get tosSection4Body =>
      'عند تقديم طلب عبر دلوقتي، أنت توافق على دفع المبلغ الإجمالي المعروض عند الدفع، بما في ذلك سعر المنتج ورسوم التوصيل ورسوم الخدمة والضرائب المطبقة. الدفع نقداً للمندوب عند التوصيل. قد تختلف الأسعار حسب الموقع والطلب والعروض الترويجية، وتخضع لسياسة الاسترداد.';

  @override
  String get tosSection5Title => '5. التوصيل والخدمات';

  @override
  String get tosSection5Body =>
      'تُقدَّم طلبات التوصيل والخدمات بواسطة سائقين ومزودي خدمات مستقلين. تسهّل دلوقتي الربط فقط ولا تتحمّل مسؤولية جودة الخدمة أو سلامتها أو قانونيتها. أوقات التوصيل والوصول التقديرية تقريبية وغير مضمونة. يجب على المستخدمين توفير مواقع الاستلام والتسليم الدقيقة.';

  @override
  String get tosSection6Title => '6. الخصوصية';

  @override
  String get tosSection6Body =>
      'استخدامك لدلوقتي خاضع أيضاً لسياسة الخصوصية الخاصة بنا. باستخدام خدماتنا، أنت توافق على جمع واستخدام معلوماتك الشخصية كما هو موضح في سياسة الخصوصية. نجمع البيانات اللازمة لتحسين خدماتنا، بما في ذلك بيانات الموقع لتوصيل خدمات التوصيل.';

  @override
  String get tosSection7Title => '7. تحديد المسؤولية';

  @override
  String get tosSection7Body =>
      'بأقصى حد يسمح به القانون، لن تتحمل دلوقتي المسؤولية عن أي أضرار غير مباشرة أو عرضية أو خاصة أو تبعية ناشئة عن استخدامك لخدماتنا. مسؤوليتنا الإجمالية لن تتجاوز المبلغ الذي دفعته للخدمة المعنية بالادعاء. لسنا مسؤولين عن التأخيرات أو الإلغاءات أو مشاكل الجودة الناتجة عن مزودي الخدمات من أطراف ثالثة.';

  @override
  String get ppLastUpdated => 'آخر تحديث: 1 يناير 2025';

  @override
  String get ppSection1Title => '1. المعلومات التي نجمعها';

  @override
  String get ppSection1Body =>
      'نجمع المعلومات التي تقدمها مباشرة، بما في ذلك اسمك وعنوان بريدك الإلكتروني ورقم هاتفك ومعلومات الدفع وعناوين التوصيل. كما نجمع معلومات الجهاز مثل نوع جهازك ونظام التشغيل ومعرفات الجهاز الفريدة. عند استخدام خدماتنا، نجمع تلقائياً بيانات الموقع ومعلومات الاستخدام مثل سجل الطلبات والتفضيلات.';

  @override
  String get ppSection2Title => '2. كيف نستخدم معلوماتك';

  @override
  String get ppSection2Body =>
      'نستخدم معلوماتك لتقديم وتحسين خدماتنا ومعالجة المعاملات وإرسال تحديثات الطلبات والإشعارات وتخصيص تجربتك واكتشاف ومنع الاحتيال والتواصل معك حول العروض والتحديثات. قد نستخدم أيضاً البيانات المجمعة والمجهولة للتحليلات وتحسين الخدمة.';

  @override
  String get ppSection3Title => '3. بيانات الموقع';

  @override
  String get ppSection3Body =>
      'تجمع دلوقتي وتستخدم بيانات موقعك لتقديم خدمات التوصيل. نصل إلى موقعك في المقدمة عند طلب خدمة وقد نجمع الموقع التقريبي في الخلفية لتحسين الخدمة. يمكنك التحكم في الوصول للموقع من إعدادات جهازك، لكن تعطيل الموقع قد يحد من وظائف خدماتنا.';

  @override
  String get ppSection4Title => '4. مشاركة البيانات';

  @override
  String get ppSection4Body =>
      'نشارك معلوماتك مع السائقين والتجار فقط عند اللازم لتنفيذ طلباتك (مثل اسمك وعنوان التوصيل للتوصيل). قد نشارك البيانات مع معالجات الدفع ومزودي الخدمات السحابية وخدمات التحليلات. لا نبيع معلوماتك الشخصية لأطراف ثالثة لأغراض التسويق الخاصة بهم.';

  @override
  String get ppSection5Title => '5. أمان البيانات';

  @override
  String get ppSection5Body =>
      'نقوم بتطبيق تدابير أمان معيارية لحماية معلوماتك الشخصية، بما في ذلك التشفير أثناء النقل والتخزين، والخوادم الآمنة، والتدقيق الأمني المنتظم. على الرغم من جهودنا في حماية بياناتك، لا توجد طريقة نقل أو تخزين إلكتروني آمنة بنسبة 100%، ولا يمكننا ضمان الأمان المطلق.';

  @override
  String get ppSection6Title => '6. حقوقك';

  @override
  String get ppSection6Body =>
      'لك الحق في الوصول إلى معلوماتك الشخصية أو تصحيحها أو حذفها في أي وقت من خلال إعدادات التطبيق. يمكنك أيضاً طلب نسخة من بياناتك، واختيار عدم تلقي اتصالات التسويق، والتحكم في تفضيلات الخصوصية الخاصة بك. لممارسة هذه الحقوق، تواصل معنا على support@delwaqty.com.';

  @override
  String get ppSection7Title => '7. خصوصية الأطفال';

  @override
  String get ppSection7Body =>
      'خدمات دلوقتي غير مخصصة للأفراد الذين تقل أعمارهم عن 18 عاماً. لا نجمع معلومات شخصية من الأطفال عن علم. إذا علمنا أن طفلاً قد قدم لنا معلومات شخصية، سنقوم باتخاذ خطوات لحذف هذه المعلومات فوراً.';

  @override
  String get ppSection8Title => '8. التغييرات على السياسة';

  @override
  String get ppSection8Body =>
      'قد نقوم بتحديث سياسة الخصوصية هذه من وقت لآخر لعكس التغييرات في ممارساتنا أو المتطلبات القانونية. سنقوم بإبلاغك بأي تغييرات جوهرية من خلال نشر السياسة المحدثة في التطبيق وعن طريق البريد الإلكتروني أو الإشعار. استخدامك المستمر للخدمة بعد التغييرات يشكل قبولاً للسياسة المحدثة.';

  @override
  String get helpSection => 'الأسئلة المتكررة';

  @override
  String get faqQuestion1 => 'كيف أقوم بتقديم طلب؟';

  @override
  String get faqAnswer1 =>
      'تصفح المطاعم أو المتاجر القريبة منك، أضف المنتجات إلى سلة التسوق، أكّد عنوان التوصيل، ثم اضغط على تقديم الطلب. الدفع نقداً للمندوب عند التوصيل.';

  @override
  String get faqQuestion2 => 'كيف أتتبع طلبي؟';

  @override
  String get faqAnswer2 =>
      'أول ما طلبك يتأكد، تقدر تتابعه لحظة بلحظة من تبويب الطلبات: مكان الكابتن، والوقت المتوقع، وتحديث حالة الطلب في كل خطوة.';

  @override
  String get faqQuestion3 => 'كيف أصبح مزود خدمة توصيل؟';

  @override
  String get faqAnswer3 =>
      'اضغط على خيار مزود الخدمة في نموذج التسجيل. هتحتاج تقدّم بطاقة شخصية وبيانات المركبة ورخصة القيادة. بعد التوثيق، تقدر تبدأ تستقبل طلبات التوصيل.';

  @override
  String get faqQuestion4 => 'كيف أضيف أموالاً إلى المحفظة؟';

  @override
  String get faqAnswer4 =>
      'روح لقسم المحفظة من القائمة الجانبية واضغط «اشحن». اختار طريقة الدفع اللي تريحك واكتب المبلغ. رصيدك هيتحدّث على طول بعد ما الدفع ينجح.';

  @override
  String get faqQuestion5 => 'كيف أتواصل مع الدعم؟';

  @override
  String get faqAnswer5 =>
      'تقدر تكلم الدعم على support@delwaqty.com أو من «تواصل معنا» جوه التطبيق. الفريق موجود على مدار الساعة يساعدك في أي مشكلة أو سؤال.';

  @override
  String get faqQuestion6 => 'كيف أبلّغ عن مشكلة؟';

  @override
  String get faqAnswer6 =>
      'اذهب إلى سجل طلباتك، حدد الطلب ذي الصلة، واضغط على الإبلاغ عن مشكلة. اختر فئة المشكلة، أضف وصفاً، وسيقوم فريقنا بمراجعة والرد في أسرع وقت ممكن.';

  @override
  String get unknown => 'غير معروف';

  @override
  String get sms => 'SMS';

  @override
  String get dispatching => 'بيتوصّل';

  @override
  String get delivering => 'في الطريق للعميل';

  @override
  String get kmUnit => 'كم';

  @override
  String get kgUnit => 'كجم';

  @override
  String get mockOrderConfirmed => 'الطلب اتأكد';

  @override
  String get mockOrderConfirmedBody => 'البيك أكّد طلبك وبيجهّزه.';

  @override
  String get mockDeliveryOnWay => 'التوصيل في الطريق';

  @override
  String get mockDeliveryOnWayBody =>
      'طلبك من بنده في الطريق. الوصول خلال 15 دقيقة.';

  @override
  String get mockNewOffer => 'عرض جديد متاح';

  @override
  String get mockNewOfferBody =>
      'احصل على خصم 20% على طلبك القادم من المطاعم المختارة!';

  @override
  String get mockServiceReminder => 'تذكير بالخدمة';

  @override
  String get mockServiceReminderBody =>
      'موعد صيانة التكييف بتاعك بكرة الساعة 10 الصبح.';

  @override
  String get mockWelcomeTitle => 'مرحباً بك في دلوقتي';

  @override
  String get mockWelcomeBody =>
      'استكشف المطاعم والمتاجر والخدمات كلها في تطبيق واحد.';

  @override
  String get driver => 'الكابتن';

  @override
  String get merchant => 'تاجر';

  @override
  String get merchantStaff => 'موظف متجر';

  @override
  String get owner => 'مالك';

  @override
  String get rolePortals => 'بوابات الأدوار';

  @override
  String get adminPanel => 'لوحة الإدارة';

  @override
  String get restaurant => 'مطعم';

  @override
  String get market => 'السوق';

  @override
  String get onboarding => 'التوعية';

  @override
  String get splash => 'شاشة البداية';

  @override
  String get auth => 'تسجيل الدخول';

  @override
  String get roleOwner => 'مالك';

  @override
  String get roleAdmin => 'مدير';

  @override
  String get typeRestaurant => 'مطعم';

  @override
  String get typeGrocery => 'بقالة';

  @override
  String get typeFlowers => 'زهور';

  @override
  String get typeBakery => 'مخبز';

  @override
  String get typeElectronics => 'إلكترونيات';

  @override
  String get typeFurniture => 'أثاث';

  @override
  String get typeMarket => 'سوق';

  @override
  String get typeFashion => 'أزياء';

  @override
  String get typeHome => 'منزل';

  @override
  String get typeOther => 'أخرى';

  @override
  String get passwordUpdated => 'كلمة السر اتحدّثت';

  @override
  String get changePasswordDescription => 'تحديث كلمة المرور الخاصة بحسابك';

  @override
  String get newPassword => 'كلمة المرور الجديدة';

  @override
  String get updatePassword => 'تحديث كلمة المرور';

  @override
  String get enableTwoFactor => 'تفعيل المصادقة الثنائية';

  @override
  String get twoFactorDescription => 'إضافة طبقة أمان إضافية لحسابك';

  @override
  String get twoFactorEnabled => 'المصادقة الثنائية اتفعّلت';

  @override
  String get twoFactorDisabled => 'المصادقة الثنائية اتوقفت';

  @override
  String get backupCodes => 'أكواد الاحتياطي';

  @override
  String get backupCodesInfo => 'توليد أكواد احتياطية لاسترداد الحساب';

  @override
  String get authenticatorApp => 'تطبيق المصادقة';

  @override
  String get authenticatorSetup => 'إعداد تطبيق المصادقة';

  @override
  String get currentTime => 'الآن';

  @override
  String get currentSession => 'الحالية';

  @override
  String get exportMyData => 'تصدير بياناتي';

  @override
  String get exportDataDescription => 'تحميل نسخة من بياناتك الشخصية';

  @override
  String get exportRequestSubmitted => 'طلب تصدير البيانات اتبعت';

  @override
  String get deleteAccount => 'حذف الحساب';

  @override
  String get deleteAccountDescription => 'حذف حسابك وبياناتك نهائياً';

  @override
  String get deleteAccountConfirm =>
      'مش هينفع ترجّع الخطوة دي. كل بياناتك هتتحذف خالص.';

  @override
  String get accountDeleted => 'اتحذف خالص';

  @override
  String get dataSharing => 'مشاركة البيانات';

  @override
  String get dataSharingDescription => 'التحكم في كيفية مشاركة بياناتك';

  @override
  String get dataSharingInfo => 'يتم مشاركة بياناتك فقط مع التجار عند الضرورة';

  @override
  String get shareWithDriver => 'المشاركة مع الكابتن';

  @override
  String get shareWithDriverDescription =>
      'السماح للسائرين برؤية موقعك أثناء الرحلات';

  @override
  String get shareWithMerchant => 'المشاركة مع التاجر';

  @override
  String get shareWithMerchantDescription =>
      'السماح للمتاجر برؤية موقعك للتوصيل';

  @override
  String get backgroundLocation => 'الموقع في الخلفية';

  @override
  String get backgroundLocationDescription =>
      'السماح بالوصول للموقع عند تشغيل التطبيق في الخلفية';

  @override
  String get backgroundLocationEnabled =>
      'فعّلنا الموقع في الخلفية عشان الخدمة تبقى أحسن';

  @override
  String get locationPrivacyNote =>
      'بيانات موقعك مشفرة وتُستخدم فقط لتوفير خدمات التوصيل والنقل.';

  @override
  String get deliveryUpdates => 'تحديثات التوصيل';

  @override
  String get deliveryUpdatesDescription =>
      'استلام إشعارات عن تغييرات حالة التوصيل';

  @override
  String get chatMessages => 'رسائل المحادثة';

  @override
  String get chatMessagesDescription => 'استلام إشعار عند تلقي رسالة';

  @override
  String get promotions => 'العروض الترويجية';

  @override
  String get promotionsDescription => 'استلام عروض وخصومات ترويجية';

  @override
  String get securityAlerts => 'تنبيهات الأمان';

  @override
  String get securityAlertsDescription => 'استلام إشعارات عن أنشطة مشبوهة';

  @override
  String get somethingWentWrong => 'حصلت مشكلة. جرّب تاني.';

  @override
  String get locationPermissionRequired => 'مطلوب إذن الوصول إلى الموقع';

  @override
  String get securityCenter => 'مركز الأمان';

  @override
  String get trustedDevices => 'الأجهزة الموثوقة';

  @override
  String get mainSection => 'الرئيسية';

  @override
  String get servicesSection => 'الخدمات';

  @override
  String get servicesDirectorySubtitle => 'خدمات متنوعة لتسهيل يومك';

  @override
  String get servicesDirectorySearchHint => 'ابحث عن خدمة...';

  @override
  String get servicesOpenNow => 'مفتوح الآن';

  @override
  String get servicesClosedNow => 'مغلق الآن';

  @override
  String get servicesDirections => 'اتجاهات';

  @override
  String get servicesCall => 'اتصال';

  @override
  String servicesCallWithNumber(String number) {
    return 'اتصال · $number';
  }

  @override
  String get servicesPharmacyPhoneNote =>
      'الأسعار والطلب مع الصيدلية بالتليفون';

  @override
  String get servicesMapNote =>
      'الخريطة في كارت الصيدلية بس. الباقي دبوس وعنوان – أقل بيانات على تليفون ضعيف.';

  @override
  String get allServices => 'كل الخدمات';

  @override
  String get providerServices => 'الخدمات اللي بتقدمها';

  @override
  String get providerServicesHint =>
      'اختار خدمة أو أكتر — خدماتك هتظهر للعملاء';

  @override
  String get bookingServices => 'خدمات وحجز';

  @override
  String get supportSection => 'الدعم';

  @override
  String get complaints => 'الشكاوى';

  @override
  String get complaintsManagement => 'إدارة الشكاوى';

  @override
  String get noComplaints => 'مفيش شكاوى لسه';

  @override
  String get noComplaintsDescription => 'ستظهر الشكاوى هنا بعد تقديمها.';

  @override
  String get submitComplaint => 'تقديم شكوى';

  @override
  String get myComplaints => 'شكاوي';

  @override
  String get suggestions => 'الاقتراحات';

  @override
  String get suggestionsProfileSubtitle => 'شاركنا أفكارك لتطوير المنصة';

  @override
  String get newSuggestion => 'اقتراح جديد';

  @override
  String get mySuggestions => 'اقتراحاتي';

  @override
  String get noSuggestions => 'مفيش اقتراحات لسه';

  @override
  String get noSuggestionsDescription => 'ستظهر اقتراحاتك هنا بعد إرسالها.';

  @override
  String get suggestionSubject => 'العنوان';

  @override
  String get suggestionDescription => 'اكتب اقتراحك';

  @override
  String get suggestionCategory => 'النوع';

  @override
  String get suggestionCategoryGeneral => 'عام';

  @override
  String get suggestionCategoryApp => 'التطبيق';

  @override
  String get suggestionCategoryFeature => 'ميزة جديدة';

  @override
  String get suggestionCategoryPayment => 'الدفع';

  @override
  String get suggestionCategoryOther => 'أخرى';

  @override
  String get suggestionSubmit => 'إرسال';

  @override
  String get suggestionSent => 'وصلنا اقتراحك، شكراً لك';

  @override
  String get suggestionStatusPending => 'جديد';

  @override
  String get suggestionStatusReviewing => 'بنراجعه';

  @override
  String get suggestionStatusAccepted => 'مقبول';

  @override
  String get suggestionStatusRejected => 'مرفوض';

  @override
  String get suggestionStatusImplemented => 'اتنفذ';

  @override
  String get suggestionResolutionNote => 'ملاحظة الرد';

  @override
  String get suggestionFromApp => 'من تطبيق';

  @override
  String get suggestionAppCustomer => 'العميل';

  @override
  String get suggestionAppDriver => 'الكابتن';

  @override
  String get suggestionAppProvider => 'التاجر';

  @override
  String get suggestionAppAdmin => 'الإدارة';

  @override
  String get suggestionLinkedUrl => 'رابط المهمة أو الـ issue (https)';

  @override
  String get suggestionOpenLink => 'افتح الرابط';

  @override
  String get suggestionLinkInvalid => 'اكتب رابط https صحيح أو سيبه فاضي';

  @override
  String get suggestionLinkTooLong => 'الرابط لازم ميزيدش عن 500 حرف';

  @override
  String get suggestionSaveUnconfirmed =>
      'مش متأكدين إن الحفظ خلص — ممكن يكون اتحفظ بالفعل. راجع القايمة وجرّب تاني.';

  @override
  String get adminSuggestionsTitle => 'اقتراحات المستخدمين';

  @override
  String get complaintType => 'نوع الشكوى';

  @override
  String get complaintSubmitted => 'الشكوى اتبعتت';

  @override
  String get subject => 'الموضوع';

  @override
  String get priority => 'الأولوية';

  @override
  String get addAdminNote => 'إضافة ملاحظة إدارية';

  @override
  String get addNote => 'إضافة ملاحظة';

  @override
  String get escalationQueueTitle => 'قائمة التصعيد';

  @override
  String get escalationPending => 'مفيش تصعيد معلق';

  @override
  String get noEscalationsDescription => 'ستظهر التصعيدات هنا بعد رفعها.';

  @override
  String get tamperAlertsTitle => 'تنبيهات العبث';

  @override
  String get clientPricedSection => 'بنود سعّرها الكاشير (آخر ٣٠ يومًا)';

  @override
  String get noTamperSignals => 'مفيش مؤشرات عبث خلال آخر ٣٠ يومًا';

  @override
  String clientPricedRatioLabel(Object lines, Object pct, Object total) {
    return '$lines من $total بندًا سعّرها الكاشير ($pct%)';
  }

  @override
  String get bookingQuotePending => 'يُحدَّد السعر عند الإكمال';

  @override
  String get finalPriceLabel => 'السعر النهائي';

  @override
  String get finalPriceRequired => 'اكتب السعر النهائي عشان تكمّل الحجز ده';

  @override
  String get bookingErrInvalidTransition => 'تغيير الحالة ده مش مسموح للحجز ده';

  @override
  String get bookingErrInvalidPrice => 'أدخل سعرًا صالحًا أكبر من صفر';

  @override
  String get bookingErrNotYours => 'الحجز ده مش بتاعك';

  @override
  String get bookingErrTerminal => 'الحجز ده مقفول بالفعل';

  @override
  String get myBookings => 'حجوزاتي';

  @override
  String get noBookingsYet => 'مفيش حجوزات لسه';

  @override
  String get escalationEscalate => 'تصعيد';

  @override
  String get escalationReason => 'سبب التصعيد';

  @override
  String get escalationReasonHint => 'مطلوب. اشرح ليه لازم الشكوى دي تتصعّد.';

  @override
  String get escalationRequired => 'يُلزم إدخال سبب للتصعيد';

  @override
  String get escalationFailed => 'فشل التصعيد';

  @override
  String get escalationEscalatedSuccess => 'الشكوى اتصعّدت';

  @override
  String get escalationAssignedTo => 'مُسند إلى';

  @override
  String get escalationUnassigned => 'غير مُسند';

  @override
  String get escalationScoped => 'إقليمي';

  @override
  String get escalationGlobal => 'عام';

  @override
  String get escalationOwnerQueue => 'قائمة المالك';

  @override
  String get sanctions => 'العقوبات';

  @override
  String get sanctionsManagement => 'إدارة العقوبات';

  @override
  String get generalPenalties => 'العقوبات العامة';

  @override
  String get generalPenaltiesSubtitle =>
      'عقوبات بتتطبق على مستوى المنصة كلها. تعديلها متاح لحساب المالك فقط.';

  @override
  String get cancelSuspensionPenalty => 'عقوبة الإلغاء المتكرر';

  @override
  String get cancelSuspensionPenaltyDescription =>
      'إيقاف حساب العميل بعد تالت إلغاء في نفس الشهر (المسموح: إلغاءين).';

  @override
  String get refusalSuspensionPenalty => 'عقوبة رفض الاستلام المتكرر';

  @override
  String get refusalSuspensionPenaltyDescription =>
      'إيقاف حساب العميل بعد ثالث رفض استلام في نفس الشهر (السماحية: تحذيران).';

  @override
  String get editPenalty => 'تعديل العقوبة';

  @override
  String get suspensionDaysLabel => 'مدة الإيقاف (بالأيام)';

  @override
  String get penaltyChangeReasonHint => 'سبب التغيير (اختياري)';

  @override
  String get penaltyUpdated => 'تم تحديث العقوبة';

  @override
  String get ownerOnlyPenalties =>
      'قايمة العقوبات العامة متاحة لحساب المالك فقط.';

  @override
  String get invalidSuspensionDays => 'المدة لازم تكون بين 1 و 365 يوم';

  @override
  String get noSanctions => 'مفيش عقوبات لسه';

  @override
  String get noSanctionsDescription => 'ستظهر العقوبات هنا بعد إصدارها.';

  @override
  String get activeOnly => 'النشطة فقط';

  @override
  String get fineAmount => 'قيمة الغرامة';

  @override
  String get inactive => 'غير نشط';

  @override
  String get notes => 'ملاحظات';

  @override
  String get noActiveDrivers => 'مفيش سائقون نشطون';

  @override
  String get noActiveDriversDescription => 'مفيش سائقون مع تحديثات موقع حديثة.';

  @override
  String get mapView => 'عرض الخريطة';

  @override
  String get mapApiKeyRequired => 'مطلوب مفتاح API للخريطة';

  @override
  String get activeDriversList => 'السائقون النشطون';

  @override
  String get supportChat => 'الدردشة';

  @override
  String get noChatRooms => 'مفيش غرف دردشة';

  @override
  String get noChatRoomsDescription => 'مفيش غرف دعم متاحة.';

  @override
  String get chatRoom => 'غرفة دردشة';

  @override
  String get participants => 'مشارك';

  @override
  String get noMessages => 'مفيش رسائل لسه';

  @override
  String get typeMessage => 'اكتب رسالتك...';

  @override
  String get closeChat => 'إغلاق المحادثة';

  @override
  String get closeChatConfirm =>
      'متأكد إنك تقفل الدردشة دي؟ سجل المحادثة هيتحذف بعد 7 أيام.';

  @override
  String get closeChatConfirmTitle => 'إغلاق الدردشة';

  @override
  String get chatClosed => 'الدردشة دي اتقفلت من فريق الدعم.';

  @override
  String get chatClosedLabel => 'مغلق';

  @override
  String get sendingMedia => 'بنبعت الملف…';

  @override
  String get sendImage => 'إرسال صورة';

  @override
  String get sendVideo => 'إرسال فيديو';

  @override
  String get sendVoiceMessage => 'إرسال رسالة صوتية';

  @override
  String get voiceRecording => 'بنسجل… شيل صباعك عشان يتبعت';

  @override
  String get attachment => 'مرفق';

  @override
  String get voiceMessage => 'رسالة صوتية';

  @override
  String welcomeCustomerMessage(Object name) {
    return 'أهلاً بك في دعم Delwaqty! أنا $name من قسم الدعم وسأساعدك في حل مشكلتك.';
  }

  @override
  String get welcomeSection => 'قسم الدعم';

  @override
  String get tapToPlay => 'اضغط للتشغيل';

  @override
  String get tapToRecord => 'اضغط مطولاً للتسجيل';

  @override
  String get releaseToCancel => 'ارفع إصبعك للإلغاء';

  @override
  String get voiceCallRequest => 'طلب اتصال صوتي';

  @override
  String get callAccepted => 'المكالمة اتقبلت';

  @override
  String get callDeclined => 'المكالمة اترفضت';

  @override
  String get acceptCall => 'قبول';

  @override
  String get declineCall => 'رفض';

  @override
  String get endCall => 'إنهاء المكالمة';

  @override
  String get callingLabel => 'بنتصل…';

  @override
  String get callInProgress => 'المكالمة جارية';

  @override
  String get callDeclinedLabel => 'المكالمة اترفضت';

  @override
  String get callEndedLabel => 'انتهت المكالمة';

  @override
  String get deleteChat => 'حذف المحادثة';

  @override
  String get deleteChatRefused =>
      'المحادثة دي مش هتتحذف: محادثات الطلبات بتتحفظ ٣٠ يوم بعد الإغلاق، والحذف مسموح للمالك أو لمشرف جوه نطاقه بس. استخدم إغلاق المحادثة بدل الحذف.';

  @override
  String get deleteChatConfirmTitle => 'حذف المحادثة؟';

  @override
  String get deleteChatConfirm => 'المحادثة دي وكل رسايلها هتتحذف خالص.';

  @override
  String get someoneIsTyping => 'يكتب الآن...';

  @override
  String get chatSystemOwner => 'مسؤول النظام';

  @override
  String get chatToday => 'النهارده';

  @override
  String get chatYesterday => 'إمبارح';

  @override
  String get chatSearchInChat => 'بحث في المحادثة';

  @override
  String get chatMuteNotifications => 'كتم تنبيهات الرسائل';

  @override
  String get chatUnmuteNotifications => 'إلغاء كتم تنبيهات الرسائل';

  @override
  String get chatSwipeToCancel => 'اسحب لليسار للإلغاء';

  @override
  String get chatSwipeToCancelRtl => 'اسحب لليمين للإلغاء';

  @override
  String get chatNoSearchResults => 'مفيش رسايل مطابقة للبحث';

  @override
  String get chatMuted => 'تنبيهات الرسائل مكتومة';

  @override
  String get chatMuteScope => 'يكتم تنبيهات الرسائل داخل التطبيق فقط';

  @override
  String get emoji => 'إيموجي';

  @override
  String get openImage => 'فتح الصورة';

  @override
  String get downloadImage => 'تحميل';

  @override
  String get imageDownloaded => 'اتحفظ في';

  @override
  String get tapToStop => 'اضغط للإيقاف';

  @override
  String get customerLabel => 'العميل';

  @override
  String get chatPermissions => 'صلاحيات الشات';

  @override
  String get chatPermissionsAdminSubtitle => 'الصوت والوسائط لكل المستخدمين';

  @override
  String get chatGlobalPermissions => 'ميزات الشات العامة (لكل المستخدمين)';

  @override
  String get chatGlobalPermissionsHint =>
      'عند إيقاف أي ميزة، يختفي زرها من كل محادثات الدعم.';

  @override
  String get chatVoiceEnabled => 'الرسائل الصوتية';

  @override
  String get chatVoiceEnabledHint =>
      'السماح بإرسال التسجيلات الصوتية في المحادثات.';

  @override
  String get chatMediaEnabled => 'الصور والفيديو';

  @override
  String get chatMediaEnabledHint =>
      'السماح بإرسال الصور والفيديوهات في المحادثات.';

  @override
  String get chatSaved => 'اتحفظ';

  @override
  String get complaintNo => 'رقم الشكوى';

  @override
  String get startChat => 'بدء محادثة';

  @override
  String get newChat => 'محادثة جديدة';

  @override
  String get selectRecipient => 'اختر عضوًا للدردشة معه';

  @override
  String get noMembersFound => 'مفيش أعضاء';

  @override
  String get chatOriginCustomer => 'من عميل';

  @override
  String get chatOriginDriver => 'من كابتن توصيل';

  @override
  String get chatOriginAdmin => 'من الإدارة';

  @override
  String get chatOriginProvider => 'تاجر (خدمات)';

  @override
  String get originTag => 'افتح بواسطة';

  @override
  String get noSupportRooms => 'مفيش محادثات دعم';

  @override
  String get startSupportChatDescription => 'ابدأ محادثة مع فريق الدعم.';

  @override
  String get editProfile => 'تعديل الملف الشخصي';

  @override
  String get username => 'اسم المستخدم';

  @override
  String get usernameInvalid =>
      'اسم المستخدم لازم يكون من 3 لـ 30 حرف إنجليزي أو رقم أو _، وميكونش أرقام بس';

  @override
  String get usernameTaken => 'اسم المستخدم ده محجوز. جرب اسم تاني.';

  @override
  String get changePhoto => 'تغيير الصورة';

  @override
  String get chooseFromGallery => 'الاختيار من المعرض';

  @override
  String get takePhoto => 'التقاط صورة';

  @override
  String get pushNotificationsTitle => 'الإشعارات الفورية';

  @override
  String get connectedDevices => 'الأجهزة المتصلة';

  @override
  String get notificationTitle => 'عنوان الإشعار';

  @override
  String get notificationBody => 'نص الإشعار';

  @override
  String get targetTopic => 'الموضوع المستهدف';

  @override
  String get sendPushGuide =>
      'اكتب رسالتك ثم أرسلها من Firebase Console أو بالأمر المنسوخ.';

  @override
  String get copyCommand => 'نسخ أمر FCM';

  @override
  String get copiedToClipboard => 'اتنسخ';

  @override
  String get sendNotification => 'إرسال الإشعار';

  @override
  String get audience => 'الجمهور المستهدف';

  @override
  String get audienceAll => 'كل المستخدمين';

  @override
  String get audienceCustomer => 'العملاء';

  @override
  String get audienceDriver => 'السائقون';

  @override
  String get audienceMerchant => 'التجار';

  @override
  String get audienceAdmin => 'المسؤولون';

  @override
  String get notificationType => 'نوع الإشعار';

  @override
  String get typeInfo => 'معلومة';

  @override
  String get typeWarning => 'تحذير';

  @override
  String get typeSuccess => 'نجاح';

  @override
  String get typeReminder => 'تذكير';

  @override
  String get deepLink => 'الرابط (اختياري)';

  @override
  String sentToDevices(int count) {
    return 'اتبعت لـ $count جهاز';
  }

  @override
  String get sendFailed => 'فشل إرسال الإشعار';

  @override
  String get loadDevicesFailed => 'مقدرناش نحمّل الأجهزة المتصلة';

  @override
  String get broadcastNote =>
      'إشعار فوري داخل التطبيق يُسلَّم لحظياً للأجهزة المتصلة عبر Supabase Realtime';

  @override
  String get devicesOnline => 'متصل';

  @override
  String get devicesOffline => 'غير متصل';

  @override
  String get devicesReceived => 'الأجهزة المستلمة';

  @override
  String get deleteAllNotifications => 'حذف الكل';

  @override
  String get deleteAllNotificationsConfirm => 'تحذف كل الإشعارات؟';

  @override
  String get deleteNotification => 'حذف الإشعار';

  @override
  String get chat => 'محادثة';

  @override
  String get messagesTooltip => 'الرسائل';

  @override
  String get opTitle => 'المدفوعات';

  @override
  String get opOrderTotal => 'إجمالي الطلب';

  @override
  String get opDeposit => 'العربون المطلوب';

  @override
  String get opDepositNone => 'مفيش عربون مطلوب';

  @override
  String get opPaid => 'المدفوع';

  @override
  String get opPendingConfirm => 'مستني التأكيد';

  @override
  String get opRemaining => 'المتبقي';

  @override
  String get opPayDeposit => 'ادفع العربون';

  @override
  String get opPayRemaining => 'ادفع المتبقي';

  @override
  String get opAmountSent => 'المبلغ اللي حولته';

  @override
  String get opSendTo => 'حوّل الفلوس على';

  @override
  String get opNoMerchantAccount =>
      'التاجر لسه ما أضافش بيانات الدفع. كلمه من الدعم أو من شات الطلب.';

  @override
  String get opSubmit => 'حولت الفلوس';

  @override
  String get opSubmitted => 'اتبعت. التاجر هيأكد الاستلام.';

  @override
  String get opStatusPending => 'مستني التاجر';

  @override
  String get opStatusConfirmed => 'اتأكدت';

  @override
  String get opStatusRejected => 'اترفضت';

  @override
  String get opSetDeposit => 'اطلب عربون';

  @override
  String get opPercent => 'نسبة';

  @override
  String get opFixedAmount => 'مبلغ ثابت';

  @override
  String get opDepositSaved => 'اتحفظ العربون';

  @override
  String get opConfirmReceived => 'أكد الاستلام';

  @override
  String get opReject => 'ارفض';

  @override
  String get opRejectReason => 'السبب (اختياري)';

  @override
  String get opViewProof => 'شوف الإيصال';

  @override
  String get opMyAccounts => 'العملاء بيدفعوا فين';

  @override
  String get opAddAccount => 'ضيف بيانات الدفع';

  @override
  String get opNoAccounts =>
      'لسه مفيش بيانات دفع. ضيف رقم إنستاباي أو فودافون كاش عشان العميل يعرف يحوّل العربون فين.';

  @override
  String get opPaymentsButton => 'المدفوعات';

  @override
  String get opAccountSaved => 'اتحفظ';

  @override
  String get opNoPayments => 'مفيش مدفوعات لسه';

  @override
  String get topupNoReceiver =>
      'بيانات الدفع للطريقة دي لسه ما اتضافتش. اختار طريقة تانية أو جرّب بعدين.';

  @override
  String get topupSendToTitle => 'حوّل الفلوس على';

  @override
  String get shareMerchant => 'مشاركة';

  @override
  String get deliveryFeeLabel => 'أجرة التوصيل';

  @override
  String get minimumOrderLabel => 'الحد الأدنى للطلب';

  @override
  String get estimatedDelivery => 'وقت التوصيل المقدر';

  @override
  String get knowMore => 'اعرف أكثر';

  @override
  String get callNow => 'اتصل الآن';

  @override
  String get getDirections => 'الاتجاهات';

  @override
  String get similarMerchants => 'محلات مشابهة';

  @override
  String get noSimilarMerchants => 'مفيش محلات مشابهة';

  @override
  String get businessInfo => 'معلومات النشاط التجاري';

  @override
  String get reviewPlaceholder => 'شارك تجربتك...';

  @override
  String searchInMerchant(Object name) {
    return 'ابحث في $name...';
  }

  @override
  String showingNProducts(Object count) {
    return 'عرض $count منتج';
  }

  @override
  String get noResultsInMerchant => 'مفيش نتائج';

  @override
  String discountPercent(Object percent) {
    return 'خصم $percent%';
  }

  @override
  String get platformCredit => 'هدية دلوقتي';

  @override
  String platformCreditAutoApplied(Object amount) {
    return 'عندك هدية من دلوقتي بقيمة $amount ج.م هتنخصم تلقائي من الطلب ده';
  }

  @override
  String get mostOrdered => 'الأكثر مبيعاً';

  @override
  String get addedToCart => 'تمت الإضافة إلى السلة';

  @override
  String get options => 'الخيارات';

  @override
  String get calories => 'السعرات الحرارية';

  @override
  String get ingredients => 'المكونات';

  @override
  String get preparationTime => 'وقت التحضير';

  @override
  String get warnings => 'تحذيرات';

  @override
  String get weight => 'الوزن';

  @override
  String get expiryDate => 'تاريخ انتهاء الصلاحية';

  @override
  String get storageInstructions => 'تعليمات التخزين';

  @override
  String get allergens => 'المواد المسببة للحساسية';

  @override
  String get serviceDuration => 'مدة الخدمة';

  @override
  String get whatsIncluded => 'ما هو مشمول';

  @override
  String get biometricReason => 'سجّل الدخول ببصمة الإصبع للمتابعة';

  @override
  String get biometricFailed => 'البصمة ماتعرفتش. جرّب تاني.';

  @override
  String get biometricNotAvailable => 'البصمة مش متاحة على الموبايل ده';

  @override
  String get biometricLogin => 'تسجيل الدخول بالبصمة';

  @override
  String get biometricLoginDescription =>
      'استخدم بصمة إصبعك لتسجيل الدخول بسرعة';

  @override
  String get fingerprintLogin => 'تسجيل الدخول بالبصمة';

  @override
  String get fingerprintLoginDescription =>
      'استخدم بصمة إصبعك لتسجيل الدخول بسرعة';

  @override
  String get enableFingerprint => 'تفعيل تسجيل الدخول بالبصمة';

  @override
  String get fingerprintEnabled => 'الدخول بالبصمة اتفعّل';

  @override
  String get fingerprintDisabled => 'الدخول بالبصمة اتوقف';

  @override
  String get enterPasswordForFingerprint =>
      'أدخل كلمة المرور مرة واحدة لتفعيل تسجيل الدخول بالبصمة';

  @override
  String get enterEmailForFingerprint =>
      'أدخل بريدك الإلكتروني أولاً لاستخدام البصمة';

  @override
  String get noBiometricAccountSaved =>
      'مفيش حساب محفوظ مفعّل عليه البصمة. سجّل دخول وفعّل البصمة من الإعدادات.';

  @override
  String get biometricNotEnrolled =>
      'مفيش بصمة مسجلة على الموبايل ده. ضيف بصمة من إعدادات الموبايل عشان تستخدم الدخول بالبصمة.';

  @override
  String get enableBiometricPromptTitle => 'تفعيل تسجيل الدخول بالبصمة؟';

  @override
  String get enableBiometricPromptMessage =>
      'هل ترغب في تفعيل الدخول بالبصمة للمرة القادمة؟';

  @override
  String get enableBiometricConfirm => 'تفعيل';

  @override
  String get enableBiometricLater => 'ليس الآن';

  @override
  String get biometricEnableFailed =>
      'مقدرناش نفعّل الدخول بالبصمة. جرّب تاني.';

  @override
  String get biometricStaleCredentials =>
      'الدخول بالبصمة مافيش. مسحنا الدخول المحفوظ لأسباب أمنية. سجّل دخول بالإيميل وكلمة السر.';

  @override
  String get saveAccount => 'حفظ الحساب';

  @override
  String get savedAccounts => 'الحسابات المحفوظة';

  @override
  String get savedAccountsHint => 'اضغط على حساب محفوظ لتسجيل الدخول بسرعة';

  @override
  String get removeAccount => 'حذف الحساب';

  @override
  String removeSavedAccountConfirm(Object email) {
    return 'تحذف $email؟ الدخول بالبصمة للحساب ده هيتوقف كمان.';
  }

  @override
  String get accountSaved => 'الحساب اتحفظ';

  @override
  String get accountRemoved => 'الحساب اتحذف';

  @override
  String get selectAccountType => 'اختر نوع الحساب';

  @override
  String get accountTypeDescription => 'حدد كيف ستستخدم دلوقتي';

  @override
  String get userTypeCustomer => 'عميل';

  @override
  String get userTypeCustomerDesc => 'اطلب أكلك دلوقتي';

  @override
  String get userTypeMerchant => 'تاجر';

  @override
  String get userTypeMerchantDesc => 'بيع منتجاتك مع دلوقتي';

  @override
  String get userTypeDriver => 'كابتن توصيل';

  @override
  String get userTypeDriverDesc => 'وصّل طلباتك واكسب مع دلوقتي';

  @override
  String get userTypeProvider => 'تاجر';

  @override
  String get userTypeProviderDesc => 'قدّم خدماتك باحترافية';

  @override
  String get uploadIdCard => 'رفع البطاقة الشخصية';

  @override
  String get uploadIdCardHint => 'صورة واضحة للبطاقة الشخصية';

  @override
  String get uploadTradeLicense => 'رفع الرخصة التجارية';

  @override
  String get uploadTradeLicenseHint => 'صورة واضحة للرخصة التجارية';

  @override
  String get uploadDrivingLicenseHint => 'صورة واضحة لرخصة القيادة';

  @override
  String get uploadProfilePhoto => 'رفع صورة شخصية';

  @override
  String get uploadProfilePhotoHint => 'صورة شخصية حديثة';

  @override
  String get camera => 'الكاميرا';

  @override
  String get documentsRequired =>
      'البطاقة والصورة الشخصية مطلوبتان لهذا النوع من الحسابات';

  @override
  String get verificationPendingTitle => 'الحساب قيد المراجعة';

  @override
  String get verificationPendingMessage =>
      'حسابك تحت مراجعة الإدارة، استنى شوية';

  @override
  String get verificationApproved => 'موافَق';

  @override
  String get verificationRejected => 'مرفوض';

  @override
  String get adminVerifications => 'طلبات التوثيق';

  @override
  String get verificationRequests => 'طلبات التوثيق';

  @override
  String get approve => 'موافقة';

  @override
  String get noVerificationRequests => 'مفيش طلبات توثيق معلقة';

  @override
  String get viewDocument => 'عرض المستند';

  @override
  String get confirmApproveVerification => 'هل تريد الموافقة على طلب التوثيق؟';

  @override
  String get confirmRejectVerification => 'هل تريد رفض طلب التوثيق؟';

  @override
  String get approvalSuccessful => 'تمت الموافقة على الحساب';

  @override
  String get rejectionSuccessful => 'الحساب اترفض';

  @override
  String get verificationDecisionFailed => 'حصلت مشكلة. جرّب تاني.';

  @override
  String get idCard => 'بطاقة الرقم القومي';

  @override
  String get emailConfirmationTitle => 'تحقق من بريدك الإلكتروني';

  @override
  String get emailVerifiedTitle => 'إيميلك اتفعّل';

  @override
  String get emailVerifiedBody =>
      'إيميلك اتأكد وحسابك اتفعّل في تطبيق دلوقتي. تقدر تسجّل دخول وتستخدم كل الخدمات.';

  @override
  String get emailVerifiedOk => 'حسنًا، المتابعة';

  @override
  String get emailNotConfirmed =>
      'حسابك لسه مش مفعّل. بص على إيميلك واضغط رابط التفعيل اللي بعتناه. محتاج نبعته تاني؟';

  @override
  String get resendActivationEmail => 'إعادة إرسال بريد التفعيل';

  @override
  String get documentsSectionTitle => 'أكمل توثيق حسابك';

  @override
  String get documentsSectionMessage =>
      'ارفع مستنداتك ليتم إرسال حسابك للمراجعة.';

  @override
  String get submitDocuments => 'إرسال المستندات';

  @override
  String get documentsUploaded => 'المستندات اترفعت';

  @override
  String get documentsUploadFailed => 'المستندات ماترفعتش. جرّب تاني.';

  @override
  String get selectRegion => 'اختر منطقتك';

  @override
  String get regionSearchHint => 'ابحث عن المحافظات والمراكز والقرى';

  @override
  String get regions => 'المناطق';

  @override
  String get regionSaved => 'المنطقة اتحفظت';

  @override
  String get regionSelectionFailed => 'مقدرناش نحفظ المنطقة';

  @override
  String get regionUnavailable => 'المنطقة دي مابقاش متاحة. اختار منطقة تانية.';

  @override
  String get selectPlace => 'اختار المكان ده';

  @override
  String get allOfEgypt => 'كل مصر';

  @override
  String get storefrontLocationRequired =>
      'حدد مكان متجرك على الخريطة الأول، وبعدين احفظ.';

  @override
  String get storefrontNoLocationBody =>
      'الزباين القريبين منك مش هيلاقوا متجرك. حدد مكانه على الخريطة من صفحة بيانات المتجر.';

  @override
  String get storefrontNoLocationTitle => 'متجرك لسه مالوش مكان على الخريطة';

  @override
  String get subRegionsEmpty => 'مفيش مناطق فرعية تحت المكان ده';

  @override
  String get regionDistrict => 'قسم';

  @override
  String get regionCity => 'مدينة';

  @override
  String get regionNewCity => 'مدينة جديدة';

  @override
  String get regionArea => 'منطقة';

  @override
  String get notificationToday => 'اليوم';

  @override
  String get notificationYesterday => 'أمس';

  @override
  String get notificationOlder => 'أقدم';

  @override
  String get notificationPriorityHigh => 'عالي';

  @override
  String get loadMore => 'تحميل المزيد';

  @override
  String get campaignTitle => 'الحملة';

  @override
  String get campaignNotFound => 'الحملة غير موجودة';

  @override
  String get campaignStatus => 'الحالة';

  @override
  String get campaignType => 'النوع';

  @override
  String get campaignDates => 'المواعيد';

  @override
  String get campaignDescription => 'الوصف';

  @override
  String get adminCommandCenter => 'مركز القيادة';

  @override
  String get adminMembers => 'الأعضاء';

  @override
  String get adminUsersPage => 'المستخدمون';

  @override
  String get adminMerchants => 'التجار';

  @override
  String get adminDrivers => 'السائقون';

  @override
  String get permOrdersView => 'عرض الطلبات';

  @override
  String get permOrdersManage => 'إدارة الطلبات';

  @override
  String get adminOrdersPage => 'الطلبات';

  @override
  String get adminDeliveries => 'التوصيلات';

  @override
  String get adminEscalations => 'التصعيدات';

  @override
  String get adminFinancialCenter => 'المركز المالي';

  @override
  String get adminTransactionLedger => 'دفتر المعاملات';

  @override
  String get adminWalletIntelligence => 'ذكاء المحافظ';

  @override
  String get adminServicePerformance => 'أداء الخدمة';

  @override
  String get adminServices => 'الخدمات';

  @override
  String get adminServiceCompletion => 'إنجاز الخدمة';

  @override
  String get adminSLA => 'التزام SLA';

  @override
  String get adminServicePerformancePending =>
      'بيانات أداء الخدمة قيد الانتظار';

  @override
  String get adminSLAPlaceholder => 'بيانات SLA قيد الانتظار';

  @override
  String get adminServiceCompletionPending =>
      'بيانات إنجاز الخدمة قيد الانتظار';

  @override
  String get adminAnalytics => 'التحليلات';

  @override
  String get adminPushNotifications => 'الإشعارات الفورية';

  @override
  String get adminDeliveryIntelligence => 'ذكاء التوصيل';

  @override
  String get adminMerchantIntelligence => 'ذكاء التجار';

  @override
  String get adminProviderIntelligence => 'ذكاء التجار';

  @override
  String get adminSettingsPage => 'الإعدادات';

  @override
  String get adminSettingsMenu => 'قائمة الإعدادات';

  @override
  String get adminPlatformConfig => 'إعدادات المنصة';

  @override
  String get adminMore => 'إجراءات';

  @override
  String get adminQuickActions => 'إجراءات سريعة';

  @override
  String get adminOperationsSection => 'العمليات';

  @override
  String get adminSupportSection => 'الدعم';

  @override
  String get adminFinancialSection => 'المالية';

  @override
  String get adminMarketingSection => 'التسويق';

  @override
  String get adminAdvancedSection => 'الإدارة المتقدمة';

  @override
  String get adminCollapse => 'طي قائمة الإدارة';

  @override
  String get adminExpand => 'توسيع قائمة الإدارة';

  @override
  String get adminLeadershipSection => 'القيادة';

  @override
  String get adminMembersSection => 'الأعضاء';

  @override
  String get adminPlatformSection => 'المنصة';

  @override
  String get adminAdministrationSection => 'الإدارة';

  @override
  String get adminSettingsGroupSection => 'إعدادات الإدارة';

  @override
  String get adminShellMenu => 'قائمة الإدارة';

  @override
  String get adminCommissions => 'العمولات';

  @override
  String get adminCommissionManagement => 'إدارة العمولات';

  @override
  String get adminCommissionManagementDesc =>
      'تكوين قواعد العمولات النشطة لكل نوع حساب ونوع خدمة وفئة خدمة';

  @override
  String get adminApprovals => 'الموافقات';

  @override
  String get adminApprovalsCenter => 'مركز الموافقات';

  @override
  String get adminApprovalsCenterDesc =>
      'البَت في طلبات الموافقات المعلقة: إدارة النظام، حذف الأعضاء، الجزاءات، الحملات، وتغييرات الإعدادات';

  @override
  String get adminPersonalSettings => 'الإعدادات الشخصية';

  @override
  String get adminPersonalSettingsDesc => 'تفضيلات متخزنة على الموبايل ده';

  @override
  String get adminGlobalSettings => 'إعدادات المنصة العامة';

  @override
  String get adminGlobalSettingsDesc =>
      'إعدادات على مستوى المنصة تؤثر على كل المديرين';

  @override
  String get adminLanguage => 'لغة الإدارة';

  @override
  String get adminLanguageDesc => 'مستقلة عن لغة التطبيق. العربية افتراضياً';

  @override
  String get commissionAccountGroup => 'أنواع الحسابات';

  @override
  String get commissionServiceTypeGroup => 'أنواع الخدمات';

  @override
  String get commissionServiceTypeCourier => 'كورير';

  @override
  String get commissionServiceTypeDocumentDelivery => 'توصيل مستندات';

  @override
  String get commissionServiceTypeFlowerDelivery => 'توصيل زهور';

  @override
  String get commissionServiceTypeFoodDelivery => 'توصيل طعام';

  @override
  String get commissionServiceTypeGroceryDelivery => 'توصيل بقالة';

  @override
  String get commissionServiceTypeMarketplaceDelivery => 'توصيل متجر';

  @override
  String get commissionServiceTypePackageDelivery => 'توصيل طرود';

  @override
  String get commissionServiceTypeRetailDelivery => 'توصيل تجزئة';

  @override
  String get commissionServiceTypeRide => 'مشوار';

  @override
  String get commissionServiceCategoryGroup => 'فئات الخدمات';

  @override
  String get commissionChange => 'تغيير النسبة';

  @override
  String get commissionNewRate => 'النسبة الجديدة (%)';

  @override
  String get commissionRateHint => 'نسبة بين 0 و 50';

  @override
  String get commissionSave => 'حفظ النسبة';

  @override
  String get commissionRateUpdated => 'نسبة العمولة اتحدّثت';

  @override
  String get commissionRateFailed => 'فشل تحديث نسبة العمولة';

  @override
  String get commissionEffectiveFrom => 'سارية من';

  @override
  String commissionScheduled(String rate, String date) {
    return 'مجدولة: $rate% من $date';
  }

  @override
  String get commissionNoExpiry => 'بدون تاريخ انتهاء';

  @override
  String get commissionActive => 'نشطة';

  @override
  String get commissionHistory => 'السجل';

  @override
  String get commissionAccountCustomer => 'العملاء';

  @override
  String get commissionAccountAdmin => 'موظفو المنصة';

  @override
  String get commissionAccountDriver => 'السائقون';

  @override
  String get commissionAccountProvider => 'التجار';

  @override
  String get commissionAccountMerchant => 'التجار';

  @override
  String get commissionCategoryRestaurant => 'المطاعم';

  @override
  String get commissionCategoryGrocery => 'البقالة';

  @override
  String get commissionCategoryMarketplace => 'السوق الإلكتروني';

  @override
  String get commissionCategoryPlumbing => 'السباكة';

  @override
  String get commissionCategoryElectrical => 'الكهرباء';

  @override
  String get commissionCategoryCleaning => 'التنظيف';

  @override
  String get approvalRequest => 'طلب موافقة';

  @override
  String get approvalRequests => 'طلبات الموافقة';

  @override
  String get approvalDecide => 'البَت';

  @override
  String get approveRequest => 'موافقة';

  @override
  String get rejectRequest => 'رفض';

  @override
  String get rejectionReasonHint => 'الرفض يتطلب سبباً';

  @override
  String get approvalApproved => 'تمت الموافقة';

  @override
  String get approvalRejected => 'مرفوض';

  @override
  String get approvalPending => 'معلق';

  @override
  String get approvalRequestApproved => 'تمت الموافقة على الطلب';

  @override
  String get approvalRequestRejected => 'الطلب اترفض';

  @override
  String get approvalConfirmApprove => 'توافق على الطلب ده؟';

  @override
  String get approvalConfirmReject => 'ترفض الطلب ده؟';

  @override
  String get approvalDecisionFailed => 'فشل البَت في الطلب';

  @override
  String get requestedBy => 'اتطلب بواسطة';

  @override
  String get requester => 'مقدّم الطلب';

  @override
  String get reason => 'السبب';

  @override
  String get noPendingApprovals => 'مفيش طلبات موافقة معلقة';

  @override
  String get reqTypeAdminCreate => 'إنشاء مسؤول';

  @override
  String get reqTypeAdminRole => 'تغيير دور مسؤول';

  @override
  String get reqTypeAdminRegion => 'تغيير منطقة مسؤول';

  @override
  String get reqTypeAdminSupervisor => 'تغيير المشرف';

  @override
  String get reqTypeAdminDeactivate => 'إيقاف مسؤول';

  @override
  String get reqTypeCampaign => 'موافقة حملة';

  @override
  String get reqTypeMemberBan => 'حظر عضو';

  @override
  String get reqTypeMemberDelete => 'حذف عضو';

  @override
  String get reqTypeOfferApprove => 'موافقة عرض';

  @override
  String get reqTypeOfferPublish => 'نشر عرض';

  @override
  String get reqTypeRewardConfig => 'تغيير إعدادات المكافآت';

  @override
  String get periodToday => 'اليوم';

  @override
  String get periodWeek => 'الأسبوع ده';

  @override
  String get periodMonth => 'الشهر ده';

  @override
  String get periodQuarter => 'الربع ده';

  @override
  String get periodAll => 'الكل';

  @override
  String get dashGroupPlatform => 'المنصة';

  @override
  String get dashGroupOperations => 'العمليات';

  @override
  String get dashGroupFinancial => 'المالية';

  @override
  String get dashGroupRisk => 'المخاطر';

  @override
  String get kpiTotalUsers => 'إجمالي المستخدمين';

  @override
  String get kpiActiveMerchants => 'المتاجر النشطة';

  @override
  String get kpiOnlineDrivers => 'السائقون المتصلون';

  @override
  String get kpiPendingVerification => 'التوثيقات المعلقة';

  @override
  String get kpiTotalOrders => 'إجمالي الطلبات';

  @override
  String get kpiOpenComplaints => 'الشكاوى المعلقة';

  @override
  String get kpiActiveSanctions => 'العقوبات النشطة';

  @override
  String get kpiTotalGmv => 'إجمالي GMV';

  @override
  String get kpiPlatformCommission => 'عمولة المنصة';

  @override
  String get kpiWalletLiability => 'التزام المحفظة';

  @override
  String get kpiPaymentFailures => 'فشل المدفوعات';

  @override
  String get kpiPendingWithdrawals => 'عمليات السحب المعلقة';

  @override
  String get kpiCancelledOrders => 'طلبات ملغاة';

  @override
  String get kpiPendingOrders => 'طلبات معلقة';

  @override
  String get revenueGmv => 'إجمالي GMV';

  @override
  String get revenuePlatformCommission => 'عمولة المنصة';

  @override
  String get revenueDeliveryGmv => 'GMV التوصيل';

  @override
  String get operationalAlertsTitle => 'التنبيهات التشغيلية';

  @override
  String get noOperationalAlerts => 'مفيش تنبيهات';

  @override
  String get platformHealthy => 'المنصة شغالة طبيعي';

  @override
  String get allGovernorates => 'كل المحافظات';

  @override
  String get weeksAgo => 'أسبوع';

  @override
  String get recentActivityTitle => 'النشاط الأخير';

  @override
  String get memberNotFound => 'العضو غير موجود';

  @override
  String get memberNotFoundMessage =>
      'العضو ده مش موجود، أو معندكش صلاحية توصله.';

  @override
  String get unnamed => 'غير مسمّى';

  @override
  String get onlineBadge => 'متصل';

  @override
  String lastSeenLabel(Object time) {
    return 'آخر ظهور: $time';
  }

  @override
  String get identitySection => 'الهوية';

  @override
  String get userTypeLabel => 'نوع المستخدم';

  @override
  String get avatarUrl => 'رابط الصورة الشخصية';

  @override
  String get tradeLicense => 'الرخصة التجارية';

  @override
  String get verificationSection => 'التحقق';

  @override
  String get failedToLoad => 'فشل في التحميل';

  @override
  String get noVerificationAttempts => 'مفيش محاولات تحقق';

  @override
  String get attempts => 'المحاولات';

  @override
  String get reviewedBy => 'تمت المراجعة بواسطة';

  @override
  String get approveVerification => 'الموافقة على التحقق';

  @override
  String get rejectVerification => 'رفض التحقق';

  @override
  String get approvalNote => 'ملاحظة موافقة اختيارية';

  @override
  String get rejectionReasonRequired => 'سبب الرفض *';

  @override
  String get locationSection => 'الموقع';

  @override
  String get governorate => 'المحافظة';

  @override
  String get coordinates => 'الإحداثيات';

  @override
  String get lastLocationUpdate => 'آخر تحديث للموقع';

  @override
  String get activityTimelineSection => 'الخط الزمني للنشاط';

  @override
  String get failedToLoadTimeline => 'فشل في تحميل الخط الزمني';

  @override
  String get noEventsYet => 'مفيش أحداث لسه';

  @override
  String get totalSpending => 'إجمالي الإنفاق';

  @override
  String get deliveriesSection => 'التوصيلات';

  @override
  String get merchantOrdersSection => 'طلبات المتجر';

  @override
  String get jobsSection => 'الوظائف';

  @override
  String get ordersRequestsSection => 'الطلبات والمسابقات';

  @override
  String get responseRate => 'معدل الاستجابة';

  @override
  String get completionRate => 'معدل الإنجاز';

  @override
  String get serviceArea => 'منطقة الخدمة';

  @override
  String get walletFinancialsSection => 'المحفظة والمالية';

  @override
  String get failedToLoadFinancials => 'فشل في تحميل البيانات المالية';

  @override
  String get noFinancialData => 'مفيش بيانات مالية';

  @override
  String get balance => 'الرصيد';

  @override
  String get availableStat => 'متاح';

  @override
  String get totalEarned => 'إجمالي المكاسب';

  @override
  String get withdrawnStat => 'اتسحب';

  @override
  String get commissionsStat => 'العمولات';

  @override
  String get refunds => 'المرتجعات';

  @override
  String get earningsCommissionsSection => 'المكاسب والعمولات';

  @override
  String get noEarningsData => 'مفيش بيانات مكاسب';

  @override
  String get driverNetEarningsRecent => 'صافي مكاسب آخر الرحلات';

  @override
  String get driverTripNetEarnings => 'صافي مكاسب الرحلات';

  @override
  String get driverEarningsAdjustments => 'التسويات (تصحيحات)';

  @override
  String get driverTotalEarnings => 'إجمالي المكاسب';

  @override
  String get grossEarnings => 'إجمالي المكاسب الخام';

  @override
  String get commissionRate => 'نسبة العمولة';

  @override
  String get netEarnings => 'صافي المكاسب';

  @override
  String get paid => 'مدفوع';

  @override
  String get complaintsSection => 'الشكاوى';

  @override
  String get noComplaintsFound => 'مفيش شكاوى';

  @override
  String get resolvedStat => 'اتحلّت';

  @override
  String get escalated => 'اتصعّدت';

  @override
  String get urgent => 'عاجل';

  @override
  String get latestComplaints => 'أحدث الشكاوى';

  @override
  String get noSupportConversations => 'مفيش محادثات دعم';

  @override
  String get conversations => 'المحادثات';

  @override
  String get emergencyStat => 'طوارئ';

  @override
  String get sanctionsSection => 'العقوبات';

  @override
  String get activeSanctions => 'العقوبات النشطة';

  @override
  String get issueSanction => 'إصدار عقوبة';

  @override
  String get sanctionType => 'النوع';

  @override
  String get warning => 'تحذير';

  @override
  String get fine => 'غرامة';

  @override
  String get suspension => 'إيقاف مؤقت';

  @override
  String get temporaryBan => 'حظر مؤقت';

  @override
  String get permanentBan => 'حظر دائم';

  @override
  String get enterSanctionReason => 'أدخل سبب العقوبة';

  @override
  String get issue => 'إصدار';

  @override
  String get sanctionIssued => 'العقوبة اتصدرت';

  @override
  String issuedBy(Object issuer) {
    return 'بواسطة $issuer';
  }

  @override
  String get revoke => 'إلغاء';

  @override
  String get revokeSanction => 'إلغاء العقوبة';

  @override
  String revokeQuestion(Object type) {
    return 'إلغاء $type؟';
  }

  @override
  String get enterRevocationReason => 'أدخل سبب الإلغاء';

  @override
  String get sanctionRevoked => 'العقوبة اتلغت';

  @override
  String get documentsSection => 'المستندات';

  @override
  String get documentSubmitted => 'مقدّم';

  @override
  String get adminActionsSection => 'إجراءات المسؤول';

  @override
  String get verificationDecision => 'قرار التحقق';

  @override
  String get restrictAccount => 'تقييد الحساب';

  @override
  String get suspendAccount => 'إيقاف الحساب';

  @override
  String get restoreAccount => 'استعادة الحساب';

  @override
  String actionAccountTitle(Object action) {
    return '$action الحساب';
  }

  @override
  String actionConfirmMessage(Object action) {
    return 'متأكد إنك عايز $action الحساب ده؟';
  }

  @override
  String get enterReason => 'أدخل السبب';

  @override
  String get restorationUnsupported =>
      'الاستعادة غير مدعومة عبر الواجهة؛ تواصل مع المالك لاستعادة الحساب';

  @override
  String accountActionCompleted(Object action) {
    return '$action الحساب خلص';
  }

  @override
  String failedWithError(Object error) {
    return 'فشل: $error';
  }

  @override
  String get submitDeletionRequest => 'تقديم طلب الحذف';

  @override
  String get deletionRequestSubmitted => 'طلب الحذف اتقدم للموافقة';

  @override
  String get deleteAccountMessage =>
      'ده هيوقف العضو خالص ويخفي بياناته الشخصية. وهيتقدم طلب للموافقة.';

  @override
  String memberEmailLabel(Object email) {
    return 'البريد الإلكتروني للعضو: $email';
  }

  @override
  String get allUsersSafe => 'كل مستخدمي المنصة في أمان';

  @override
  String get noCriticalAlerts => 'مفيش تنبيهات حرجة';

  @override
  String get noCriticalIssues => 'مفيش مشاكل حرجة تستدعي التدخل';

  @override
  String get timeNow => 'الآن';

  @override
  String sinceMinutes(Object count) {
    return 'منذ $count د';
  }

  @override
  String sinceHours(Object count) {
    return 'منذ $count س';
  }

  @override
  String sinceDays(Object count) {
    return 'منذ $count ي';
  }

  @override
  String get driversSection => 'السائقون';

  @override
  String get totalDrivers => 'إجمالي السائقين';

  @override
  String get verifiedStat => 'موثق';

  @override
  String get deliveryPerformance => 'أداء التوصيل';

  @override
  String get driverEarnings => 'أرباح السائقين';

  @override
  String get withdrawalsSection => 'السحوبات';

  @override
  String pendingWithdrawalsCount(Object count) {
    return '$count سحوبات معلقة';
  }

  @override
  String paidWithdrawalsCount(Object count) {
    return '$count سحوبات مدفوعة';
  }

  @override
  String get revenueSummary => 'ملخص الإيرادات';

  @override
  String get commissionRules => 'قواعد العمولة';

  @override
  String get returnsLabel => 'المرتجعات';

  @override
  String get commissionRate3 => 'عمولة 3%';

  @override
  String get realizedStat => 'محقق';

  @override
  String activeRulesCount(Object count) {
    return 'القواعد النشطة ($count)';
  }

  @override
  String get serviceBookingType => 'خدمة';

  @override
  String get amount => 'المبلغ';

  @override
  String get commissionLabel => 'العمولة';

  @override
  String get netLabel => 'صافي';

  @override
  String get totalLiability => 'إجمالي المسؤولية';

  @override
  String get merchantsByType => 'التجار حسب النوع';

  @override
  String get providersByCategory => 'التجار حسب التصنيف';

  @override
  String get bookingsByCategory => 'الحجوزات حسب التصنيف';

  @override
  String get typeLabel => 'النوع';

  @override
  String get statusLabel => 'الحالة';

  @override
  String get completedDeliveries => 'توصيلات مكتملة';

  @override
  String get pendingDeliveries => 'توصيلات معلقة';

  @override
  String get cancelledDeliveries => 'توصيلات ملغاة';

  @override
  String get deliveryGmv => 'إجمالي GMV للتوصيل';

  @override
  String get pendingWithdrawalsAmount => 'المبلغ المعلق للسحب';

  @override
  String get paidWithdrawalsAmount => 'المبلغ المدفوع للسحب';

  @override
  String get status => 'الحالة';

  @override
  String get region => 'المنطقة';

  @override
  String get history => 'السجل';

  @override
  String get lastSeen => 'آخر ظهور';

  @override
  String get reasonRequired => 'السبب *';

  @override
  String get restrict => 'تقييد';

  @override
  String get restore => 'استعادة';

  @override
  String get submitted => 'مقدم';

  @override
  String get activeStat => 'نشط';

  @override
  String expiresIn(Object expiry) {
    return 'ينتهي $expiry';
  }

  @override
  String get onlineStat => 'متصلون';

  @override
  String get pendingStat => 'معلقون';

  @override
  String get unverified => 'غير موثق';

  @override
  String get newest => 'الأحدث';

  @override
  String get oldest => 'الأقدم';

  @override
  String get applyFilters => 'تطبيق الفلاتر';

  @override
  String get failedToLoadMembers => 'فشل في تحميل الأعضاء';

  @override
  String get tryAdjustingSearch => 'حاول تعديل البحث أو الفلاتر.';

  @override
  String get memberProfile => 'الملف الشخصي للعضو';

  @override
  String get sanctionTypeLabel => 'نوع العقوبة';

  @override
  String get durationDays => 'المدة (أيام)';

  @override
  String get contact => 'التواصل';

  @override
  String roleValueLabel(Object role) {
    return 'الدور: $role';
  }

  @override
  String get noActiveSanctions => 'مفيش عقوبات نشطة';

  @override
  String get timeline => 'الخط الزمني';

  @override
  String get memberOperationsCenter => 'مركز عمليات الأعضاء';

  @override
  String get selectMemberHint => 'اختر عضواً لعرض التفاصيل';

  @override
  String get allRoles => 'كل الأدوار';

  @override
  String get nameLabel => 'الاسم';

  @override
  String get retryLabel => 'جرّب تاني';

  @override
  String failedToIssueSanction(Object error) {
    return 'فشل في إصدار العقوبة: $error';
  }

  @override
  String failedToRevoke(Object error) {
    return 'فشل في إلغاء العقوبة: $error';
  }

  @override
  String get amountDollars => 'المبلغ (\$)';

  @override
  String get homeServiceCategoryPlumbing => 'سباكة';

  @override
  String get homeServiceCategoryElectrical => 'كهرباء';

  @override
  String get homeServiceCategoryCarpentry => 'نجارة';

  @override
  String get homeServiceCategoryACMaintenance => 'صيانة تكييف';

  @override
  String get homeServiceCategoryPainting => 'دهان';

  @override
  String get homeServiceCategoryCleaning => 'تنظيف';

  @override
  String get homeServiceCategoryPestControl => 'مكافحة حشرات';

  @override
  String get homeServiceCategoryApplianceRepair => 'إصلاح أجهزة';

  @override
  String get homeServiceCategoryOther => 'خدمات أخرى';

  @override
  String get bookingSentSuccessfully => 'الحجز اتبعت';

  @override
  String get bookingErrorTryAgain => 'حصلت مشكلة. جرّب تاني.';

  @override
  String get chooseServiceProvider => 'اختر التاجر';

  @override
  String get errorTitle => 'خطأ';

  @override
  String get failedToLoadProviders => 'مقدرناش نحمّل مزودي الخدمات';

  @override
  String get noProvidersAvailable => 'مفيش مزودي خدمات';

  @override
  String get noAvailableProviders => 'مفيش تجار متاحين';

  @override
  String get dateAndTimeOfBooking => 'تاريخ ووقت الحجز';

  @override
  String get problemDescription => 'وصف المشكلة';

  @override
  String get explainProblemDetail => 'اشرح المشكلة بالتفصيل...';

  @override
  String get additionalNotesOptional => 'ملاحظات إضافية (اختياري)';

  @override
  String get confirmBooking => 'تأكيد الحجز';

  @override
  String get deleteAccountDirectMessage =>
      'بصفتك المالك، الحساب ده هيتحذف خالص.';

  @override
  String get deleteNow => 'حذف الآن';

  @override
  String get memberDeletedSuccessfully => 'الحساب اتحذف';

  @override
  String ownerPermanentDeleteConfirm(Object name) {
    return 'العضو $name هيتحذف من المنصة خالص ومش هيرجع. الخطوة دي مش هينفع ترجّعها.';
  }

  @override
  String get profileUpdated => 'بياناتك اتحدّثت';

  @override
  String get verificationDecisionSuccessful => 'قرار التوثيق اتاخد';

  @override
  String get adminProfile => 'ملف المسؤول';

  @override
  String get adminEarnings => 'أرباحي';

  @override
  String get adminEarningsDesc => 'الدخل اللي بتكسبه من المنطقة اللي بتديرها';

  @override
  String get adminRole => 'الدور';

  @override
  String get adminPosition => 'المنصب';

  @override
  String get adminAssignedRegion => 'المنطقة المخصصة';

  @override
  String get totalEarnings => 'إجمالي الأرباح';

  @override
  String get platformRevenueShare => 'نسبة إيرادات المنصة';

  @override
  String get regionPerformance => 'أداء المنطقة';

  @override
  String get assignSubAdmin => 'تعيين مسؤول فرعي';

  @override
  String get revokePermission => 'إلغاء صلاحية';

  @override
  String get grantPermission => 'منح صلاحية';

  @override
  String get permissionNeedsAdminRoleFirst =>
      'اختار دور إداري الأول (الخطوة 1). الصلاحيات مش بتتمنح لعضو غير إداري أوتوماتيك.';

  @override
  String get permissionGrantNeedsAdminRoleHint =>
      'إضافة صلاحية جديدة محتاجة دور إداري الأول (الخطوة 1). الصلاحيات الموجودة تقدر تشيلها.';

  @override
  String get permissionDelegation => 'تفويض الصلاحيات';

  @override
  String get deletionApprovalPending => 'موافقة الحذف معلقة';

  @override
  String get approveDeletion => 'الموافقة على الحذف';

  @override
  String get rejectDeletion => 'رفض الحذف';

  @override
  String get deletionApproved => 'تمت الموافقة على الحذف';

  @override
  String get deletionRejected => 'الحذف اترفض';

  @override
  String get pendingDeletions => 'طلبات الحذف المعلقة';

  @override
  String get ownerFullAccess => 'صلاحيات كاملة (المالك)';

  @override
  String get governorateAdmin => 'مسؤول محافظة';

  @override
  String get centerAdmin => 'مسؤول مركز';

  @override
  String get villageAdmin => 'مسؤول قرية';

  @override
  String get countryAdmin => 'مسؤول الدولة';

  @override
  String get regionGovernorate => 'محافظة';

  @override
  String get regionCenter => 'مركز';

  @override
  String get regionVillage => 'قرية';

  @override
  String get regionEzba => 'عزبة';

  @override
  String get regionNagaa => 'نجع';

  @override
  String get regionCountry => 'دولة';

  @override
  String get assignRegion => 'تعيين منطقة';

  @override
  String get selectGovernorate => 'اختر المحافظة';

  @override
  String get selectCenter => 'اختر المركز';

  @override
  String get selectVillage => 'اختر القرية';

  @override
  String get noAdmins => 'مفيش مشرفين';

  @override
  String get noPendingDeletions => 'مفيش طلبات حذف معلقة';

  @override
  String get allCaughtUp => 'كل شيء محدّث!';

  @override
  String get deviceUnlockTitle => 'فتح التطبيق';

  @override
  String get deviceUnlockSubtitle =>
      'سجّل الدخول ببصمتك أو رمز الجهاز أو الوجه';

  @override
  String get deviceUnlockAction => 'فتح';

  @override
  String get deviceUnlockAnotherAccount => 'استخدام حساب آخر';

  @override
  String get deviceUnlockFailed => 'مقدرناش نفتح. جرّب تاني';

  @override
  String get deviceUnlockLockedOut =>
      'محاولات الجهاز تجاوزت الحد، استخدم كلمة المرور';

  @override
  String get deviceUnlockNotEnrolled => 'مفيش بصمة أو رمز متسجل على الموبايل';

  @override
  String get deviceUnlockStale =>
      'بيانات الحساب المحفوظة غير صحيحة، سجّل الدخول بكلمة المرور';

  @override
  String get deviceUnlockSignOutFailed =>
      'معرفناش نسجّل خروجك من التليفون ده. جرّب تاني، ولو فضل كده اقفل التطبيق وافتحه.';

  @override
  String get adminMgmtList => 'إدارة المشرفين';

  @override
  String get adminMgmtRefresh => 'تحديث';

  @override
  String get adminMgmtCreate => 'إنشاء مشرف';

  @override
  String get adminMgmtSearch => 'بحث عن مشرف...';

  @override
  String get adminMgmtFilterRole => 'الدور';

  @override
  String get adminMgmtFilterStatus => 'الحالة';

  @override
  String get adminMgmtFilterRegion => 'المنطقة';

  @override
  String get adminMgmtAll => 'الكل';

  @override
  String get adminMgmtRoleOwner => 'مالك';

  @override
  String get adminMgmtRoleAdmin => 'مشرف';

  @override
  String get adminMgmtRoleCountryAdmin => 'مشرف دولة';

  @override
  String get adminMgmtRoleGovernorateAdmin => 'مشرف محافظة';

  @override
  String get adminMgmtRoleCenterAdmin => 'مشرف مركز';

  @override
  String get adminMgmtRoleVillageAdmin => 'مشرف قرية';

  @override
  String get adminMgmtVerificationGrantOwnerOnly =>
      'المشرف ده عنده صلاحية منح التوثيق. المالك بس يقدر يخفض رتبته أو يوقف حسابه.';

  @override
  String get adminMgmtPermSearch => 'ابحث في الصلاحيات...';

  @override
  String get adminOwnerCheckFailed =>
      'تعذّر التحقق مما إذا كنت المالك. لا تُعرض الصلاحيات الخاصة بالمالك حتى ينجح التحقق من المالك؛ أما الإجراءات الأخرى فيتم التحقق منها عند محاولتك تنفيذها.';

  @override
  String get adminPromoteRegionRequired =>
      'اختر منطقة أولاً — المشرف بدون منطقة يكون بلا نطاق.';

  @override
  String get adminPromotePermsLoadFailed =>
      'مقدرناش نحمّل الصلاحيات الحالية. جرّب تاني قبل الحفظ.';

  @override
  String get adminForbiddenTitle => 'غير مسموح';

  @override
  String get adminForbiddenBody => 'معندكش صلاحية تفتح القسم ده.';

  @override
  String get adminMgmtListCapHint =>
      'بنعرض أول 200 أدمن. استخدم البحث عشان توصل للباقي.';

  @override
  String get adminWalletConfirmTitle => 'تأكيد التحويل';

  @override
  String get adminWalletLookupFirst => 'ابحث عن صاحب الحساب أولاً، ثم أكّد.';

  @override
  String adminWalletConfirmBody(String amount, String holder, String balance) {
    return 'تطبيق $amount على محفظة $holder؟ سيصبح الرصيد الجديد $balance.';
  }

  @override
  String get adminWalletInsufficientBalance =>
      'الخصم ده أكبر من الرصيد الحالي، فهيترفض.';

  @override
  String get adminWalletLookupForbidden =>
      'المالك فقط يمكنه البحث عن أصحاب المحافظ.';

  @override
  String get adminWalletAccountNotFound => 'مفيش حساب بالمعرّف ده.';

  @override
  String get memberRestoreSuccess => 'تمت استعادة الحساب';

  @override
  String get memberRestoreFailed => 'تعذّرت استعادة الحساب';

  @override
  String get adminMgmtStatusActive => 'نشط';

  @override
  String get adminMgmtStatusInactive => 'غير نشط';

  @override
  String get adminMgmtSortCreated => 'الأحدث';

  @override
  String get adminMgmtSortName => 'الاسم';

  @override
  String get adminMgmtSortRole => 'الدور';

  @override
  String get adminMgmtRegion => 'المنطقة';

  @override
  String get adminMgmtUnknown => 'غير معروف';

  @override
  String get adminMgmtPage => 'صفحة';

  @override
  String get adminMgmtNoAdmins => 'مفيش مشرفون';

  @override
  String get adminMgmtFailed => 'فشلت العملية';

  @override
  String get adminMgmtCreateTitle => 'إنشاء حساب مشرف';

  @override
  String get adminMgmtFullName => 'الاسم الكامل';

  @override
  String get adminMgmtEmail => 'البريد الإلكتروني';

  @override
  String get adminMgmtFullNameRequired => 'الاسم الكامل مطلوب';

  @override
  String get adminMgmtEmailInvalid => 'أدخل بريدًا صالحًا';

  @override
  String get adminMgmtPassword => 'كلمة المرور';

  @override
  String get adminMgmtPasswordHint => '8 أحرف على الأقل';

  @override
  String get adminMgmtSelectSupervisor => 'اختر المشرف';

  @override
  String get adminMgmtSelectRegion => 'اختر المنطقة';

  @override
  String get adminMgmtNone => 'لا شيء';

  @override
  String get adminMgmtCancel => 'إلغاء';

  @override
  String get adminMgmtCreateSuccess => 'حساب المشرف اتعمل';

  @override
  String get adminMgmtProfile => 'ملف المشرف';

  @override
  String get adminMgmtIdentity => 'الهوية';

  @override
  String get adminMgmtAccountStatus => 'حالة الحساب';

  @override
  String get adminMgmtLastActivity => 'آخر نشاط';

  @override
  String get adminMgmtNotTracked => 'غير متتبع';

  @override
  String get adminMgmtHierarchy => 'التدرج الإداري';

  @override
  String get adminMgmtSupervisor => 'المشرف';

  @override
  String get adminMgmtChangeSupervisor => 'تغيير المشرف';

  @override
  String get adminMgmtRegionScope => 'النطاق الإقليمي';

  @override
  String get adminMgmtScopeSelf => 'الذات فقط';

  @override
  String get adminMgmtScopeDescendants => 'الذات والفروع';

  @override
  String get adminMgmtAssignRegion => 'تعيين منطقة';

  @override
  String get adminMgmtPermissions => 'الصلاحيات';

  @override
  String get adminMgmtEffective => 'الصلاحيات الفعالة';

  @override
  String get adminMgmtGranted => 'ممنوحة صراحة';

  @override
  String get adminMgmtGrant => 'منح';

  @override
  String get adminMgmtRevoke => 'سحب';

  @override
  String get adminMgmtAudit => 'سجل التدقيق';

  @override
  String get adminMgmtNoAudit => 'مفيش سجل تدقيق';

  @override
  String get adminMgmtDeactivate => 'إلغاء التفعيل';

  @override
  String get adminMgmtReactivate => 'إعادة التفعيل';

  @override
  String get adminMgmtConfirm => 'تأكيد';

  @override
  String get adminMgmtReason => 'السبب';

  @override
  String get adminMgmtReasonHint => 'اكتب سبب الإجراء ده';

  @override
  String get adminMgmtId => 'المعرف';

  @override
  String get adminMgmtStatus => 'الحالة';

  @override
  String get adminMgmtScope => 'النطاق';

  @override
  String get adminMgmtNotFound => 'المشرف غير موجود';

  @override
  String get adminMgmtAssignRole => 'تعيين الدور';

  @override
  String get adminMgmtSelectRole => 'اختر الدور';

  @override
  String get adminMgmtRoleUpdated => 'الدور اتحدّث';

  @override
  String get adminMgmtGrantedUpdated => 'الصلاحيات اتحدّثت';

  @override
  String get adminMgmtNoGrants => 'مفيش صلاحيات ممنوحة للسحب';

  @override
  String get adminMgmtRole => 'الدور';

  @override
  String get adminMgmtRoleLabel => 'الدور';

  @override
  String get adminMgmtCreatedAt => 'تاريخ الإنشاء';

  @override
  String get adminMgmtActions => 'الإجراءات';

  @override
  String get adminMgmtDeactivated => 'المشرف اتوقف تفعيله';

  @override
  String get adminMgmtReactivated => 'المشرف رجع شغال';

  @override
  String get adminMgmtSupervisorUpdated => 'المشرف اتحدّث';

  @override
  String get adminMgmtRegionUpdated => 'المنطقة اتحدّثت';

  @override
  String get bookingSubmitted => 'الحجز اتبعت';

  @override
  String get bookingErrorRetry => 'حصلت مشكلة. جرّب تاني.';

  @override
  String get reservations => 'الحجوزات';

  @override
  String get reset => 'إعادة تعيين';

  @override
  String get signOut => 'تسجيل الخروج';

  @override
  String get image => 'صورة';

  @override
  String get nameAr => 'الاسم (عربي)';

  @override
  String get nameEn => 'الاسم (إنجليزي)';

  @override
  String get sortOrder => 'ترتيب الفرز';

  @override
  String get actions => 'إجراءات';

  @override
  String get complete => 'إكمال';

  @override
  String get upload => 'رفع';

  @override
  String get uploading => 'بنرفع…';

  @override
  String get descendants => 'الفروع';

  @override
  String get self => 'نفسه';

  @override
  String get userApproved => 'تمت الموافقة على المستخدم بنجاح';

  @override
  String get userRejected => 'المستخدم اترفض';

  @override
  String get adminAssigned => 'المشرف اتعيّن';

  @override
  String get auditResourceServiceCategory => 'فئة الخدمة';

  @override
  String get auditCommissionRateUpdated => 'تحديث نسبة العمولة';

  @override
  String get walletTxCredit => 'شحن';

  @override
  String get walletTxDebit => 'خصم';

  @override
  String get roleUpdated => 'الدور اتحدّث';

  @override
  String get addCategory => 'إضافة فئة';

  @override
  String get deleteCategory => 'حذف الفئة';

  @override
  String deleteCategoryConfirm(Object name) {
    return 'حذف \"$name\"؟ لا يمكن التراجع.';
  }

  @override
  String get adminCategories => 'التصنيفات';

  @override
  String get adminCategoriesSubtitle =>
      'إدارة تصنيفات المتجر والصور وترتيب العرض';

  @override
  String get adminCategoriesEmpty => 'مفيش تصنيفات لسه';

  @override
  String get adminCategoriesEmptyHint => 'أضف أول تصنيف للبدء';

  @override
  String get adminHomeServiceCategories => 'تصنيفات خدمات المنزل';

  @override
  String get adminHomeServiceCategoriesEmpty => 'مفيش تصنيفات خدمات منزل لسه';

  @override
  String get adminVerificationsSubtitle =>
      'مراجعة الموافقة على تسجيلات التجار والمناديب أو رفضها';

  @override
  String get adminVerificationsEmpty => 'مفيش طلبات قيد الانتظار';

  @override
  String adminPendingCount(Object count) {
    return '$count قيد الانتظار';
  }

  @override
  String get editCategory => 'تعديل التصنيف';

  @override
  String get uploadImage => 'رفع صورة';

  @override
  String get removeImage => 'إزالة الصورة';

  @override
  String get cancelReservationConfirm => 'متأكد إنك تلغي الحجز ده؟';

  @override
  String get add => 'إضافة';

  @override
  String get documentUploaded => 'المستند اترفع';

  @override
  String get sequence => 'الترتيب';

  @override
  String errorOccurred(Object error) {
    return 'خطأ: $error';
  }

  @override
  String get todayRides => 'توصيلات اليوم';

  @override
  String get noActiveTrip => 'مفيش توصيلة نشطة';

  @override
  String get completedTrips => 'التوصيلات المكتملة';

  @override
  String get kpiActiveDeliveries => 'التوصيلات النشطة';

  @override
  String get driverDuringTrip => 'أثناء التوصيل';

  @override
  String get beforeTrip => 'قبل التوصيل';

  @override
  String get afterTrip => 'بعد التوصيل';

  @override
  String get duringTrip => 'أثناء التوصيل';

  @override
  String get beforeTripInstructions =>
      'اتأكد من عنوان الالتقاط. راجع عناصر الطلب.';

  @override
  String get afterTripInstructions => 'أكّد إن التوصيل خلص. واجمع التقييم.';

  @override
  String get duringTripInstructions => 'اتبع المسار. أبلغ العميل بالمستجدات.';

  @override
  String get notifyOnRide => 'إشعار عند التوصيل';

  @override
  String get notifyOnRideDescription =>
      'أبلغ جهات الاتصال الموثوقة عند بدء التوصيل';

  @override
  String get autoShareTrip => 'مشاركة التوصيل تلقائياً';

  @override
  String get autoShareTripDescription =>
      'شارك التوصيل المباشر تلقائياً مع جهات الاتصال الموثوقة';

  @override
  String get availability => 'التوفر';

  @override
  String get customersCanPlaceOrders => 'يمكن للعملاء تقديم الطلبات';

  @override
  String get temporarilyUnavailable => 'مش متاح دلوقتي';

  @override
  String get storeOpenForBusiness => 'المتجر مفتوح للعمل';

  @override
  String get availabilityHint =>
      'أوقف التشغيل لتطبيق إغلاق مؤقت. الخادم هو المصدر الموثوق.';

  @override
  String get weeklySchedule => 'الجدول الأسبوعي';

  @override
  String get noScheduleSet => 'مفيش جدول متحدد';

  @override
  String get configureWorkingHours => 'اضبط ساعات العمل من إعدادات التاجر.';

  @override
  String get pendingReview => 'قيد المراجعة';

  @override
  String get notSubmitted => 'لسه ماتقدمش';

  @override
  String get reapply => 'إعادة التقديم';

  @override
  String get choose => 'اختيار';

  @override
  String get notUploaded => 'لسه ماترفعش';

  @override
  String get documentsSubmittedForReview => 'المستندات اتقدمت للمراجعة';

  @override
  String uploadedForReview(Object label) {
    return '$label اترفعت للمراجعة';
  }

  @override
  String get replace => 'استبدال';

  @override
  String get license => 'رخصة مهنية';

  @override
  String get certification => 'شهادة';

  @override
  String get docPreview => 'معاينة المستند';

  @override
  String docRemoved(Object label) {
    return '$label تمت الإزالة';
  }

  @override
  String get financialCenter => 'المركز المالي';

  @override
  String get walletBalance => 'رصيد المحفظة';

  @override
  String get commission => 'العمولة';

  @override
  String get noTransactionsYet => 'مفيش معاملات لسه.';

  @override
  String get pleaseLogInFinances => 'سجّل دخول عشان تشوف فلوسك.';

  @override
  String get topUpAccount => 'شحن حساب';

  @override
  String get accountId => 'معرف الحساب';

  @override
  String get accountType => 'نوع الحساب';

  @override
  String get provider => 'التاجر';

  @override
  String get providerAdminLabel => 'تاجر (خدمات)';

  @override
  String get note => 'ملاحظة';

  @override
  String get directTopupSuccess => 'الحساب اتشحن';

  @override
  String directTopupFailed(Object reason) {
    return 'فشل الشحن: $reason';
  }

  @override
  String get accountIdRequired => 'معرف الحساب مطلوب';

  @override
  String get requestTopUp => 'طلب تعبئة';

  @override
  String get noTopUpRequests => 'مفيش طلبات تعبئة لسه.';

  @override
  String topUpRequestCreated(Object code) {
    return 'طلب تعبئة: $code';
  }

  @override
  String get submitRequest => 'إرسال الطلب';

  @override
  String get pendingTopups => 'طلبات تعبئة معلقة';

  @override
  String get graceLabel => 'فترة السماح';

  @override
  String graceUsed(Object limit, Object remaining, Object used) {
    return 'مستخدم $used / الحد $limit ($remaining متبقٍ)';
  }

  @override
  String get topUpHistory => 'سجل التعبئة';

  @override
  String get transferReference => 'مرجع التحويل (اختياري)';

  @override
  String get messageOptional => 'رسالة (اختياري)';

  @override
  String get paymentBankTransfer => 'تحويل بنكي';

  @override
  String get paymentInstapay => 'انستا باي';

  @override
  String get paymentVodafoneCash => 'فودافون كاش';

  @override
  String get paymentWallet => 'المحفظة';

  @override
  String get walletPaymentFailed => 'رصيد المحفظة مش كافي، اشحن الأول';

  @override
  String get paymentCash => 'كاش';

  @override
  String get proofOfPayment => 'إثبات التحويل';

  @override
  String get tapToAddProof => 'اضغط لإرفاق إثبات التحويل';

  @override
  String get changeProof => 'تغيير الإثبات';

  @override
  String get verification => 'التحقق';

  @override
  String get identity => 'الهوية';

  @override
  String get exitAppTitle => 'الخروج من التطبيق';

  @override
  String get exitAppConfirm => 'هل أنت متأكد أنك تريد الخروج من التطبيق؟';

  @override
  String get exitApp => 'خروج';

  @override
  String get stayInApp => 'البقاء في المنصة';

  @override
  String get serviceOther => 'أخرى';

  @override
  String get noRequestsYet => 'مفيش طلبات لسه';

  @override
  String get adminStartReview => 'بدء المراجعة';

  @override
  String get statusPending => 'قيد الانتظار';

  @override
  String get statusReviewing => 'قيد المراجعة';

  @override
  String get statusApproved => 'موافق عليه';

  @override
  String get statusRejected => 'مرفوض';

  @override
  String get statusCompleted => 'مكتمل';

  @override
  String get statusCancelled => 'ملغي';

  @override
  String get pickupAddress => 'عنوان الاستلام';

  @override
  String get dropoffAddress => 'عنوان التسليم';

  @override
  String get myRequests => 'طلباتي';

  @override
  String get noProvidersFound => 'مفيش مزودي خدمات';

  @override
  String get noProvidersNearby =>
      'مفيش مزودي خدمات بالقرب منك. جرّب نطاقاً أكبر أو عد لاحقاً';

  @override
  String get searchRadius => 'نطاق البحث';

  @override
  String get perHour => '/ ساعة';

  @override
  String get scheduledTime => 'الوقت المسبق (اختياري)';

  @override
  String get openInMaps => 'فتح في الخرائط';

  @override
  String get chooseDateTime => 'اختر التاريخ والوقت';

  @override
  String get editScheduleTime => 'تعديل';

  @override
  String get placeAndMap => 'المكان والخريطة';

  @override
  String get openInMapsHint => 'عرض موقع سيارة الكابتن على الخريطة';

  @override
  String get fillRequiredFields => 'كمّل كل الحقول المطلوبة';

  @override
  String get enterPickupHint => 'مثال: 15 شارع طلعت حرب، وسط البلد';

  @override
  String get enterDropoffHint => 'مثال: التجمع الخامس، القاهرة الجديدة';

  @override
  String get enterPhoneHint => 'مثال: 01012345678';

  @override
  String get enterNoteHint => 'ملاحظة اختيارية للسائق';

  @override
  String get seatsLabel => 'مقاعد';

  @override
  String get rateProvider => 'قيّم التاجر';

  @override
  String get rateService => 'قيم الخدمة';

  @override
  String get rateUs => 'قيمنا';

  @override
  String get moderationSection => 'الإشراف على المحتوى';

  @override
  String get adminReviewsModeration => 'إدارة المراجعات';

  @override
  String get merchantReviews => 'تقييمات المتاجر';

  @override
  String get serviceReviews => 'تقييمات الخدمات';

  @override
  String get deleteReviewAction => 'حذف التقييم';

  @override
  String get confirmDeleteReview => 'متأكد إنك تحذف التقييم والتعليق ده خالص؟';

  @override
  String get deleteMerchant => 'حذف المتجر';

  @override
  String get confirmDeleteMerchant =>
      'حذف المتجر سيحذف كل منتجاته وتقييماته نهائيًا. متابعة؟';

  @override
  String get demoShop => 'متجر تجريبي';

  @override
  String get markDemoShop => 'تعليم كمتجر تجريبي';

  @override
  String get unmarkDemoShop => 'إلغاء التعليم كمتجر تجريبي';

  @override
  String get purgeDemoShop => 'حذف المتجر التجريبي نهائيًا';

  @override
  String get purgeDemoShopConfirm =>
      'ده هيتحذف المحل خالص وكل اللي تحته: المنتجات والطلبات والرحلات والتقييمات والمدفوعات وقيود الحسابات. مش هينفع ترجّع ده. اكتب اسم المحل تحت عشان تأكد.';

  @override
  String get purgeDemoShopTypeName => 'اكتب اسم المتجر';

  @override
  String get demoShopPurged => 'المحل التجريبي اتحذف خالص';

  @override
  String get demoShopPurgeFailed => 'تعذّر حذف المتجر التجريبي';

  @override
  String get demoShopMarked => 'اتعلّم كمحل تجريبي';

  @override
  String get demoShopUnmarked => 'اتشال عنه إنه محل تجريبي';

  @override
  String get deleted => 'اتحذف';

  @override
  String get deleteFailed => 'مقدرناش نحذف. جرّب تاني';

  @override
  String get deleteSoftFailed =>
      'مش هينفع يتحذف خالص عشان مربوط بطلبات قديمة، فاتخفى';

  @override
  String get checkForUpdate => 'البحث عن تحديث';

  @override
  String get checkingForUpdate => 'بندوّر على تحديث…';

  @override
  String get youAreUpToDate => 'أنت على أحدث إصدار';

  @override
  String get updateAvailableNow => 'يتوفر إصدار أحدث';

  @override
  String get serviceCategoryDoctor => 'حجز دكتور';

  @override
  String get serviceCategoryNurse => 'ممرض';

  @override
  String get serviceCategoryTeacher => 'مدرسين';

  @override
  String get serviceCategoryBarber => 'حجز حلاق';

  @override
  String get serviceCategoryPlumbing => 'سباكة';

  @override
  String get serviceCategoryElectrical => 'كهرباء';

  @override
  String get serviceCategoryCarpentry => 'نجارة';

  @override
  String get serviceCategoryPainting => 'دهان';

  @override
  String get serviceCategoryCleaning => 'تنظيف';

  @override
  String get serviceCategoryAcMaintenance => 'صيانة تكييف';

  @override
  String get serviceCategoryPipeChange => 'تغيير أنبوبة';

  @override
  String get serviceCategoryPlastering => 'نقاشة';

  @override
  String get serviceCategoryCarpetCleaning => 'غسيل السجاد';

  @override
  String get serviceCategoryDishRepair => 'إصلاح الدش';

  @override
  String get serviceCategoryPestControl => 'مكافحة حشرات';

  @override
  String get serviceCategoryApplianceRepair => 'إصلاح أجهزة';

  @override
  String get selectAll => 'اختيار الكل';

  @override
  String selectedCount(int count) {
    return '$count مختارة';
  }

  @override
  String get adminManagementMode => 'وضع الإدارة';

  @override
  String get inventory => 'المخزون';

  @override
  String get noInventoryItems => 'مفيش مخزون لسه';

  @override
  String get noInventoryItemsDescription =>
      'أضف منتجات وحدد كمياتها لبدء تتبع المخزون.';

  @override
  String get products => 'المنتجات';

  @override
  String get lowStock => 'مخزون منخفض';

  @override
  String get stockQuantity => 'الكمية';

  @override
  String get lowStockThreshold => 'تنبيه عند وصول الكمية إلى';

  @override
  String get availableLabel => 'متاح';

  @override
  String get noMerchantAccount => 'مفيش حساب محل';

  @override
  String get noMerchantAccountDescription => 'الحساب ده مش مربوط بمحل لسه.';

  @override
  String get refresh => 'تحديث';

  @override
  String get storefront => 'بيانات المتجر';

  @override
  String get storeIdentity => 'هوية المتجر';

  @override
  String get storeName => 'اسم المتجر';

  @override
  String get logoUrl => 'رابط الشعار';

  @override
  String get deliveryPolicy => 'سياسة التوصيل';

  @override
  String get storefrontAdminManaged =>
      'سعر التوصيل والحد الأدنى ووقت التوصيل وتصنيف المتجر تضبطها الإدارة.';

  @override
  String get deliveryTimeMinutes => 'مدة التوصيل (دقائق)';

  @override
  String get openAlerts => 'مفتوحة';

  @override
  String get markResolved => 'اتحلّت';

  @override
  String get dismiss => 'تجاهل';

  @override
  String get auditLog => 'سجل التدقيق';

  @override
  String get noAuditEntries => 'مفيش سجلات';

  @override
  String get noAuditEntriesDescription => 'ستظهر هنا الإجراءات الإدارية.';

  @override
  String get searchAudit => 'ابحث في الإجراءات أو الموارد';

  @override
  String get assignToMe => 'إسناد إليّ';

  @override
  String get complaintAssignedToYou => 'الشكوى اتحوّلت لك.';

  @override
  String get bookings => 'حجز';

  @override
  String get slaCompliance => 'مستوى الخدمة';

  @override
  String get deliveryRides => 'الرحلات';

  @override
  String get deliveryDetails => 'تفاصيل التوصيل';

  @override
  String get otpPrompt => 'ادخل رمز التأكيد';

  @override
  String get arriveAtPickup => 'وصلت لنقطة الاستلام';

  @override
  String get startDelivery => 'بدء التوصيل';

  @override
  String get completeDelivery => 'خلّص التوصيل';

  @override
  String get orderNotFound => 'الطلب غير موجود';

  @override
  String get items => 'العناصر';

  @override
  String get fare => 'الأجرة';

  @override
  String expectedMinutes(Object minutes) {
    return '$minutes دقيقة';
  }

  @override
  String expectedKm(Object km) {
    return '$km كم';
  }

  @override
  String get selectServiceProvider => 'اختر مزود الخدمة';

  @override
  String get noProvidersDescription => 'جرّب تغيير التاريخ أو الوقت.';

  @override
  String get bookingDateTime => 'تاريخ ووقت الحجز';

  @override
  String get problemDescriptionHint => 'اشرح المشكلة بالتفصيل...';

  @override
  String get additionalNotes => 'ملاحظات إضافية (اختياري)';

  @override
  String get submitSettlement => 'طلب تسوية';

  @override
  String get instapay => 'إنستا باي';

  @override
  String get settlementSubmitted => 'طلب التسوية اتبعت';

  @override
  String get settlements => 'التسويات';

  @override
  String get addPlatformReceivingAccount => 'إضافة حساب استلام للمنصة';

  @override
  String get receivingAccountAdded => 'تمت إضافة حساب الاستلام';

  @override
  String get addReceivingWallet => 'إضافة محفظة استلام';

  @override
  String get receivingWalletAdded => 'تمت إضافة محفظة الاستلام';

  @override
  String get receivingAccounts => 'حسابات الاستلام';

  @override
  String get globalFinancialAudit => 'التدقيق المالي الشامل';

  @override
  String get byRegion => 'حسب المنطقة';

  @override
  String get recentCollections => 'التحصيلات الأخيرة';

  @override
  String get recentSettlements => 'التسويات الأخيرة';

  @override
  String get graceLimitUpdated => 'حد المهلة اتحدّث';

  @override
  String get graceManagement => 'إدارة المهلة';

  @override
  String get fetch => 'جلب';

  @override
  String get updateGraceLimit => 'تحديث حد المهلة';

  @override
  String get regionalCollections => 'التحصيلات الإقليمية';

  @override
  String get settlementApproved => 'تمت الموافقة على التسوية';

  @override
  String get settlementRejected => 'التسوية اترفضت';

  @override
  String get confirmApprove => 'موافقة';

  @override
  String get confirmReject => 'رفض';

  @override
  String get areYouSure => 'هل أنت متأكد؟';

  @override
  String get topupApproved => 'تمت الموافقة على الشحن';

  @override
  String get topupRejected => 'الشحن اترفض';

  @override
  String get rejectReason => 'سبب الرفض';

  @override
  String get reviewedByAdmin => 'تمت المراجعة من قبل الإدارة';

  @override
  String topupConfirmBody(Object amount, Object symbol) {
    return 'الموافقة على شحن بمبلغ $amount $symbol؟ سيُضاف فورًا إلى محفظة العضو.';
  }

  @override
  String get approveConfirmBody => 'توافق على التسوية دي؟ المبلغ هيتصرف.';

  @override
  String get rejectConfirmBody =>
      'ترفض التسوية دي؟ مش هينفع ترجّعها من الشاشة دي.';

  @override
  String get approveDeletionTitle => 'الموافقة على حذف الحساب؟';

  @override
  String get approveDeletionBody =>
      'ده هيحذف حساب العضو وبياناته خالص، ومش هينفع ترجّعه.';

  @override
  String get rejectDeletionTitle => 'رفض طلب الحذف؟';

  @override
  String get permanentActionWarning => 'الخطوة دي نهائية';

  @override
  String suspendDriverBody(Object name) {
    return 'إيقاف $name؟ سيتوقف عن استلام طلبات التوصيل حتى إعادة التفعيل.';
  }

  @override
  String get operationFailed => 'فشلت العملية';

  @override
  String get nameInArabic => 'الاسم بالعربي';

  @override
  String get categoryName => 'اسم التصنيف';

  @override
  String get increase => 'زيادة';

  @override
  String get decrease => 'إنقاص';

  @override
  String get showPassword => 'إظهار كلمة المرور';

  @override
  String get moveUp => 'تحريك لأعلى';

  @override
  String get openDetails => 'فتح التفاصيل';

  @override
  String get errorTimeout => 'الطلب خد وقت طويل. جرّب تاني.';

  @override
  String get errorUnauthenticated => 'قعدتك خلصت. سجّل دخول تاني.';

  @override
  String get errorForbidden => 'معندكش صلاحية تعمل ده.';

  @override
  String get unsupportedImageType => 'نوع الملف ده مش مدعوم. اختار صورة';

  @override
  String get imageTooLarge => 'الصورة كبيرة أوي. لازم ميزيدش عن 5 ميجا';

  @override
  String get errorNotFound => 'الحاجة دي مابقاش متاحة.';

  @override
  String get errorConflict => 'حاجة اتغيرت وانت بتشتغل. حدّث وجرّب تاني.';

  @override
  String get errorServerIssue => 'فيه مشكلة عندنا. جرّب بعد شوية.';

  @override
  String get adminDashboardOverview => 'نظرة عامة على لوحة التحكم';

  @override
  String get adminDashboardOverviewSubtitle => 'مؤشرات حية للمنصة في لمحة';

  @override
  String get adminLoadingLiveStats => 'بنحمّل الإحصائيات المباشرة…';

  @override
  String get adminTotalUsers => 'إجمالي المستخدمين';

  @override
  String get adminTotalMerchants => 'إجمالي المتاجر';

  @override
  String get adminTotalOrders => 'إجمالي الطلبات';

  @override
  String get adminActiveDrivers => 'السائقون النشطون';

  @override
  String get adminServiceBookings => 'حجوزات الخدمات';

  @override
  String get noSettlementsYet => 'مفيش تسويات حتى الآن.';

  @override
  String get submitSettlementHint => 'أرسل تسوية لتحريك الأموال المُحصَّلة.';

  @override
  String get lookupAccount => 'بحث عن حساب';

  @override
  String get noGraceAccount => 'مفيش حساب';

  @override
  String get graceAccountHint => 'أدخل UUID صالحًا للحساب لإدارة حد المهلة.';

  @override
  String get currentGrace => 'المهلة الحالية';

  @override
  String get platformReceivingAccounts => 'حسابات استلام المنصة';

  @override
  String get methodType => 'نوع الطريقة';

  @override
  String get displayNameLabel => 'الاسم المعروض';

  @override
  String get accountNameLabel => 'اسم الحساب';

  @override
  String get accountNumberLabel => 'رقم الحساب';

  @override
  String get walletNumberLabel => 'رقم المحفظة';

  @override
  String get instructionsLabel => 'التعليمات';

  @override
  String get regionIdLabel => 'معرّف المنطقة (UUID)';

  @override
  String get addLabel => 'إضافة';

  @override
  String get rejectTopUpTitle => 'رفض الشحن';

  @override
  String get rejectTopUpReasonHint => 'السبب (مطلوب)';

  @override
  String get adminLabel => 'المشرف';

  @override
  String get noTopUpRequestsScope => 'مفيش طلبات شحن في النطاق ده.';

  @override
  String get settlementsGraceLimit => 'حد المهلة الجديد';

  @override
  String get settlementsGraceLimitHint => '0، 1، 2، 3، 4، 5، 6، 10 ...';

  @override
  String get adminOwnerGlobalAudit => 'التدقيق الشامل للمالك';

  @override
  String get chatPermissionsShort => 'صلاحيات الدردشة';

  @override
  String get registerWithPhoneFast => 'تسجيل سريع برقم الهاتف وتفعيل واتساب';

  @override
  String get verifyViaWhatsApp => 'تفعيل عبر واتساب';

  @override
  String get phoneChangeUnavailable =>
      'رقم هاتفك مرتبط بتأكيد واتساب ولا يمكن تغييره من هنا.';

  @override
  String get phoneNotVerifiedHint =>
      'محفوظ كرقم تواصل (لا يُستخدم لتسجيل الدخول)';

  @override
  String get phoneAlreadyRegistered =>
      'الرقم ده مسجل بالفعل. سجّل دخول أو استرجع كلمة السر.';

  @override
  String get phoneIdentityMismatch =>
      'الرقم اللي اتأكد مش مطابق لبيانات التسجيل. راجع رقمك وأكّده تاني.';

  @override
  String get phoneSignupRequired =>
      'استخدم رقم هاتفك وتأكيد واتساب، أو تابع باستخدام جوجل.';

  @override
  String get whatsappOtpTitle => 'تفعيل الحساب عبر واتساب';

  @override
  String get whatsappOtpSubtitle =>
      'افتح واتساب وابعت رسالة التأكيد من نفس الرقم. هنأكد وصولها لوحدنا.';

  @override
  String get sendCodeViaWhatsApp => 'إرسال كود التفعيل عبر واتساب';

  @override
  String get openWhatsAppToVerify => 'فتح واتساب للتفعيل الفوري';

  @override
  String whatsappCodeSentBanner(String code) {
    return 'رمز رسالة التأكيد: $code';
  }

  @override
  String get enterOtpCode => 'أدخل كود التفعيل المكون من 6 أرقام';

  @override
  String get verifyAndActivateAccount => 'تأكيد وتفعيل الحساب';

  @override
  String get resendWhatsAppCode => 'إعادة إرسال الكود';

  @override
  String get whatsappYourCodeLabel => 'رمز التحقق بتاعك';

  @override
  String get copyOtpCode => 'نسخ الرمز';

  @override
  String get otpCodeCopied => 'الرمز اتنسخ';

  @override
  String get whatsappWaitingAuto =>
      'مستنيين تأكيد واتساب. الشاشة هتتحدّث لوحدها.';

  @override
  String otpExpiresIn(String time) {
    return 'تنتهي صلاحية الرمز خلال $time';
  }

  @override
  String get otpExpiredTitle => 'انتهت صلاحية الرمز';

  @override
  String get otpExpiredBody =>
      'الرمز صالح لمدة 10 دقائق. اطلب رمزًا جديدًا - يستغرق ثوانٍ.';

  @override
  String get requestNewOtpCode => 'احصل على رمز جديد';

  @override
  String otpNotConfirmedYet(String phone) {
    return 'التأكيد لسه ماوصلش. اتأكد إنك بعت الرسالة من واتساب بتاعك ($phone) واستنى شوية.';
  }

  @override
  String get wrongPhoneNumberHint => 'الرقم غلط؟ اقفل النافذة دي وارجع عدّله.';

  @override
  String resendOtpAvailableIn(String time) {
    return 'تقدر تبعت تاني بعد $time';
  }

  @override
  String get retryRequest => 'جرّب تاني';

  @override
  String get iSentItCheckNow => 'أرسلتها - تحقق الآن';

  @override
  String get phoneOrEmailOrUsername => 'رقم الهاتف أو اسم المستخدم';

  @override
  String get phoneOptionalEmailHint =>
      'البريد الإلكتروني (اختياري - يتم توليده تلقائيًا من رقم الهاتف)';

  @override
  String get whatsappVerifiedSuccess => 'رقمك اتأكد عن طريق واتساب!';

  @override
  String get invalidOtpCode => 'كود التفعيل غير صحيح أو منتهي الصلاحية.';

  @override
  String get pickLocationOnMap => 'تحديد الموقع الدقيق على الخريطة';

  @override
  String get pickLocationOnMapCompact => 'اختار موقعك';

  @override
  String get exactLocationRequired =>
      'حدّد موقعك الدقيق على الخريطة عشان الكابتن يقدر يوصلك.';

  @override
  String get pickOnMap => 'حدّد على الخريطة';

  @override
  String get smartGpsHighPrecision => 'تحديد ذكي فائق الدقة (GPS)';

  @override
  String get acquiringHighAccuracyGps => 'بندوّر على إشارة أقمار صناعية دقيقة…';

  @override
  String get acquiringLocationCompact => 'بنحمّل موقعك';

  @override
  String gpsLockedWithinMeters(String meters) {
    return 'الموقع اتحدد بدقة (±$meters متر)';
  }

  @override
  String gpsAccuracyCompact(String meters) {
    return 'دقة ±$meters متر';
  }

  @override
  String get dragMapToRefineLocation =>
      'حرّك الخريطة عشان تحط العلامة قصاد بابك بالظبط';

  @override
  String get dragMapToRefineLocationCompact => 'حرّك الخريطة عشان تحدد المكان';

  @override
  String get confirmSelectedLocation => 'تأكيد الموقع المحدد';

  @override
  String get selectedAddressLabel => 'العنوان المحدد';

  @override
  String get useSmartGpsLocation => 'تحديد موقعي الذكي بدقة عالية';

  @override
  String get requireProviderDocumentsTitle =>
      'إلزامية رفع أوراق ومستندات التجار والمتاجر';

  @override
  String get requireProviderDocumentsSubtitle =>
      'عند الإيقاف، يمكن للمطاعم والتجار التسجيل والعمل فورًا بدون رفع أوراق المحل تسهيلًا للتشغيل.';

  @override
  String get ownerExclusiveControlBadge => 'صلاحية حصرية للمالك (Owner)';

  @override
  String get providerDocumentsDisabledNotice =>
      'وضع التشغيل السريع شغّال: المحلات والتجار معفيين من رفع الأوراق دلوقتي بقرار المالك.';

  @override
  String get providerDocumentsOptionalBadge =>
      'اختياري في المرحلة الحالية للتسهيل';

  @override
  String get navigateToPickup => 'التوجه للمتجر (الاستلام)';

  @override
  String get navigateToCustomer => 'التوجه للعميل (التسليم)';

  @override
  String get callCustomer => 'اتصال بالعميل';

  @override
  String get whatsappCustomer => 'واتساب العميل';

  @override
  String get callMerchant => 'اتصال بالمتجر';

  @override
  String get whatsappMerchant => 'واتساب المتجر';

  @override
  String get liveDeliveryMapTitle => 'خريطة المسار وموقع العميل المباشر';

  @override
  String get pickupPointLabel => 'نقطة الاستلام (المتجر)';

  @override
  String get dropoffPointLabel => 'نقطة التسليم (العميل)';

  @override
  String get orderItemsSummary => 'تفاصيل الطلب';

  @override
  String get deliveryNotesLabel => 'ملاحظات التوصيل';

  @override
  String estimatedMinutesValue(int minutes) {
    return '$minutes دقيقة';
  }

  @override
  String get confirmCancelDeliveryTitle => 'إلغاء التوصيل النشط؟';

  @override
  String get confirmCancelDeliveryBody => 'متأكد إنك تلغي مهمة التوصيل دي؟';

  @override
  String get reportIncidentTitle => 'الإبلاغ عن مشكلة';

  @override
  String get reportIncidentBody =>
      'الطلب مع الكابتن بالفعل، لذا لا يمكن إلغاؤه مباشرة. أبلغ عن المشكلة وسيتدخل الدعم.';

  @override
  String get incidentKindBreakdown => 'عطل في المركبة';

  @override
  String get incidentKindAccident => 'حادث';

  @override
  String get incidentKindGoodsDamaged => 'البضاعة تالفة';

  @override
  String get incidentKindCustomerUnreachable => 'العميل لا يرد';

  @override
  String get incidentKindOther => 'سبب آخر';

  @override
  String get incidentNoteHint => 'ماذا حدث؟ (اختياري)';

  @override
  String get incidentReported => 'البلاغ اتبعت. الدعم هيتولى الموضوع من هنا.';

  @override
  String get sendReport => 'إرسال البلاغ';

  @override
  String get radarSearchingForOrders => 'بندوّر في المنطقة حواليك على طلبات…';

  @override
  String get onlineReadyForOrders => 'أنت متصل الآن وجاهز لاستقبال الطلبات';

  @override
  String get offlineTapToGoOnline =>
      'أنت غير متصل — فعّل الاتصال لاستقبال الطلبات';

  @override
  String get pickStoreLocationOnMap => 'تحديد موقع المتجر على الخريطة';

  @override
  String get useCurrentStoreGps => 'استخدام موقعي الحالي للمتجر (GPS)';

  @override
  String get storeCoordinatesSaved => 'مكان المحل على الخريطة اتحفظ';

  @override
  String get copyHoursToAllDays => 'طبّق على كل الأيام';

  @override
  String get uploadProductPhoto => 'رفع صورة المنتج';

  @override
  String get productImagesTitle => 'صور المنتج';

  @override
  String productImagesCount(String count, String max) {
    return '$count من $max';
  }

  @override
  String get productImagesHint =>
      'اضغط مطولًا واسحب لترتيب الصور. الصورة الأولى هي الرئيسية.';

  @override
  String get productImagesLoadFailed =>
      'مقدرناش نحمّل صور المنتج ده. جرّب تاني قبل ما تعدّلها.';

  @override
  String get productImagesAdd => 'إضافة صور';

  @override
  String get productImagesMainBadge => 'رئيسية';

  @override
  String get productImagesRemove => 'حذف الصورة';

  @override
  String productImagesLimit(String max) {
    return 'تقدر تضيف لحد $max صور لكل منتج.';
  }

  @override
  String get productImagesFormats =>
      'JPG أو PNG أو WebP، حتى 5 ميجا للصورة. يتم تصغير الصور تلقائيًا لتحميل أسرع على الهواتف القديمة.';

  @override
  String productGalleryPhotoLabel(String n, String total) {
    return 'صورة $n من $total';
  }

  @override
  String get toggleProductAvailability => 'تغيير حالة التوفر';

  @override
  String get startOrderDelivery => 'بدء التوصيل للعميل';

  @override
  String get orderCustomerPhone => 'هاتف العميل';

  @override
  String get orderDeliveryAddress => 'عنوان التوصيل';

  @override
  String get orderSpecialNotes => 'ملاحظات خاصة';

  @override
  String get autoProvisionedStoreReady => 'ملف المتجر جاهز ومفعّل للتشغيل';

  @override
  String get dispatchDeliveryDriver => 'طلب كابتن توصيل';

  @override
  String get driverDispatchedSuccess => 'طلب كابتن اتبعت!';

  @override
  String get storeOpenStatus => 'المتجر مفتوح ويستقبل الطلبات';

  @override
  String get storeClosedStatus => 'المحل مقفول دلوقتي';

  @override
  String get uploadStoreLogo => 'رفع شعار المتجر';

  @override
  String get uploadStoreCover => 'رفع صورة الغلاف';

  @override
  String get storeCategoryLabel => 'تصنيف المتجر أو الخدمة';

  @override
  String get serviceBookingsTitle => 'حجوزات الخدمات';

  @override
  String get tableReservationsTitle => 'حجوزات الطاولات';

  @override
  String get markSeated => 'قعدوا';

  @override
  String get markCompleted => 'مكتمل';

  @override
  String guestsCount(int count) {
    return '$count ضيوف';
  }

  @override
  String get primaryBranchBadge => 'الرئيسي';

  @override
  String get branchDeleted => 'الفرع اتحذف';

  @override
  String get merchantReplyLabel => 'رد المتجر';

  @override
  String get writeReplyHint => 'اكتب ردك على تقييم العميل…';

  @override
  String get receivingAccountTitle => 'بيانات حساب الاستلام للتحويل';

  @override
  String get copyAccountNumber => 'نسخ رقم الحساب / المحفظة';

  @override
  String get viewDocumentTooltip => 'معاينة المستند';

  @override
  String get switchWorkspace => 'تبديل النشاط / الخدمة';

  @override
  String get activeWorkspaceLabel => 'الشغّال دلوقتي';

  @override
  String get requestAdditionalService => 'إضافة نشاط أو خدمة جديدة';

  @override
  String get additionalServiceHint =>
      'قدّم طلباً لتشغيل نشاط إضافي من نفس الحساب (يُفعّل فور موافقة الإدارة).';

  @override
  String get serviceDisplayName => 'اسم النشاط أو الخدمة';

  @override
  String get serviceRequestSubmitted => 'طلبك اتبعت! مستنيين موافقة الإدارة.';

  @override
  String get ownerAllModesUnlocked =>
      'صلاحية المالك: كل أنشطة المنصة مفتوحة للتقييم والإدارة';

  @override
  String get multiServiceRequestsTitle => 'طلبات تعدد الأنشطة والخدمات';

  @override
  String get noMultiServiceRequests => 'مفيش طلبات تعدد أنشطة معلقة';

  @override
  String minutesAgoShort(int minutes) {
    return 'منذ $minutes د';
  }

  @override
  String hoursAgoShort(int hours) {
    return 'منذ $hours س';
  }

  @override
  String daysAgoShort(int days) {
    return 'منذ $days ي';
  }

  @override
  String get openMenuTooltip => 'القائمة';

  @override
  String get notificationsTooltip => 'الإشعارات';

  @override
  String get tapToAnswer => 'اضغط للرد';

  @override
  String get pushChannelName => 'إشعارات دلوقتي';

  @override
  String get pushChannelDescription =>
      'تحديثات الطلبات والرحلات والرسائل والتنبيهات المهمة';

  @override
  String get notifNewSupportMessageTitle => 'رسالة دعم جديدة';

  @override
  String get notifNewSupportMessageBody => 'عندك رد جديد في محادثة الدعم';

  @override
  String get notifNewCustomerMessageTitle => 'رسالة جديدة من عميل';

  @override
  String get notifNewCustomerMessageBody =>
      'قام أحد العملاء بالرد في محادثة الدعم';

  @override
  String get notifSupportEscalatedTitle => 'تصعيد محادثة الدعم';

  @override
  String get notifSupportEscalatedBody =>
      'محادثتك اتصعّدت لمستوى الدعم اللي بعده.';

  @override
  String get notifEmergencySupportTitle => 'طلب دعم طارئ';

  @override
  String get notifEmergencySupportBody => 'مطلوب مساعدة فورية.';

  @override
  String get notifNewComplaintTitle => 'شكوى جديدة';

  @override
  String get notifNewComplaintBody => 'توجد شكوى جديدة بانتظار المراجعة';

  @override
  String get notifComplaintUpdateTitle => 'تحديث الشكوى';

  @override
  String get notifComplaintUpdateBody => 'حالة شكوتك اتحدّثت';

  @override
  String get notifVerificationApprovedTitle => 'الحساب اتوثّق';

  @override
  String get notifVerificationApprovedBody =>
      'تمت الموافقة على توثيق حسابك بنجاح.';

  @override
  String get notifVerificationRejectedTitle => 'تحديث حالة التوثيق';

  @override
  String get notifVerificationRejectedBody =>
      'بص على ملاحظات التوثيق وجرّب تاني.';

  @override
  String get notifTopupApprovedTitle => 'تمت الموافقة على الشحن';

  @override
  String get notifTopupApprovedBody =>
      'تمت الموافقة على طلب شحن الرصيد وإضافته لمحفظتك.';

  @override
  String get notifWalletCreditedTitle => 'إضافة رصيد للمحفظة';

  @override
  String get notifWalletCreditedBody => 'الإدارة حدّثت رصيد محفظتك.';

  @override
  String get notifServiceApprovedTitle => 'النشاط الإضافي اتفعّل';

  @override
  String get notifServiceApprovedBody =>
      'تمت الموافقة على تفعيل نشاطك الإضافي بنجاح.';

  @override
  String get notifServiceRejectedTitle => 'تحديث طلب النشاط الإضافي';

  @override
  String get notifServiceRejectedBody => 'راجعنا طلب النشاط الإضافي بتاعك.';

  @override
  String get clearCartTitle => 'إفراغ السلة؟';

  @override
  String get clearCartConfirm => 'متأكد إنك تشيل كل حاجة من السلة؟';

  @override
  String confirmTopUpMessage(String amount, String currency) {
    return 'هل تريد شحن محفظتك بمبلغ $amount $currency؟';
  }

  @override
  String confirmWithdrawAmount(String amount, String currency) {
    return 'هتسحب $amount $currency؟';
  }

  @override
  String get confirmBookingMessage => 'عايز تأكد حجز الخدمة دي؟';

  @override
  String get addressRequired => 'اكتب عنوان التوصيل';

  @override
  String get orderCancelled => 'الطلب اتلغى';

  @override
  String get rateDriver => 'تقييم الكابتن';

  @override
  String get deliveryDriver => 'كابتن توصيل';

  @override
  String get serviceProvider => 'تاجر';

  @override
  String get lowPriority => 'منخفضة';

  @override
  String get mediumPriority => 'متوسطة';

  @override
  String get highPriority => 'عالية';

  @override
  String get promotion => 'عرض ترويجي';

  @override
  String get draft => 'مسودة';

  @override
  String get searchHintRestaurants => 'ابحث عن مطعم أو وجبة...';

  @override
  String get searchHintMarket => 'ابحث عن منتج أو ماركت...';

  @override
  String get searchHintServices => 'ابحث عن خدمة أو صيانة...';

  @override
  String get searchHintDelivery => 'ابحث عن أكل أو توصيل...';

  @override
  String get orderNowFast => 'اطلب الآن وسيصلك الكابتن فوراً';

  @override
  String get adminBannersTitle => 'البانرات والإعلانات';

  @override
  String get createBanner => 'إنشاء إعلان جديد';

  @override
  String get targetScope => 'نطاق النشر';

  @override
  String get allEgypt => 'كل مصر';

  @override
  String get specificGovernorate => 'محافظة محددة';

  @override
  String get bannerTitleAr => 'العنوان (عربي)';

  @override
  String get bannerTitleEn => 'العنوان (إنجليزي)';

  @override
  String get bannerSubtitleAr => 'الوصف المختصر (عربي)';

  @override
  String get bannerSubtitleEn => 'الوصف المختصر (إنجليزي)';

  @override
  String get selectBannerImage => 'اختيار صورة البانر';

  @override
  String get submitForApproval => 'إرسال للموافقة';

  @override
  String get publishNow => 'نشر الآن';

  @override
  String get pauseBanner => 'إيقاف مؤقت';

  @override
  String get resumeBanner => 'استئناف';

  @override
  String get bannerSubmitted => 'الإعلان اتبعت لمراجعة الإدارة';

  @override
  String get bannerPublished => 'الإعلان اتنشر';

  @override
  String get scheduleBanner => 'الجدولة (اختياري)';

  @override
  String get editBanner => 'تعديل الإعلان';

  @override
  String get deleteBanner => 'حذف الإعلان';

  @override
  String get bannerUpdated => 'الإعلان اتحدّث';

  @override
  String get bannerDeleted => 'الإعلان اتحذف خالص';

  @override
  String get manageRegions => 'المناطق والحدود الجغرافية';

  @override
  String get addSubRegion => 'إضافة مركز / مدينة / قرية / عزبة';

  @override
  String get regionCoordinates => 'إحداثيات الموقع';

  @override
  String get boundaryRadiusKm => 'نطاق الحدود (كم)';

  @override
  String get pickFromMap => 'تحديد من الخريطة';

  @override
  String get topUpRequestSubmitted =>
      'طلب الشحن اتبعت. الرصيد هيتضاف لمحفظتك بعد المراجعة.';

  @override
  String get adjustWallet => 'تعديل المحفظة';

  @override
  String adjustWalletSuccess(String balance) {
    return 'المحفظة اتعدّلت. الرصيد الجديد: $balance';
  }

  @override
  String adjustWalletFailed(String code) {
    return 'فشل تعديل المحفظة: $code';
  }

  @override
  String get noteRequired => 'الملاحظة مطلوبة للتعديلات';

  @override
  String get signedAmountHint => 'استخدم قيمة سالبة للخصم (مثال: -750)';

  @override
  String get reviewDriverDocuments => 'مراجعة مستندات الكابتن';

  @override
  String get driverDocumentsReviewedIdOnly => 'راجعت بطاقة الرقم القومي';

  @override
  String get driverDocumentsReviewedAll =>
      'راجعت بطاقة الرقم القومي ورخصة القيادة واستمارة المركبة';

  @override
  String get driverRequiredDocuments =>
      'ارفع صورة بطاقة الرقم القومي قبل إرسال الطلب. رخصة القيادة واستمارة المركبة اختياريتان.';

  @override
  String get driverActiveVehicleRequired => 'أضف مركبة نشطة قبل إرسال طلبك.';

  @override
  String get identityDocumentSubtitle => 'بطاقة الرقم القومي';

  @override
  String get documentRequiredLabel => 'مطلوب';

  @override
  String get documentOptionalLabel => 'اختياري';

  @override
  String get documentOptionalHint => 'غير مطلوبة لتفعيل حسابك';

  @override
  String get documentRequiredHint => 'مطلوبة لتفعيل حسابك';

  @override
  String get documentUploadedShort => 'اترفع';

  @override
  String get documentNotUploadedLabel => 'غير مرفوع';

  @override
  String get documentsCompleteTitle => 'جاهز للتفعيل';

  @override
  String get onboardingMissingRequiredDocument =>
      'لسه ناقص مستند مطلوب. ارفعه عشان تقدر تكمل.';

  @override
  String get onboardingDocumentsRuleUnconfirmed =>
      'مش قادرين نعرف المستندات المطلوبة دلوقتي. هنأكدلك وقت الإرسال.';

  @override
  String get nationalIdRejectedSentence =>
      'بطاقة الرقم القومي مرفوضة. ارفع صورة جديدة عشان نراجعها تاني.';

  @override
  String get documentsCompleteBody =>
      'بطاقة الرقم القومي مطلوبة. رخصة القيادة واستمارة المركبة اختياريتان، وأي مستند آخر في الشاشة اختياري.';

  @override
  String get nationalIdUploadedShort => 'بطاقة الرقم القومي اترفعت.';

  @override
  String get onboardingDocumentsLead =>
      'بطاقة الرقم القومي هي المستند الوحيد المطلوب لتفعيل حسابك.';

  @override
  String get onboardingDocumentsLeadAll =>
      'بطاقة الرقم القومي ورخصة القيادة واستمارة المركبة مطلوبة لتفعيل حسابك.';

  @override
  String get onboardingNoOtherDocuments => 'مفيش أي مستندات تانية مطلوبة';

  @override
  String get driverDocumentsMissingForReview => 'ناقص مستند مطلوب للكابتن ده.';

  @override
  String get pickupHandoffCode => 'كود استلام الكابتن';

  @override
  String get recipientHandoffCode => 'كود تسليم الطلب';

  @override
  String get pickupHandoffHint =>
      'قل الكود للمندوب فقط عند تسليمه الطلب فعليًا.';

  @override
  String get recipientHandoffHint =>
      'قل الكود للكابتن فقط بعد استلام الطلب. لو المستلم شخص تاني، ابعتله الكود هو مش الكابتن.';

  @override
  String get showHandoffCode => 'عرض كود التسليم';

  @override
  String get askRecipientHandoff =>
      'اطلب كود التسليم من المستلم بعد ما تسلّمه الطلب فعلاً.';

  @override
  String get askPickupHandoff =>
      'اطلب كود الاستلام من التاجر أو المرسل عند استلام الطلب فعليًا.';

  @override
  String get adminUsersPageSubtitle => 'كل الحسابات المسجلة على المنصة';

  @override
  String get adminUsersSearchHint => 'ابحث بالاسم أو البريد أو الهاتف...';

  @override
  String get adminUsersListForbidden => 'لا تملك صلاحية عرض قائمة المستخدمين.';

  @override
  String get adminUsersInvalidRole => 'تصفية الدور غير معروفة.';

  @override
  String get joinedDate => 'انضم في';

  @override
  String get posCashier => 'الكاشير (نقطة البيع)';

  @override
  String get posCompleteSale => 'خلّص البيع';

  @override
  String get posSaleComplete => 'البيعة تمت';

  @override
  String get posSaleTotal => 'الإجمالي المحصل';

  @override
  String get posCustomerNameOptional => 'اسم العميل (اختياري)';

  @override
  String get posTapToAdd => 'اضغط على منتج لإضافته';

  @override
  String get posVodafoneCash => 'فودافون كاش';

  @override
  String get posSaleFailed => 'فشل البيع';

  @override
  String get posNoProducts => 'مفيش منتجات قابلة للبيع لسه';

  @override
  String get each => 'للقطعة';

  @override
  String get mapUnavailableOnWeb =>
      'معاينة الخريطة مش متاحة في المتصفح. دوّر على عنوانك فوق أو استخدم «حدد موقعي».';

  @override
  String get mapUnavailableOnWebRide =>
      'معاينة الخريطة مش متاحة في المتصفح. استخدم أزرار التنقل تحت.';

  @override
  String get webMapSearchHint => 'ابحث عن عنوانك أو اضغط تحديد موقعي';

  @override
  String get locationConfirmFailed =>
      'مقدرناش نتأكد إن الموقع صح. شوف اتصالك وجرّب تاني.';

  @override
  String get earningsEmptyTitle => 'مفيش أرباح لسه';

  @override
  String get earningsEmptyBody =>
      'فعّل التوصيل واقبل أول طلب لبدء الربح. سيظهر رصيدك ومكافآتك ومدفوعاتك هنا.';

  @override
  String checkoutOutOfStock(String product) {
    return '$product خلص من المخزن';
  }

  @override
  String checkoutProductUnavailable(String product) {
    return '$product مابقاش متاح';
  }

  @override
  String get checkoutMerchantUnavailable => 'المحل ده مش متاح دلوقتي';

  @override
  String get checkoutEmptyCartError => 'سلة التسوق فارغة';

  @override
  String checkoutBelowMinOrder(String amount) {
    return 'المحل ده أقل طلب فيه $amount';
  }

  @override
  String get checkoutCouponInvalid => 'الكوبون ده مش شغال على الطلب ده';

  @override
  String get checkoutWalletNotAvailable =>
      'الدفع من المحفظة لسه مش متاح. ادفع كاش للكابتن عند التوصيل.';

  @override
  String get checkoutCardNotAvailable =>
      'الدفع بالبطاقة مش متاح. ادفع كاش للكابتن عند التوصيل.';

  @override
  String get checkoutMissingDeliveryLocation =>
      'اختار مكان التوصيل على الخريطة';

  @override
  String get checkoutDeliveryOutOfZone =>
      'المحل ده ما بيوصّلش للعنوان ده. اختار عنوان أقرب';

  @override
  String get checkoutAccountSuspended => 'حسابك مش قادر يعمل طلبات دلوقتي';

  @override
  String get checkoutRecipientPhoneRequired =>
      'أضف رقم موبايل يقدر الكابتن يتصل بيه، وجرب تاني';

  @override
  String get checkoutRecipientNameRequired =>
      'أضف اسم اللي هيستلم الطلب، وجرب تاني';

  @override
  String get checkoutItemOutOfStock => 'الصنف ده خلص من المخزن';

  @override
  String checkoutRequiredModifier(Object group) {
    return 'اختار خيار لـ: $group';
  }

  @override
  String checkoutModifierMaxExceeded(Object group) {
    return 'اختارت خيارات كتير لـ: $group';
  }

  @override
  String get checkoutCommissionRateMissing =>
      'نسبة العمولة للطلب ده لسه ماتظبطتش، فمش هينفع نكمّله. جرّب تاني بعد شوية.';

  @override
  String get checkoutIdempotencyMismatch =>
      'تغيّر طلبك أثناء إرساله. يُرجى مراجعة السلة والمحاولة مرة أخرى.';

  @override
  String acceptRideWithFare(Object fare) {
    return 'قبول الرحلة · $fare';
  }

  @override
  String get decline => 'رفض';

  @override
  String get offerTimedOut => 'مهلة العرض خلصت. هيتعرض على كابتن تاني.';

  @override
  String get wentOfflineLocation =>
      'توقفت تحديثات الموقع، فتم إيقاف استقبال الطلبات. اضغط متصل للعودة.';

  @override
  String get deliveryCompletedSuccess => 'التوصيل خلص.';

  @override
  String deliveryCompletedEarnings(Object amount) {
    return 'التوصيل خلص. كسبت $amount.';
  }

  @override
  String get pickupLabel => 'الاستلام';

  @override
  String get dropoffLabel => 'التسليم';

  @override
  String get secondsUnit => 'ثانية';

  @override
  String get offerAddressAfterAccept => 'العنوان بيظهر بعد القبول';

  @override
  String kmAway(Object km) {
    return 'على بُعد $km كم';
  }

  @override
  String minutesAway(Object minutes) {
    return '$minutes دقيقة';
  }

  @override
  String sinceMinutesAgo(Object minutes) {
    return 'منذ $minutes دقيقة';
  }

  @override
  String sinceHoursAgo(Object hours) {
    return 'منذ $hours ساعة';
  }

  @override
  String get posCharge => 'تحصيل';

  @override
  String get authBrandingMerchant => 'إدارة محلك من مكان واحد';

  @override
  String get authBrandingDriver => 'اشتغل بوقتك، كسبانك يومي';

  @override
  String get authBrandingAdmin => 'لوحة تحكم دلوقتي';

  @override
  String stepXOfY(Object current, Object total) {
    return 'خطوة $current من $total';
  }

  @override
  String get errorRetryCta => 'حاول تاني';

  @override
  String get noDriversYetAutoRetry =>
      'مفيش كباتن متاحين دلوقتي. بنجرّب تاني لوحدنا، أو اضغط «ابعت كابتن» تجرّب حالاً.';

  @override
  String get posModifierRequired => 'مطلوب';

  @override
  String get posModifierConfirm => 'أضف إلى السلة';

  @override
  String get posErrModifierRequired => 'فيه خيار مطلوب ماتختارش لصنف';

  @override
  String get posErrModifierMax => 'اختارت خيارات أكتر من المسموح لصنف';

  @override
  String get posErrModifierInvalid => 'أحد الخيارات المحددة غير صالح';

  @override
  String get posErrStock => 'الكمية المتوفرة من أحد الأصناف غير كافية';

  @override
  String get posErrRecordsIncomplete =>
      'سجلات الدفعات مش متطابقة مع كمية الصنف. اعمل جرد للصنف وظبط الكمية عشان تقدر تبيعه.';

  @override
  String get posErrUnavailable => 'صنف من الأصناف مابقاش متاح';

  @override
  String get posErrInvalidQty => 'الكمية غير صالحة لأحد الأصناف';

  @override
  String get posErrMerchantSuspended =>
      'المتجر موقوف — البيع متوقف. تواصل مع الإدارة.';

  @override
  String get posErrMerchantAccountSuspended =>
      'حساب صاحب المتجر موقوف — البيع متوقف. تواصل مع الإدارة.';

  @override
  String get posErrLicenseRequired =>
      'اشتراك الكاشير منتهي أو غير موجود — جدد الاشتراك عشان تكمّل بيع.';

  @override
  String get posCashReceived => 'المبلغ المستلم (كاش)';

  @override
  String get posChangeDue => 'الباقي للعميل';

  @override
  String get posTenderedShort => 'المبلغ المستلم أقل من الإجمالي';

  @override
  String get posErrTenderedShort => 'المبلغ المستلم أقل من إجمالي البيع';

  @override
  String get posTransferRef => 'رقم العملية (التحويل)';

  @override
  String get posErrTransferRef =>
      'اكتب رقم العملية (من 6 لـ 64 حرف) عشان نعرف نطابق التحويل';

  @override
  String get posScanBarcode => 'مسح الباركود';

  @override
  String get posSearchHint => 'ابحث بالاسم أو الباركود';

  @override
  String get posScanAdded => 'تمت الإضافة إلى السلة';

  @override
  String get posQuickAddTitle => 'منتج جديد للباركود ده';

  @override
  String get posQuickAddCreate => 'إنشاء وإضافة';

  @override
  String get barcodeFieldLabel => 'الباركود';

  @override
  String get barcodeFieldHint => 'كود المنتج';

  @override
  String get barcodeUniqueHint => 'باركود واحد لكل منتج في المحل ده';

  @override
  String get merchantPriceHelper =>
      'ده السعر اللي العميل بيدفعه. العمولة بتتخصم منه بعد تسليم الطلب، وانت بتستلم السعر ناقص العمولة.';

  @override
  String merchantPriceHelperLive(String rate, String net) {
    return 'ده السعر اللي العميل بيدفعه. العمولة $rate% بتتخصم بعد تسليم الطلب، يعني لو السعر 100 بتستلم $net.';
  }

  @override
  String get merchantOrderGoods => 'سعر البضاعة';

  @override
  String merchantOrderCommission(String rate) {
    return 'العمولة ($rate%)';
  }

  @override
  String get merchantOrderNet => 'اللي بتستلمه';

  @override
  String get merchantDeliveryFeeHelper =>
      'أجرة التوصيل بتتضاف على فاتورة العميل.';

  @override
  String get deliveryFeeFixedPlatformHelper =>
      'أجرة التوصيل محددة من المنصة للمحل ده. غيّرها من إعدادات سعر التوصيل.';

  @override
  String get adminPricingModeTitle => 'وضع أجرة التوصيل';

  @override
  String adminPricingModeCurrent(String mode) {
    return 'الوضع الحالي: $mode';
  }

  @override
  String get adminPricingModeManual => 'يدوي';

  @override
  String get adminPricingModeAuto => 'تلقائي (مسافة الطريق)';

  @override
  String get adminPricingModeManualHint =>
      'الأجرة تأتي من القواعد التالية، أو الأجرة الافتراضية عند عدم وجود قاعدة مطابقة.';

  @override
  String get adminPricingModeAutoHint =>
      'الأجرة تُحسب من مسافة الطريق بالسعر التلقائي التالي.';

  @override
  String get adminPricingDefaultPrice => 'الأجرة الافتراضية (جنيه)';

  @override
  String get adminPricingConfirmModeTitle => 'تغيير وضع أجرة التوصيل؟';

  @override
  String get adminPricingConfirmModeManual =>
      'الطلبات الجديدة ستستخدم القواعد اليدوية والأجرة الافتراضية.';

  @override
  String get adminPricingConfirmModeAuto =>
      'الطلبات الجديدة ستُسعّر من مسافة الطريق.';

  @override
  String get adminPricingActiveSection => 'مفعّل الآن';

  @override
  String get adminPricingRulesTitle => 'قواعد التسعير اليدوي';

  @override
  String get adminPricingPrecedence =>
      'الأسبقية: محل بعينه > مكان/قرية/مدينة/مركز > محافظة > الأجرة الافتراضية. الحد الأدنى للأجرة 15 جنيهًا دائمًا.';

  @override
  String get adminPricingScopeShop => 'محل بعينه';

  @override
  String get adminPricingScopeRegion => 'منطقة';

  @override
  String get adminPricingSearchShopHint => 'ابحث عن محل بالاسم';

  @override
  String get adminPricingSearchRegionHint => 'ابحث عن منطقة بالاسم';

  @override
  String get adminPricingSearchEmpty => 'مفيش نتائج';

  @override
  String get adminPricingRuleAmount => 'أجرة التوصيل (جنيه)';

  @override
  String get adminPricingAddRule => 'إضافة قاعدة';

  @override
  String get adminPricingNoRules =>
      'مفيش قواعد يدوية لسه. الأجرة الافتراضية شغالة على كل الطلبات.';

  @override
  String get adminPricingRuleInactive => 'غير مفعّلة';

  @override
  String adminPricingAmountEgp(String amount) {
    return '$amount جنيه';
  }

  @override
  String get adminPricingDeleteRuleTitle => 'تحذف القاعدة دي؟';

  @override
  String adminPricingDeleteRuleBody(String name) {
    return 'طلبات $name سترجع إلى القاعدة التالية في الأسبقية، أو الأجرة الافتراضية.';
  }

  @override
  String get adminPricingRuleSaved => 'القاعدة اتحفظت';

  @override
  String get adminPricingRuleDeleted => 'القاعدة اتحذفت';

  @override
  String get adminPricingSelectTarget => 'اختر محلًا أو منطقة أولًا';

  @override
  String get adminPricingAmountInvalid => 'أدخل أجرة بين 15 و500 جنيه';

  @override
  String get adminPricingAutoTitle => 'التسعير التلقائي';

  @override
  String get adminPricingAutoFormula =>
      'الأجرة = max(15, رسوم البداية + سعر الكيلومتر × مسافة الطريق بالكم)';

  @override
  String get adminPricingExampleDistance => 'مسافة مثال (كم)';

  @override
  String adminPricingPreviewFare(String km, String fare) {
    return 'الأجرة لمسافة $km كم: $fare جنيه';
  }

  @override
  String get adminPricingAutoInvalid =>
      'أدخل أرقامًا صحيحة. رسوم البداية حتى 500، وسعر الكيلومتر حتى 50.';

  @override
  String deliveryFeeFrom(String amount) {
    return 'يبدأ من $amount';
  }

  @override
  String get deliveryFeeCalculating => 'بنحسب أجرة التوصيل…';

  @override
  String get deliveryFeeUnavailable => 'مقدرناش نحسب أجرة التوصيل';

  @override
  String get deliveryFeePickLocation => 'اختر موقع التوصيل لعرض الرسوم';

  @override
  String get deliveryFeeUpdatedReviewTotal =>
      'اتغيّرت أجرة التوصيل. راجع الإجمالي الجديد وبعدين أكّد الطلب.';

  @override
  String get merchantMinOrderHelper => 'أقل قيمة طلب المتجر بيقبلها.';

  @override
  String get merchantDeliveryTimeHelper =>
      'الوقت المتوقع للتوصيل بالدقيقة، بيظهر للعميل.';

  @override
  String get merchantDeliveryPolicyNote =>
      'الأرقام دي بتضبطها إدارة تطبيق دلوقتي. للتعديل كلّم الدعم.';

  @override
  String get barcodeScanToFill => 'امسح لملء الحقل';

  @override
  String get barcodeDuplicateError => 'فيه منتج تاني في المحل ده بنفس الباركود';

  @override
  String get scannerTitle => 'مسح الباركود';

  @override
  String get scannerTorch => 'الفلاش';

  @override
  String get scannerEnterManually => 'إدخال الباركود يدويًا';

  @override
  String get scannerManualHint => 'رقم الباركود';

  @override
  String get scannerAimHint => 'وجّه الكاميرا نحو باركود المنتج';

  @override
  String get scannerPermissionNeeded =>
      'محتاجين إذن الكاميرا عشان نمسح الباركود. تقدر كمان تكتبه بإيدك.';

  @override
  String get scannerGrantPermission => 'السماح بالكاميرا';

  @override
  String get scannerOpenSettings => 'فتح الإعدادات';

  @override
  String get productModifierRequiredError => 'اختار الخيارات المطلوبة الأول';

  @override
  String get modifiersManage => 'الإضافات';

  @override
  String get modifierAddGroup => 'إضافة مجموعة';

  @override
  String get modifierAddOption => 'إضافة خيار';

  @override
  String get modifierGroupTitle => 'مجموعة الإضافات';

  @override
  String get modifierOptionTitle => 'خيار الإضافة';

  @override
  String get modifierNameEn => 'الاسم (إنجليزي)';

  @override
  String get modifierNameAr => 'الاسم (عربي)';

  @override
  String get modifierPriceAdjustment => 'تعديل السعر';

  @override
  String get modifierMaxSelections => 'أقصى عدد للاختيار (0 = بلا حد)';

  @override
  String get modifierMaxInvalid => 'أدخل رقمًا صحيحًا 0 أو أكثر';

  @override
  String get modifierEmptyGroups => 'مفيش مجموعات إضافات لسه';

  @override
  String get accountSuspendedBody =>
      'صلاحيات الإدارة بتاعتك اتوقفت. لو شايف إن ده غلط، كلم مالك المنصة.';

  @override
  String get appInvitationsTitle => 'دعوات تحميل التطبيقات';

  @override
  String get appInvitationsSubtitle =>
      'صلاحيتك المعتمدة لها تطبيق مخصص. حمّله من هنا وسجّل الدخول بنفس حسابك.';

  @override
  String get appInvitationsEmpty =>
      'مفيش دعوات مفعّلة للحساب ده. التطبيقات بتظهر هنا بعد اعتماد صلاحيتك وتفعيلها.';

  @override
  String get appInvitationsLoadFailed => 'مقدرناش نتأكد من دعواتك. جرّب تاني.';

  @override
  String get appInvitationUnavailable =>
      'الدعوة دي مابقاش مفعّلة. كلم الدعم لو محتاج مساعدة.';

  @override
  String get appInvitationProvider => 'دلوقتي للتجار والمتاجر';

  @override
  String get appInvitationDriver => 'دلوقتي للتوصيل';

  @override
  String get appInvitationAdmin => 'دلوقتي للإدارة';

  @override
  String get appInvitationApproved => 'اتعتمد واتفعّل';

  @override
  String get appInvitationDownload => 'تحميل التطبيق';

  @override
  String get appInvitationDownloading => 'بنحمّل بأمان…';

  @override
  String get appInvitationInstallReady =>
      'التحميل الموثّق جاهز. اتبع رسالة التثبيت.';

  @override
  String get appInvitationInstall => 'تثبيت';

  @override
  String get appInvitationOpen => 'فتح';

  @override
  String get appInvitationUpdate => 'تحديث';

  @override
  String get appInvitationUpToDate => 'مثبّت ومحدّث';

  @override
  String get appInvitationDownloadFailed =>
      'مقدرناش نبدأ التحميل. شوف اتصالك وإذن تثبيت التطبيقات وجرّب تاني.';

  @override
  String get appInvitationsFooter =>
      'تحميل التطبيق لا يمنح صلاحيات جديدة. الدخول مرتبط باعتماد حسابك الحالي. قد تحتاج إلى السماح بالتثبيت على أندرويد.';

  @override
  String get adminProviderPricing => 'تسعير التجار';

  @override
  String get adminProviderPricingDesc =>
      'تحديد أسعار الساعة والأسعار الثابتة للتجار في الخدمات المنزلية وأسعار الفئات الافتراضية';

  @override
  String get providerPricingTabProviders => 'التجار';

  @override
  String get providerPricingTabCategories => 'أسعار الفئات';

  @override
  String get providerPricingSearchHint => 'ابحث بالاسم أو المدينة';

  @override
  String get providerPricingAllCategories => 'كل الفئات';

  @override
  String get providerPricingHourly => 'سعر الساعة';

  @override
  String get providerPricingFixedMin => 'سعر ثابت من';

  @override
  String get providerPricingFixedMax => 'سعر ثابت إلى';

  @override
  String get providerPricingNote => 'ملاحظة (اختياري)';

  @override
  String get providerPricingCustom => 'مخصص';

  @override
  String get providerPricingCategoryDefault => 'افتراضي الفئة';

  @override
  String get providerPricingPlatformDefault => 'افتراضي المنصة';

  @override
  String get providerPricingNoFixed => 'بدون سعر ثابت';

  @override
  String get providerPricingEditTitle => 'تعديل التسعير';

  @override
  String get providerPricingSaved => 'الأسعار اتحدّثت';

  @override
  String get providerPricingFailed => 'مقدرناش نحدّث الأسعار';

  @override
  String get providerPricingEmpty => 'مفيش تجار في نطاقك';

  @override
  String get providerPricingReadOnlyHint =>
      'أسعار الفئات الافتراضية يغيّرها المالك أو مشرفو الدولة فقط';

  @override
  String get providerPricingLeaveEmpty => 'اتركه فارغًا لاستخدام الافتراضي';

  @override
  String get providerMyPricing => 'أسعاري';

  @override
  String get providerMyPricingAdminNote =>
      'الأسعار تحددها الإدارة. لطلب تعديل تواصل مع الدعم.';

  @override
  String get providerMyPricingEmpty => 'مفيش ملفات خدمة لسه';

  @override
  String get closesNextDay => 'يغلق اليوم التالي';

  @override
  String get open24Hours => 'مفتوح 24 ساعة';

  @override
  String get cashToCollectTitle => 'مبلغ مطلوب تحصيله';

  @override
  String cashToCollectBody(String amount) {
    return 'الطلب اتسلّم. حصّل $amount من العميل وبعدين أكّد.';
  }

  @override
  String get collectCashCta => 'اتحصّل';

  @override
  String get cashCollectedTitle => 'المبلغ اتحصّل';

  @override
  String cashCollectedBody(String amount) {
    return 'تحصيل $amount اتسجل. هيبان في تسويتك.';
  }

  @override
  String get rateDriverAfterCollection =>
      'تقدر تقييم الكابتن بعد ما المبلغ يتحصّل.';

  @override
  String get cashCollectionStateError =>
      'مقدرناش نحمّل حالة التحصيل. شوف اتصالك وجرّب تاني.';

  @override
  String get driverReviewHint => 'اكتب رأيك في الكابتن (اختياري)';

  @override
  String get providerPricingInvalidInput =>
      'أدخل رقمًا صحيحًا ضمن الحدود المسموحة';

  @override
  String providerPricingShowingOf(int shown, int total) {
    return 'عرض $shown من $total';
  }

  @override
  String get providerPricingLoadMore => 'تحميل المزيد';

  @override
  String get otaTitle => 'يتوفر تحديث جديد';

  @override
  String get otaIntro => 'تحسينات جديدة جاهزة للتطبيق.';

  @override
  String get otaIntroHint =>
      'التحديث هينزل ويتثبت على طول، من غير ما تعيد تثبيت التطبيق.';

  @override
  String get otaDownloading => 'بنحمّل التحديث…';

  @override
  String get otaReadyTitle => 'التحديث جاهز للتثبيت';

  @override
  String get otaReadyBody => 'التحديث نزل. اضغط «ثبّت» تكمّل.';

  @override
  String get otaPermissionBody =>
      'اسمح لدلوقتي بتثبيت التحديثات من شاشة الإعدادات ثم ارجع للتطبيق. سيكمل التثبيت تلقائيًا والملف المحمّل محفوظ.';

  @override
  String get otaDownloadFailed => 'مقدرناش نحمّل التحديث. شوف النت وجرّب تاني.';

  @override
  String get otaInstallFailed =>
      'مقدرناش نبدأ التثبيت. اضغط «ثبّت» وجرّب تاني.';

  @override
  String get otaChecksumFailed =>
      'مقدرناش نتحقق من التحديث اللي نزل. اضغط «حدّث دلوقتي» عشان ينزل تاني.';

  @override
  String get otaLater => 'لاحقًا';

  @override
  String get otaUpdateNow => 'تحديث الآن';

  @override
  String get otaInstall => 'تثبيت';

  @override
  String get otaRetry => 'جرّب تاني';

  @override
  String get minVersionTitle => 'لازم تحدّث التطبيق';

  @override
  String get minVersionBody =>
      'النسخة اللي معاك قديمة ومش هتشتغل معانا كويس. حدّث دلوقتي وكمّل.';

  @override
  String get minVersionNoBuild => 'مفيش نسخة جديدة جاهزة لسه. جرّب كمان شوية.';

  @override
  String get whatsappLaunchUnavailable =>
      'مقدرناش نفتح واتساب. انسخ الرمز وابعته بإيدك.';

  @override
  String get whatsappOtpRateLimited => 'طلبات كتير. جرّب تاني بعد شين';

  @override
  String get whatsappNotConfigured =>
      'تفعيل واتساب مش متاح دلوقتي. تقدر تسجّل دخول بحساب جوجل.';

  @override
  String get approved => 'معتمدة';

  @override
  String get settled => 'مسددة';

  @override
  String get collected => 'محصلة';

  @override
  String get outstanding => 'مستحق';

  @override
  String get underReview => 'قيد المراجعة';

  @override
  String get failed => 'فشل';

  @override
  String get reconciliation => 'التسوية';

  @override
  String get totalCollected => 'إجمالي المحصَّل';

  @override
  String get approvedSettlements => 'التسويات المعتمدة';

  @override
  String get closingOutstanding => 'المستحق الختامي';

  @override
  String get collectionLedger => 'سجل التحصيلات';

  @override
  String get noCollections => 'مفيش تحصيلات';

  @override
  String get noCollectionsYet => 'مفيش تعبئات مستلمة في المنطقة دي لسه.';

  @override
  String get platformCollectionsAllRegions => 'تحصيلات المنصة (كل المناطق)';

  @override
  String get platformSettlementsAllRegions => 'تسويات المنصة (كل المناطق)';

  @override
  String get graceLimitLabel => 'الحد';

  @override
  String get graceUsedLabel => 'المستخدم';

  @override
  String get graceRemainingLabel => 'المتبقي';

  @override
  String revokeSanctionConfirm(Object role, Object type) {
    return 'إلغاء $type لـ$role؟';
  }

  @override
  String get adminRegionScopeTitle => 'نطاق المناطق';

  @override
  String get adminRegionSelectUser => 'اختر مشرفاً لإدارة نطاقه';

  @override
  String get adminRegionScopeSubtitle =>
      'عيّن نطاق المناطق للمشرفين على أي مستوى (محافظة، مركز، حي، قرية، ...). المشرف بدون تعيينات يكون عاما.';

  @override
  String get adminManagement => 'إدارة المشرفين';

  @override
  String get customerTourStep1Title => 'استكشف كل حاجة حواليك';

  @override
  String get customerTourStep1Body =>
      'مطاعم وماركت وخدمات منزلية وأكتر، كله من الشاشة الرئيسية قدامك.';

  @override
  String get customerTourStep3Title => 'تابع طلبك لحظة بلحظة';

  @override
  String get customerTourStep3Body =>
      'تابع طلبك على الخريطة ويوصلك إشعار بكل خطوة لحد ما يوصل لباب البيت.';

  @override
  String get customerTourStep4Title => 'محفظتك ونقاطك';

  @override
  String get customerTourStep4Body =>
      'تابع رصيد محفظتك واجمع نقاط مكافآت مع كل طلب.';

  @override
  String get customerTourStep5Title => 'القائمة والإشعارات';

  @override
  String get customerTourStep5Body =>
      'من القائمة الجانبية توصل لطلباتك وحسابك وشكاويك، وجرس الإشعارات يخليك على اطلاع دائم.';

  @override
  String get merchantGuideStep1Title => 'افتح المنتجات';

  @override
  String get merchantGuideStep1Body =>
      'من لوحة التحكم بتاعتك افتح شاشة المنتجات عشان تشوف وتدير كل اللي بتبيعه.';

  @override
  String get merchantGuideStep2Title => 'اضغط زرار الإضافة';

  @override
  String get merchantGuideStep2Body =>
      'اضغط على زرار + عشان تبدأ تضيف منتج جديد للكتالوج بتاعك.';

  @override
  String get merchantGuideStep3Title => 'صورة حقيقية واسم واضح';

  @override
  String get merchantGuideStep3Body =>
      'ضيف صورة حقيقية واسم واضح ووصف قصير عشان العميل يشتري بسرعة.';

  @override
  String get merchantGuideStep4Title => 'السعر والكمية';

  @override
  String get merchantGuideStep4Body =>
      'حدد السعر الصح وحدّث الكمية أول بأول عشان العميل يشوف المتاح دايمًا.';

  @override
  String get merchantGuideStep5Title => 'احفظ وابدأ البيع';

  @override
  String get merchantGuideStep5Body =>
      'أول ما تحفظ، المنتج بيتسجل في الكتالوج بتاعك والعملاء بيشوفوه طالما متاح، وتقدر تعدله أو توقفه في أي وقت.';

  @override
  String get merchantGuideOpenTooltip => 'إزاي تضيف منتج';

  @override
  String get cashierLicenseTitle => 'ترخيص الكاشير';

  @override
  String get cashierLicenseStartTrial => 'ابدأ تجربة مجانية لمدة 30 يوماً';

  @override
  String get cashierLicenseIssuePaid => 'إصدار ترخيص مدفوع';

  @override
  String get cashierLicenseYourKey => 'مفتاح الترخيص';

  @override
  String get cashierLicenseKeyHint =>
      'اكتب الرمز ده في تطبيق دلوقتي كاشير. خليه سر بينك وبين نفسك.';

  @override
  String get cashierLicenseCopy => 'نسخ الرمز';

  @override
  String get cashierLicenseCopied => 'الرمز اتنسخ';

  @override
  String get cashierLicenseNone => 'مفيش ترخيص لسه';

  @override
  String get cashierLicenseDaysOptional => 'عدد الأيام (اختياري)';

  @override
  String get cashierLicenseTrialUsed =>
      'التجربة المجانية اتستخدمت للمحل ده قبل كده.';

  @override
  String get cashierLicenseAdminOnly =>
      'التراخيص المدفوعة يصدرها مالك المنصة وحده.';

  @override
  String get cashierLicenseNotAllowed => 'مش مسموحلك تصدر ترخيص للمحل ده.';

  @override
  String get cashierLicenseIssueFailed => 'مقدرناش نصدر الترخيص. جرّب تاني.';

  @override
  String get cashierLicenseInvalidDays => 'عدد الأيام لازم يكون بين 1 و400.';

  @override
  String get cashierLicenseNeverExpires => 'لا ينتهي';

  @override
  String cashierLicenseExpiresOn(String date) {
    return 'ينتهي في $date';
  }

  @override
  String get cashierLicensePrices => 'أسعار ترخيص الكاشير';

  @override
  String cashierLicensePlanWithPrice(String plan, int price) {
    return '$plan: $price جنيه';
  }

  @override
  String cashierLicensePlanPriceSoon(String plan) {
    return '$plan: السعر قريبا';
  }

  @override
  String get cashierLicensePlanTrial => 'تجربة مجانية';

  @override
  String get cashierLicensePlanMonthly => 'شهري';

  @override
  String get cashierLicensePlanBimonthly => 'شهرين';

  @override
  String get cashierLicensePricesUnavailable => 'مقدرناش نحمّل الأسعار';

  @override
  String get cashierLicensePlanQuarterly => 'ربع سنوي';

  @override
  String get cashierLicensePlanSemiannual => 'ستة أشهر';

  @override
  String get cashierLicensePlanAnnual => 'سنوي';

  @override
  String get cashierLicensePlanLifetime => 'مدى الحياة';

  @override
  String get cashierLicenseOpen => 'ترخيص الكاشير';

  @override
  String get cashierLicenseIssue => 'إصدار';

  @override
  String get cashierLicenseStatusIssued => 'صادر، لسه ماتفعّلش';

  @override
  String get cashierLicenseStatusActive => 'نشط';

  @override
  String get cashierLicenseStatusExpired => 'منتهي';

  @override
  String get cashierLicenseStatusSuspended => 'موقوف';

  @override
  String get cancelOrderConfirmBody =>
      'تلغي الطلب ده؟ لو كنت دفعت، المبلغ هيرجعلك.';

  @override
  String get cancelOrderLimitNote =>
      'تقدر تلغي طلبين في الشهر. الإلغاء التالت في نفس الشهر بيوقف حسابك كام يوم. لو حصل، كلم الدعم من التطبيق وتوضّح سبب تكرار الإلغاء.';

  @override
  String get cancelOrderKeep => 'إبقاء الطلب';

  @override
  String get cancelOrderDone => 'الطلب اتلغى';

  @override
  String get cancelOrderOutForDelivery =>
      'الطلب في الطريق إليك بالفعل ولا يمكن إلغاؤه من هنا.';

  @override
  String get cancelOrderNotAllowed => 'الطلب ده مابقاش ينفع يتلغي.';

  @override
  String get cancelOrderFailed => 'مقدرناش نلغي الطلب. جرّب تاني.';

  @override
  String get refundRequestTitle => 'طلب استرداد';

  @override
  String get refundReasonMissingItem => 'صنف ناقص';

  @override
  String get refundReasonWrongItem => 'صنف خاطئ';

  @override
  String get refundReasonQuality => 'مشكلة في الجودة';

  @override
  String get refundReasonLate => 'وصل متأخراً';

  @override
  String get refundReasonDamaged => 'تالف';

  @override
  String get refundReasonOther => 'سبب آخر';

  @override
  String get refundDetailsHint => 'اشرح ما حدث (اختياري)';

  @override
  String get refundSubmit => 'إرسال الطلب';

  @override
  String get refundRequestSent => 'طلب الاسترداد اتبعت';

  @override
  String get refundStatusPending => 'طلب الاسترداد قيد المراجعة';

  @override
  String get refundStatusApproved => 'تمت إضافة المبلغ إلى محفظتك:';

  @override
  String get refundStatusRejected => 'طلب الاسترداد اترفض';

  @override
  String get refundErrorAlready => 'فيه طلب استرداد للطلب ده بالفعل.';

  @override
  String get refundErrorWindow => 'انتهت مهلة الاسترداد (14 يوماً).';

  @override
  String get refundErrorNotEligible => 'الطلب ده مش مؤهل للاسترداد.';

  @override
  String get refundErrorGeneric => 'مقدرناش نبعت طلب الاسترداد. جرّب تاني.';

  @override
  String get returnRequestTitle => 'طلب إرجاع';

  @override
  String get returnPolicyWarning =>
      'لا يُسترد المبلغ النقدي إلا بإرجاع الطلب. يجب أن تكون البضاعة بحالة جيدة وألا تكون طعامًا أو شرابًا. وتتحمل تكلفة التوصيل مرتين: التوصيل الأصلي وتوصيل الإرجاع.';

  @override
  String returnCashBackHint(String goods, String delivery) {
    return 'سعر البضاعة: $goods ج.م. تكلفة التوصيل الأصلي ($delivery ج.م) لا تُسترد، وتُخصم تكلفة توصيل الإرجاع من المبلغ المسترد.';
  }

  @override
  String get returnFoodNotAllowed => 'لا يمكن إرجاع الطعام والشراب.';

  @override
  String get returnUseReturn => 'الطلبات النقدية تُسترد بالإرجاع فقط.';

  @override
  String get returnRequestSent => 'طلب الاسترجاع اتبعت';

  @override
  String get returnStatusPending => 'طلب الإرجاع قيد المراجعة';

  @override
  String get returnStatusApproved => 'الاسترجاع اتقبل — المبلغ اللي هيرجع كاش:';

  @override
  String get returnAwaitingHandover => 'المبلغ هيتسلّم كاش لما الاسترجاع يوصل.';

  @override
  String get returnHanded => 'المبلغ اتسلّم كاش.';

  @override
  String get adminReturnKind => 'إرجاع (نقدي)';

  @override
  String get adminRefundKind => 'استرداد (محفظة)';

  @override
  String get adminReturnCondition => 'البضاعة بحالة جيدة';

  @override
  String get adminReturnConditionRequired => 'أكّد أولاً أن البضاعة بحالة جيدة';

  @override
  String get adminReturnFeeHint => 'تكلفة توصيل الإرجاع (ج.م)';

  @override
  String get adminReturnFeeRequired => 'أدخل تكلفة توصيل الإرجاع';

  @override
  String get adminReturnApproveBody =>
      'المبلغ المسترد نقدًا للعميل (البضاعة ناقص توصيل الإرجاع):';

  @override
  String get adminReturnConfirmHanded => 'تأكيد تسليم المبلغ نقدًا';

  @override
  String get adminReturnHanded => 'تسليم المبلغ اتسجل';

  @override
  String get adminRefundRequests => 'طلبات الاسترداد';

  @override
  String get adminRefundNone => 'مفيش طلبات استرداد معلقة';

  @override
  String get adminRefundApproveBody => 'المبلغ ده هيتضاف لمحفظة العميل:';

  @override
  String get adminRefundRejectHint => 'السبب اللي العميل هيشوفه';

  @override
  String get adminRefundNoteRequired => 'السبب مطلوب للرفض';

  @override
  String get adminRefundApproved => 'الاسترداد اتقبل، والمبلغ اتضاف';

  @override
  String get adminRefundRejected => 'طلب الاسترداد اترفض';

  @override
  String get merchantPayouts => 'المدفوعات وكشف الحساب';

  @override
  String get payoutRequest => 'طلب سحب أرباح';

  @override
  String get payoutRequested => 'طلب السحب اتبعت';

  @override
  String get payoutRequestsTitle => 'طلبات السحب';

  @override
  String get payoutLedgerTitle => 'كشف الحساب';

  @override
  String get payoutLedgerEmpty => 'مفيش حركات لسه';

  @override
  String get payoutStatusApproved => 'تمت الموافقة';

  @override
  String get payoutErrorBalance => 'المبلغ أكبر من رصيدك المتاح.';

  @override
  String get payoutErrorPending => 'عندك طلب سحب تحت المراجعة بالفعل.';

  @override
  String get payoutErrorAmount => 'أدخل مبلغاً صحيحاً (حتى خانتين عشريتين).';

  @override
  String get payoutErrorGeneric => 'مقدرناش نكمّل العملية. جرّب تاني.';

  @override
  String get payoutErrorForbidden => 'مش معاك صلاحية للعملية دي.';

  @override
  String get adminPayoutRequests => 'طلبات السحب';

  @override
  String get adminPayoutNone => 'مفيش طلبات سحب معلقة';

  @override
  String get adminPayoutApproveBody =>
      'الموافقة وخصم المبلغ ده من رصيد التاجر:';

  @override
  String get adminPayoutApproved => 'تمت الموافقة على السحب';

  @override
  String get adminPayoutRejected => 'طلب السحب اترفض';

  @override
  String get payoutErrorMerchantUnsupported =>
      'السحب مش مدعوم لسه للحسابات اللي عندها أكتر من محل أو من غير محل.';

  @override
  String get adminPayoutManualNote =>
      'الموافقة تسجّل الخصم في حساب التاجر فقط. التحويل الفعلي (إنستاباي أو فودافون كاش أو نقداً) يتم يدوياً بواسطة الفريق.';

  @override
  String get adminWithdrawalApproveBody =>
      'وافق على السحب ده. المبلغ اتحجز من رصيد الكابتن وقت الطلب.';

  @override
  String get adminWithdrawalApproved => 'تمت الموافقة على السحب';

  @override
  String get adminWithdrawalRejected =>
      'السحب اترفض، والمبلغ المحجوز رجع للكابتن';

  @override
  String get adminWithdrawalMarkedPaid => 'السحب اتعلّم كمدفوع';

  @override
  String get adminWithdrawalMarkPaid => 'تعيين كمدفوع';

  @override
  String get adminWithdrawalMarkPaidBody =>
      'تسجّل إن التحويل البنكي للسحب ده اتعمل؟';

  @override
  String get adminWithdrawalManualNote =>
      'الموافقة بتسمح بالتحويل بس. المبلغ اتحجز من رصيد الكابتن وقت الطلب، وتعليمه كمدفوع بيسجل إن التحويل البنكي اتعمل.';

  @override
  String get adminWithdrawalRejectHint => 'السبب اللي الكابتن هيشوفه';

  @override
  String get adminWithdrawalNone => 'مفيش طلبات سحب';

  @override
  String get adminPayoutReverse => 'عكس السحب';

  @override
  String get adminPayoutReverseHint => 'السبب اللي التاجر هيشوفه';

  @override
  String get adminPayoutReversed => 'السحب اترجّع';

  @override
  String get adminPayoutMarkedPaid => 'السحب اتعلّم كمدفوع';

  @override
  String get adminPayoutMarkPaid => 'تعيين كمدفوع';

  @override
  String get adminPayoutMarkPaidBody =>
      'تسجّل إن التحويل البنكي للسحب ده اتعمل؟';

  @override
  String get payoutStatusReversed => 'اترجّع';

  @override
  String get cartConflictTitle => 'عربتك فيها منتجات من متجر تاني';

  @override
  String cartConflictMessage(String merchantName) {
    return 'عندك حاجات من $merchantName. لو ضفت المنتج ده، هنمسحهم ونبدأ عربة جديدة من المتجر ده.';
  }

  @override
  String get cartConflictStartNew => 'ابدأ عربة جديدة';

  @override
  String get cartConflictMultiTitle => 'تضيف من متجر تاني؟';

  @override
  String cartConflictMultiMessage(String merchantName) {
    return 'عربتك فيها حاجات من $merchantName. تقدر تضيف من المتجر ده كمان - هيتضاف 5 ج بس على التوصيل للمتجر الزيادة.';
  }

  @override
  String get cartConflictMultiAdd => 'أضف من متجر تاني (+5 ج)';

  @override
  String get cartMultiStoreFeeNote => 'كل متجر زيادة عليه +5 ج توصيل';

  @override
  String get cartOtherStoresLabel => 'عربتك فيها حاجات من متاجر تانية';

  @override
  String checkoutOrdersPartialFailure(int count) {
    return 'اتعملت طلبات من $count متاجر، بس حصلت مشكلة في الباقي. اللي اتعمل هتلاقيه في طلباتي.';
  }

  @override
  String get checkoutOrdersAlreadyPlaced =>
      'الطلبات دي اتعملت قبل كده. هتلاقيها في طلباتي.';

  @override
  String get fulfillmentTypeLabel => 'نوع التوصيل';

  @override
  String get fulfillmentTypeDelivery => 'توصيل';

  @override
  String get fulfillmentTypeShipping => 'شحن';

  @override
  String get fulfillmentTypeHelper =>
      'المتجر اللي بيشحن للمحافظات مبتتضافش مع متاجر تانية في نفس العربة.';

  @override
  String get appSection => 'التطبيق';

  @override
  String get chooseAppLanguage => 'اختر لغة التطبيق';

  @override
  String get languageChangeAnytime => 'تقدر تغيّر لغة التطبيق في أي وقت.';

  @override
  String get contactUs => 'تواصل معنا';

  @override
  String get adminDeliveryPricing => 'تسعير التوصيل';

  @override
  String get adminDeliveryPricingNote =>
      'التغييرات تسري على طلبات التوصيل الجديدة فقط. الطلبات الحالية تحتفظ بسعرها.';

  @override
  String get adminPricingBaseFee => 'رسوم البداية';

  @override
  String get adminPricingPerKm => 'سعر الكيلومتر';

  @override
  String get adminPricingPerKg => 'سعر الكيلوجرام';

  @override
  String get adminPricingMinFee => 'الحد الأدنى للأجرة';

  @override
  String get adminPricingPriorityX => 'معامل الأولوية';

  @override
  String get adminPricingExpressX => 'معامل السريع';

  @override
  String get adminPricingActive => 'مفعّل';

  @override
  String get adminPricingInvalid =>
      'أدخل أرقامًا صحيحة. رسوم البداية والحد الأدنى حتى 500، وسعر الكيلومتر والكيلوجرام حتى 50، والمعاملات بين 1 و3.';

  @override
  String get adminPricingNotSaved =>
      'ماتحفظش. معندكش صلاحية تعديل تسعير التوصيل.';

  @override
  String get adminPricingDisableWarning =>
      'لو وقفت الخيار ده، الطلبات الجديدة من النوع ده هتتمنع لحد ما تفعّله تاني.';

  @override
  String adminPricingConfirmSample(String fare) {
    return 'سعر تقريبي لـ 5 كم و1 كجم عادي: $fare';
  }

  @override
  String get adminPricingConfirmOff =>
      'الخدمة دي هتتوقف، والطلبات الجديدة هتتمنع.';

  @override
  String get permShopTypesManage => 'إدارة أنواع المحلات';

  @override
  String get adminPricingSaved => 'التسعير اتحفظ';

  @override
  String get adminPricingReadOnly =>
      'تعديل الأسعار لمديري الدولة والمالك بس. تقدر تشوفها هنا.';

  @override
  String adminPricingConfirmTitle(String service) {
    return 'حفظ تسعير $service؟';
  }

  @override
  String get adminPricingConfirmNewOnly => 'يسري على الطلبات الجديدة فقط.';

  @override
  String get loginSecurityTitle => 'الدخول والأمان';

  @override
  String get showSavedPassword => 'إظهار كلمة المرور المحفوظة';

  @override
  String get savedPasswordTitle => 'كلمة المرور المحفوظة';

  @override
  String get noSavedPassword =>
      'مفيش كلمة سر محفوظة على الموبايل ده. فعّل الدخول بالبصمة عشان تتحفظ هنا.';

  @override
  String get deviceLockReason => 'أكّد أنك أنت ببصمتك أو بقفل الهاتف';

  @override
  String get deviceLockFailed => 'مقدرناش نتأكد إنك إنت. مفيش حاجة اتغيرت.';

  @override
  String get setLoginPassword => 'تعيين أو تغيير كلمة مرور الدخول';

  @override
  String get setLoginPasswordHint =>
      'استخدم كلمة السر دي مع إيميلك أو اسم المستخدم عشان تسجّل دخول.';

  @override
  String get loginPasswordSaved =>
      'كلمة السر اتحفظت. تقدر تسجّل دخول بيها دلوقتي.';

  @override
  String get changeEmail => 'تغيير البريد الإلكتروني';

  @override
  String get changeEmailHint =>
      'هنبعت رابط تأكيد على العنوان الجديد. بريدك مش هيتغير غير بعد ما تفتح الرابط.';

  @override
  String get newEmailLabel => 'البريد الجديد';

  @override
  String get emailChangeSent =>
      'افتح بريدك الجديد واضغط على الرابط لتأكيد التغيير.';

  @override
  String get adminWorkRequests => 'طلبات اعمل معنا';

  @override
  String get workRequestsEmpty => 'مفيش طلبات معلقة';

  @override
  String get workRequestsEmptyApproved => 'مفيش طلبات مقبولة';

  @override
  String get workRequestsEmptyRejected => 'مفيش طلبات مرفوضة';

  @override
  String get workRequestsEmptyAll => 'مفيش طلبات لسه';

  @override
  String get workRequestsOwnerOnly => 'مراجعة الطلبات للمالك فقط';

  @override
  String get workRequestDetails => 'تفاصيل الطلب';

  @override
  String get workRequestViewDetails => 'عرض التفاصيل';

  @override
  String get workRequestSubmittedAt => 'تاريخ التقديم';

  @override
  String get workRequestsTitleShort => 'طلبات العمل';

  @override
  String get workRequestFilterType => 'النوع';

  @override
  String get workRequestRejectTitle => 'رفض الطلب';

  @override
  String get workRequestReasonRequired => 'سبب الرفض مطلوب';

  @override
  String get workRequestNoDocuments => 'مفيش مستندات مرفقة';

  @override
  String get workRequestTypeAreaAdmin => 'مسؤول منطقة';

  @override
  String get workRequestFieldFullName => 'الاسم الكامل';

  @override
  String get workRequestFieldService => 'الخدمة';

  @override
  String get workRequestFieldWhy => 'ليه عايز يشتغل معانا';

  @override
  String get workRequestDocuments => 'المستندات';

  @override
  String get adminUrgentInbox => 'محتاج تدخلك دلوقتي';

  @override
  String get workRequestTypeMerchant => 'تاجر';

  @override
  String get workRequestTypeProvider => 'تاجر (خدمات)';

  @override
  String get workRequestTypeDriver => 'كابتن توصيل';

  @override
  String get workRequestIdCard => 'صورة البطاقة';

  @override
  String get workRequestViewIdCard => 'عرض صورة البطاقة';

  @override
  String get workRequestNoIdCard => 'مفيش صورة بطاقة (مش مطلوبة للتاجر)';

  @override
  String get workRequestOptionalDocs => 'مستندات اختيارية مرفقة';

  @override
  String get workRequestDrivingLicense => 'رخصة القيادة';

  @override
  String get workRequestTradeLicense => 'الرخصة التجارية';

  @override
  String get workRequestCommercialRegister => 'السجل التجاري';

  @override
  String get workRequestConfirmApprove =>
      'تقبل الطلب ده؟ العضو هيتحول للنوع المطلوب وهيوصله دعوة لتحميل التطبيق المناسب.';

  @override
  String get authOr => 'أو';

  @override
  String get authContinueWithGoogle => 'المتابعة بحساب Google';

  @override
  String get authContinueWithFacebook => 'المتابعة بحساب Facebook';

  @override
  String get authLoginIdentifierHint =>
      'رقم الموبايل أو اسم المستخدم أو الإيميل';

  @override
  String get forgotPasswordIntro =>
      'لا تقلق! أدخل إيميلك وسنرسل لك رابط إعادة التعيين';

  @override
  String get forgotPasswordSendLink => 'إرسال الرابط';

  @override
  String get forgotPasswordSent =>
      'لو الإيميل ده مسجل عندنا، رابط إعادة التعيين هيوصلك في كام دقيقة. بص كمان في مجلد السبام.';

  @override
  String get forgotPasswordEmailInvalid => 'اكتب الإيميل المسجل به حسابك.';

  @override
  String get biometricSignInFirst =>
      'سجّل دخولك مرة واحدة أولاً بكلمة المرور، وبعدها يشتغل الدخول بالبصمة.';

  @override
  String forgotPasswordResendIn(int seconds) {
    return 'إعادة الإرسال بعد $seconds ث';
  }

  @override
  String get authFullNameHint => 'الاسم بالكامل';

  @override
  String get authMobileHint => 'رقم الموبايل';

  @override
  String get authAgreeTo => 'أوافق على';

  @override
  String get authTermsLink => 'الشروط والأحكام';

  @override
  String get authTermsRequired => 'لازم توافق على الشروط والأحكام للمتابعة.';

  @override
  String get authHaveAccount => 'عندك حساب بالفعل؟';

  @override
  String get authSessionExpired => 'انتهت الجلسة. سجّل دخولك من جديد.';

  @override
  String get authInvalidCredentials =>
      'بيانات الدخول أو كلمة المرور غير صحيحة.';

  @override
  String get authTooManyAttempts => 'محاولات كتير. حاول تاني بعد شوية.';

  @override
  String get authSignupFailed =>
      'مقدرناش نعمل حسابك دلوقتي. جرّب تاني بعد شوية.';

  @override
  String get authApplicantHint =>
      'جديد معنا؟ أنشئ حساب عميل أولًا ثم اضغط \"اعمل معنا\" من ملفك الشخصي لتقديم طلبك.';

  @override
  String get resetPasswordTitle => 'تعيين كلمة مرور جديدة';

  @override
  String get resetPasswordIntro => 'اختر كلمة مرور جديدة لحسابك.';

  @override
  String get resetPasswordSave => 'حفظ كلمة المرور';

  @override
  String get resetPasswordDone =>
      'كلمة السر اتغيرت. سجّل دخول بكلمة السر الجديدة.';

  @override
  String get resetPasswordFailed =>
      'مقدرناش نغيّر كلمة السر. يمكن الرابط انتهت صلاحيته. اطلب رابط جديد.';

  @override
  String get workSvcMotorcycle => 'موتوسيكل';

  @override
  String get workSvcTukTuk => 'توك توك';

  @override
  String get workSvcTricycle => 'تروسيكل';

  @override
  String get workSvcCar => 'سيارة';

  @override
  String get workSvcRestaurant => 'مطعم';

  @override
  String get workSvcCafe => 'كافيه';

  @override
  String get workSvcBakery => 'مخبز';

  @override
  String get workSvcSweets => 'حلويات';

  @override
  String get workSvcGrocery => 'بقالة';

  @override
  String get workSvcSupermarket => 'سوبر ماركت';

  @override
  String get workSvcFashion => 'ملابس';

  @override
  String get workSvcElectronics => 'إلكترونيات';

  @override
  String get workSvcGeneral => 'متنوع';

  @override
  String get workSvcPlumbing => 'سباكة';

  @override
  String get workSvcElectrical => 'كهرباء';

  @override
  String get workSvcCleaning => 'تنظيف';

  @override
  String get workSvcHandyman => 'صيانة عامة';

  @override
  String get workSvcCarpentry => 'نجارة';

  @override
  String get workSvcAcMaintenance => 'صيانة تكييف';

  @override
  String get workSvcPainting => 'دهانات';

  @override
  String get workSvcPestControl => 'مكافحة حشرات';

  @override
  String get workSvcApplianceRepair => 'صيانة أجهزة';

  @override
  String get workSvcDoctor => 'طبيب';

  @override
  String get workSvcClinic => 'عيادة';

  @override
  String get workSvcHomeServices => 'خدمات منزلية';

  @override
  String get workSvcAdvertising => 'إعلان وترويج';

  @override
  String get workSvcOther => 'أخرى';

  @override
  String get workWithUsTitle => 'اعمل معنا';

  @override
  String get workWithUsSubtitle => 'اختر نوع الحساب وقدّم طلبك';

  @override
  String get workWithUsChooseService => 'اختر الخدمة';

  @override
  String get workWithUsChooseVehicle => 'اختر المركبة';

  @override
  String get workWithUsBusinessName => 'اسم المحل أو النشاط';

  @override
  String get workWithUsFullName => 'الاسم الكامل';

  @override
  String get workWithUsIdPhoto => 'صورة البطاقة الشخصية';

  @override
  String get workWithUsRequired => 'مطلوب';

  @override
  String get workWithUsOptional => 'اختياري';

  @override
  String get workWithUsDrivingLicense => 'رخصة المركبة';

  @override
  String get workWithUsTradeLicense => 'الرخصة التجارية / البطاقة الضريبية';

  @override
  String get workWithUsCommercialRegister => 'السجل التجاري';

  @override
  String get workWithUsOptionalNote =>
      'المستندات الاختيارية غير مطلوبة الآن ويمكن إضافتها لاحقًا';

  @override
  String get workWithUsSubmit => 'إرسال الطلب';

  @override
  String get workWithUsReviewNote => 'الإدارة هتراجع طلبك قبل التفعيل';

  @override
  String get workWithUsAttached => 'اترفق';

  @override
  String get workWithUsPendingTitle => 'طلبك قيد المراجعة';

  @override
  String get workWithUsPendingBody => 'سنخبرك فور قرار الإدارة.';

  @override
  String get workWithUsCancel => 'إلغاء الطلب';

  @override
  String get workWithUsCancelled => 'الطلب اتلغى.';

  @override
  String get workWithUsRejectedTitle => 'طلبك السابق ماتوافقش عليه';

  @override
  String get workWithUsSent => 'طلبك اتبعت. هنقولك بعد المراجعة.';

  @override
  String get workWithUsIdRequired => 'صورة البطاقة مطلوبة.';

  @override
  String get workWithUsNameRequired => 'اكتب اسم المحل أو النشاط.';

  @override
  String get workWithUsFullNameRequired => 'اكتب اسمك الكامل.';

  @override
  String get workWithUsServiceRequired => 'اختر من القائمة أولًا.';

  @override
  String get workWithUsErrPending => 'عندك طلب تحت المراجعة بالفعل.';

  @override
  String get workWithUsErrRate => 'طلبات كتير النهاردة. جرّب تاني بكرة.';

  @override
  String get workWithUsErrUpload => 'مقدرناش نرفع الملف. جرّب تاني.';

  @override
  String get workWithUsErrNotEligible => 'الطلب ده لحسابات العملاء النشطة بس.';

  @override
  String get workWithUsAreaAdminRole =>
      'مسؤول منطقة: بتشرف على منطقة كاملة — تزور المحلات، تسجّلها على المنصة، تعلّمهم استخدامها، وترفع لنا أي مشكلة في منطقتك. الطلب بيروح للمكتب، وهم بيتواصلوا معاك مباشرة.';

  @override
  String get workWithUsAreaAdminRegion => 'المنطقة اللي هتشرف عليها';

  @override
  String get workWithUsAreaAdminWhy => 'ليه عايز تشتغل معانا؟';

  @override
  String get workWithUsAreaAdminWhyRequired => 'اكتب سبب تقديمك.';

  @override
  String get workWithUsAreaAdminTermsAccept => 'أوافق على شروط الدور';

  @override
  String get workWithUsAreaAdminTermsRequired => 'لازم توافق على الشروط الأول.';

  @override
  String get workWithUsAreaAdminTermsClosed =>
      'التقديم على دور مسؤول المنطقة مش مفتوح حاليًا. جرّب تاني قريب.';

  @override
  String get workWithUsAreaAdminRegionRequired => 'اختر المنطقة الأول.';

  @override
  String get workWithUsAreaAdminAlready => 'انت مسؤول منطقة بالفعل.';

  @override
  String workWithUsRejectedReason(String reason) {
    return 'السبب: $reason';
  }

  @override
  String get workApprovedTitle => 'مبروك! تمت الموافقة على طلبك';

  @override
  String get workApprovedBody =>
      'حسابك اتفعّل. نزّل التطبيق المناسب ليك وسجّل دخول بنفس بياناتك.';

  @override
  String get workApprovedDownload => 'تحميل التطبيق';

  @override
  String get workApprovedLater => 'لاحقًا';

  @override
  String get authSignupClosedTitle => 'التسجيل الجديد يفتح قريبًا';

  @override
  String get authSignupClosedBody =>
      'نجهّز لاستقبال أعضاء جدد. لو عندك حساب بالفعل، سجّل دخولك من الأسفل.';

  @override
  String get authSignupClosedGoogle =>
      'ويمكنك أيضًا المتابعة بحساب Google من شاشة تسجيل الدخول.';

  @override
  String get authSignupBusy =>
      'عدد كبير من الناس بيسجلوا دلوقتي. حاول تاني بعد دقايق.';

  @override
  String get authSignupWait => 'استنى دقيقة وبعدين حاول تاني.';

  @override
  String get linkExpiredTitle => 'الرابط ده مش شغال تاني';

  @override
  String get linkExpiredBody =>
      'الرابط انتهت صلاحيته أو اتستخدم قبل كده. لو حسابك لسه مش مفعّل، سجّل دخولك وهنعرض عليك نبعتلك رسالة تفعيل جديدة. ولو بتغيّر كلمة المرور، اطلب رابط جديد.';

  @override
  String get verifiedBadgeTitle => 'الشارة الموثقة';

  @override
  String get verifiedBadgeGranted => 'الحساب موثق';

  @override
  String get verifiedBadgeNotGranted => 'الحساب غير موثق';

  @override
  String get verifiedBadgeGrant => 'منح شارة التوثيق';

  @override
  String get verifiedBadgeRevoke => 'سحب شارة التوثيق';

  @override
  String get verifiedBadgeDone => 'شارة التوثيق اتحدّثت';

  @override
  String get verifiedBadgeDocsMissing => 'المستندات المطلوبة غير مكتملة';

  @override
  String get verifiedBadgeReviewIncomplete => 'مراجعة الحساب لسه مكملتش';

  @override
  String get verifiedBadgeNoPermission => 'معندكش صلاحية تمنح التوثيق';

  @override
  String get verifiedBadgeOwnerOnly =>
      'منح التوثيق للمالك أو لمن أعطاه المالك الصلاحية فقط';

  @override
  String get verifiedBadgeDocIdCard => 'البطاقة الشخصية';

  @override
  String get verifiedBadgeDocDrivingLicense => 'رخصة القيادة';

  @override
  String get verifiedBadgeDocTradeLicense => 'الرخصة التجارية';

  @override
  String get verifiedBadgeDocCommercialRegister => 'السجل التجاري';

  @override
  String verifiedBadgeMissingDocs(String docs) {
    return 'المستندات الناقصة: $docs';
  }

  @override
  String get workApprovedRibbon => 'مبروك!';

  @override
  String get workApprovedLine => 'تمت الموافقة على طلبك.';

  @override
  String workApprovedAs(String role) {
    return 'بقيت تقدر تشتغل معانا بصفتك $role.';
  }

  @override
  String get workRoleDriver => 'كابتن توصيل';

  @override
  String get workRoleMerchant => 'تاجر';

  @override
  String get workRoleProvider => 'مقدّم خدمة';

  @override
  String get workApprovedDownloadDriver => 'تحميل تطبيق الكابتن';

  @override
  String get workApprovedDownloadMerchant => 'تحميل تطبيق التاجر';

  @override
  String get workApprovedDownloadProvider => 'تحميل تطبيق مقدّم الخدمة';

  @override
  String get saveAccountPromptTitle => 'تحفظ الحساب ده على الموبايل ده؟';

  @override
  String get saveAccountPromptMessage =>
      'الحفظ بيفعّل كمان طلب البصمة أو قفل الجهاز كل مرة تفتح التطبيق. وفي المرة الجاية تقدر تدخل من زرار الحسابات المحفوظة. كلمة السر بتفضل مشفّرة على الموبايل ده بس.';

  @override
  String get saveAccountNoThanks => 'لا، شكرًا';

  @override
  String get verifiedCelebrationLine => 'حسابك اتوثّق.';

  @override
  String verifiedCelebrationAs(String role) {
    return 'حسابك اتوثّق بصفتك $role.';
  }

  @override
  String get verifiedCelebrationBodyGeneric => 'حسابك اتوثّق دلوقتي.';

  @override
  String get verifiedCelebrationGreat => 'رائع';

  @override
  String get activatedCelebrationLine => 'حسابك أصبح مفعّلًا.';

  @override
  String get activatedCelebrationBody => 'إيميلك اتأكد. أهلاً بيك في دلوقتي!';

  @override
  String get activatedCelebrationContinue => 'متابعة';

  @override
  String get biometricNeedsPassword =>
      'الدخول بالبصمة محتاج كلمة سر. حسابك متسجل بجوجل أو فيسبوك ومفيش له كلمة سر لسه: استخدم «نسيت كلمة السر» في شاشة الدخول تعيّن واحدة وارجع هنا.';

  @override
  String get biometricNeedsIdentifier =>
      'أضف اسم مستخدم أو رقم هاتف لملفك الشخصي أولاً ثم فعّل الدخول بالبصمة.';

  @override
  String get adminHeroGmv => 'إجمالي المبيعات (GMV)';

  @override
  String get adminHeroAccrued => 'مستحقة (غير محققة)';

  @override
  String get adminAllActions => 'كل الإجراءات';

  @override
  String get adminHeroDelivered => 'الطلبات المُسلَّمة';

  @override
  String get adminHeroAllTime => 'منذ البداية';

  @override
  String get opProofVisible => 'التاجر هيشوف صورة الإيصال اللي هترفقها.';

  @override
  String get opOwnerOnly => 'إدارة المدفوعات متاحة لمالك المتجر فقط.';

  @override
  String get adminNotifUnreadTab => 'غير المقروءة';

  @override
  String adminNotifUnreadCount(int count) {
    return '$count غير مقروء';
  }

  @override
  String get adminNotifAllRead => 'مفيش غير مقروء';

  @override
  String get adminNavFinance => 'المالية';

  @override
  String get adminNavMembers => 'الأعضاء';

  @override
  String get adminNavMore => 'المزيد';

  @override
  String get savedAccountsTitle => 'الحسابات المحفوظة';

  @override
  String get savedAccountNeedsPassword => 'سجّل الدخول بكلمة المرور';

  @override
  String get saveAccountOffNotice =>
      'حفظ الحساب بالبصمة مقفول على التليفون ده. تقدر تفعّله تاني من الزرار في شاشة الدخول.';

  @override
  String get chooseSavedAccount => 'اختر حسابًا';

  @override
  String get saveAccountPromptMessageV2 =>
      'بيانات دخولك تتحفظ مشفّرة على التليفون وتتفتح ببصمتك. لما تسجّل خروج، الحساب بيفضل مسجّل على التليفون ده لحد ما تمسحه.';

  @override
  String get saveAccountSwitchLabel => 'احفظ الحساب (دخول بالبصمة)';

  @override
  String get savedAccountStaysSignedIn =>
      'الحساب ده هيفضل مسجّل على التليفون ده. امسحه من الحسابات المحفوظة عشان تسجّل خروجه.';

  @override
  String get accountRemovedPendingRevoke =>
      'اتمسح من التليفون. هيتسجّل خروجه من السيرفر أول ما ترجع أونلاين.';

  @override
  String get fingerprintSavedAccountsOff =>
      'الحسابات المحفوظة محتاجة بصمة مضبوطة على التليفون.';

  @override
  String get setPasswordPromptTitle => 'عيّن كلمة مرور';

  @override
  String get setPasswordPromptMessage =>
      'دخلت بجوجل. ضيف كلمة مرور عشان تقدر تدخل كمان باسم المستخدم أو رقم التليفون.';

  @override
  String get setPasswordLater => 'بعدين';

  @override
  String get setPasswordNow => 'عيّن كلمة المرور';

  @override
  String get signOutAllDevices => 'تسجيل الخروج من كل الأجهزة';

  @override
  String get signOutAllDevicesConfirm =>
      'هيتسجّل خروج حسابك من كل مكان حتى التليفون ده. تكمل؟';

  @override
  String get passwordSetOthersSignedOut =>
      'اتضبطت كلمة المرور. الأجهزة التانية اتسجّل منها خروج.';

  @override
  String get welcomeBackLabel => 'أهلاً بك مجددًا،';

  @override
  String get signInWithFingerprint => 'الدخول ببصمة الإصبع';

  @override
  String get usePasswordInstead => 'استخدم كلمة السر بدل كده';

  @override
  String get switchAccount => 'تبديل الحساب';

  @override
  String get addAnotherAccount => 'إضافة حساب آخر';

  @override
  String get removeFromThisPhone => 'شيل الحساب ده من الموبايل ده';

  @override
  String get turnOnFingerprintTitle => 'تفعيل الدخول بالبصمة؟';

  @override
  String get turnOnFingerprintYes => 'نعم، فعّل';

  @override
  String get turnOnFingerprintNotNow => 'ليس الآن';

  @override
  String removeSessionConfirm(String name) {
    return 'تشيل $name من الموبايل ده؟ هيتسجل خروجه من الموبايل ده ومن كل أجهزتك التانية، والدخول بالبصمة هيتوقف.';
  }

  @override
  String get accountRemovedNotRevoked =>
      'اتشال من الموبايل ده، بس مش قادرين نسجّل خروجه من السيرفر. عشان تقفل جلساته على الأجهزة التانية، سجّل دخول واستخدم «تسجيل الخروج من كل الأجهزة».';

  @override
  String get fingerprintLoginToggleTitle => 'الدخول بالبصمة';

  @override
  String get fingerprintLoginToggleSubtitle =>
      'سجّل دخول للحساب ده على الموبايل ده ببصمة صباعك.';

  @override
  String get fingerprintLoginTurnedOff =>
      'الدخول بالبصمة اتوقف. الموبايل ده هيفضل مسجّل لحد ما تسجّل خروج.';

  @override
  String get adminFinanceTools => 'الأدوات المالية';

  @override
  String get financeMerchantCommission => 'عمولة التجار';

  @override
  String get commissionSpecificAccount => 'حساب محدد';

  @override
  String get markDelivering => 'تعيين كجاري التوصيل';

  @override
  String adminOrdersToday(int count) {
    return 'طلبات اليوم: $count';
  }

  @override
  String get adminOrderStatusUpdated => 'حالة الطلب اتحدّثت';

  @override
  String get adminOrderMsgUnauthenticated => 'سجّل دخول تاني.';

  @override
  String get adminOrderMsgNotFound => 'الطلب غير موجود.';

  @override
  String get adminOrderMsgForbidden => 'معندكش صلاحية تعدّل الطلب ده.';

  @override
  String get adminOrderMsgInvalidStatus => 'الحالة دي مش صالحة.';

  @override
  String get adminOrderMsgTerminal => 'الطلب ده مقفول بالفعل.';

  @override
  String get adminOrderMsgCompletionFlow =>
      'التسليم بيتم من التاجر أو الكابتن، مش من هنا.';

  @override
  String get adminOrderMsgInvalidTransition =>
      'مش هينفع ننقل الطلب للحالة دي دلوقتي.';

  @override
  String get adminOrderMsgDriverRequired => 'عيّن سائقًا أولًا.';

  @override
  String get adminOrderMsgAssignedFlow =>
      'الطلب ده بيتدار من التوصيل المرتبط بيه.';

  @override
  String get adminDeliveryCancelTitle => 'إلغاء التوصيل';

  @override
  String get adminOrderMsgReasonRequired => 'اكتب السبب الأول.';

  @override
  String get adminDeliveryMsgLinkedToOrder =>
      'التوصيل ده تابع لطلب. غيّره من الطلب نفسه.';

  @override
  String get adminDeliveryMsgNotDelivery => 'ده مش توصيل.';

  @override
  String get adminDeliveryMsgProofRequired =>
      'لازم صورة إثبات التسليم أو تحصيل الكاش الأول.';

  @override
  String get adminDeliveryMsgPaymentSettled =>
      'التوصيل ده مدفوع بالفعل. الغيه من الطلب علشان يتردله المبلغ.';

  @override
  String get adminDeliveryMsgInCustody =>
      'البضاعة مع الكابتن. ده بلاغ مش إلغاء.';

  @override
  String get adminOrderMsgNotCancellable => 'الطلب ده مابقاش ينفع يتلغي.';

  @override
  String get adminOrderMsgOutForDelivery => 'الطلب في الطريق ولا يمكن إلغاؤه.';

  @override
  String get adminOrderCancelConfirmTitle => 'تلغي الطلب ده؟';

  @override
  String get adminOrderCancelConfirmBody =>
      'لو العميل دفع، المبلغ بيرجع لمحفظته، والكمية بترجع للمخزن. مش هينفع ترجّع الخطوة دي.';

  @override
  String get adminOrderKeepOrder => 'الإبقاء على الطلب';

  @override
  String adminActiveOrdersBadge(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count طلب نشط',
      many: '$count طلبًا نشطًا',
      few: '$count طلبات نشطة',
      two: 'طلبان نشطان',
      one: 'طلب نشط واحد',
      zero: 'لا طلبات نشطة',
    );
    return '$_temp0';
  }

  @override
  String adminPendingMerchantsBadge(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count تاجر قيد المراجعة',
      many: '$count تاجرًا قيد المراجعة',
      few: '$count تجار قيد المراجعة',
      two: 'تاجران قيد المراجعة',
      one: 'تاجر واحد قيد المراجعة',
      zero: 'لا تجار قيد المراجعة',
    );
    return '$_temp0';
  }

  @override
  String get homeSearchPill => 'دوّر';

  @override
  String get homeSearchHint => 'دوّر على أكل، ماركت…';

  @override
  String get homeSearchRecentTitle => 'آخر ما دوّرت عليه';

  @override
  String get homeSearchRecentClear => 'مسح';

  @override
  String get homeSearchSuggestTitle => 'اقتراحات';

  @override
  String get homeSearchSectionCategories => 'فئات';

  @override
  String get homeSearchSectionMerchants => 'متاجر وخدمات';

  @override
  String get homeSearchRemoveRecent => 'حذف من السجل';

  @override
  String get homeLocationCollapse => 'إخفاء الموقع';

  @override
  String get homeLocationShow => 'اعرض موقعي';

  @override
  String get homeSuggestRestaurants => 'مطاعم قريبة منك';

  @override
  String get homeSuggestSupermarkets => 'سوبر ماركت';

  @override
  String get homeSuggestFruitVeg => 'فاكهة وخضار';

  @override
  String homeAreYouIn(String village) {
    return 'هل أنت في $village؟';
  }

  @override
  String get homeAreaSaved => 'منطقتك اتحفظت';

  @override
  String get homeChange => 'تغيير';

  @override
  String get homeChooseAnotherArea => 'اختيار منطقة أخرى';

  @override
  String get homeDismiss => 'تجاهل';

  @override
  String get homeCloseSearch => 'إغلاق البحث';

  @override
  String get homeYourLocation => 'موقعك';

  @override
  String get homeSearchSeeAll => 'عرض كل النتائج';

  @override
  String get orderChatWithStore => 'تحدث مع المتجر';

  @override
  String get orderChatWithDriver => 'تحدث مع الكابتن';

  @override
  String get orderChatClosedMerchant => 'المتجر أنهى المحادثة. تقدر تقراها بس.';

  @override
  String get orderChatClosedDriver => 'الكابتن أنهى المحادثة. تقدر تقراها بس.';

  @override
  String get orderChatClosedAdmin => 'الدعم أنهى المحادثة. تقدر تقراها بس.';

  @override
  String get orderChatClosedRated => 'المحادثة اتقفلت: الطلب اتسلم واتقيّم.';

  @override
  String get orderChatClosedAuto => 'المحادثة اتقفلت تلقائي بعد يوم.';

  @override
  String get orderChatClosedCancelled => 'المحادثة اتقفلت لأن الطلب اتلغى.';

  @override
  String get orderChatRate => 'قيّم المحادثة';

  @override
  String get orderChatRatedThanks => 'شكرا على تقييمك.';

  @override
  String get orderChatComplain => 'إبلاغ عن مشكلة';

  @override
  String get orderChatComplainSent => 'وصل بلاغك للفريق.';

  @override
  String get orderChatCategoryConduct => 'سلوك غير لائق في المحادثة';

  @override
  String get orderChatCategoryNotAsExpected => 'الطلب مش زي المتوقع';

  @override
  String get orderChatErrNotActive =>
      'المحادثة بتتفتح بعد ما المتجر يأكد طلبك.';

  @override
  String get orderChatErrClosed => 'المحادثة دي مقفولة.';

  @override
  String get orderChatErrForbidden => 'مش مسموح لك تستخدم المحادثة دي.';

  @override
  String get orderChatErrNoDriver => 'لسه مفيش كابتن متعين للطلب ده.';

  @override
  String get orderChatErrAlreadyClosed => 'المحادثة دي مقفولة بالفعل.';

  @override
  String get orderChatErrAlreadyComplained =>
      'انت بلغت عن المحادثة دي قبل كده.';

  @override
  String get orderChatErrInvalidCategory => 'اختار نوع بلاغ صحيح.';

  @override
  String get orderChatErrInvalidRating => 'اختار من 1 لـ 5 نجوم.';

  @override
  String get orderChatErrNotRateable =>
      'تقدر تقيّم المحادثة بعد ما الطلب يتسلم.';

  @override
  String get orderChatCloseConfirm =>
      'تقفل المحادثة؟ محدش هيقدر يبعت رسايل جديدة، بس تقدر تقراها.';

  @override
  String get checkoutPinHint =>
      'يبقى دبوس التوصيل عند نقطة الخريطة. استخدم زر الخريطة لتحريكه.';

  @override
  String get quickRateTitle => 'إيه رأيك في آخر طلب؟';

  @override
  String get quickRateLater => 'مش دلوقتي';

  @override
  String quickRateStarLabel(int n) {
    return '$n من 5 نجوم';
  }

  @override
  String get orderChatClose => 'إغلاق المحادثة';

  @override
  String get orderChatWithCustomer => 'تحدث مع العميل';

  @override
  String get earningsToday => 'اليوم';

  @override
  String get dailyTargetSet => 'حدد هدفًا';

  @override
  String get dailyTargetEditButton => 'تعديل الهدف';

  @override
  String get dailyTargetEdit => 'الهدف اليومي';

  @override
  String get dailyTargetReached => 'وصلت للهدف. عمل رائع!';

  @override
  String dailyTargetProgress(String earned, String target) {
    return '$earned من $target';
  }

  @override
  String get problemRadarTitle => 'رادار المشاكل';

  @override
  String get problemRadarOwnerOnly => 'الشاشة دي للمالك بس.';

  @override
  String get problemRadarAllClear => 'كله تمام';

  @override
  String get problemRadarOverallGreen => 'كل شيء تمام';

  @override
  String get problemRadarOverallAmber => 'يحتاج انتباه';

  @override
  String get problemRadarOverallRed => 'في مشكلة';

  @override
  String get problemRadarLevelGreen => 'تمام';

  @override
  String get problemRadarLevelAmber => 'انتبه';

  @override
  String get problemRadarLevelRed => 'مشكلة';

  @override
  String get problemRadarWindow15 => '15 دقيقة';

  @override
  String get problemRadarWindow60 => 'ساعة';

  @override
  String get problemRadarWindow1440 => '24 ساعة';

  @override
  String get problemRadarFilterAll => 'الكل';

  @override
  String get problemRadarClassCode => 'برمجة';

  @override
  String get problemRadarClassOps => 'تشغيل';

  @override
  String get problemRadarClassUx => 'تجربة المستخدم';

  @override
  String problemRadarWhere(String where) {
    return 'المكان: $where';
  }

  @override
  String get problemRadarSuggested => 'الإجراء المقترح';

  @override
  String problemRadarTrend(String delta) {
    return '$delta مقارنة بالفترة السابقة';
  }

  @override
  String get problemRadarDetailsTitle => 'التفاصيل';

  @override
  String problemRadarAgeMinutes(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n دقيقة',
      many: '$n دقيقة',
      few: '$n دقائق',
      two: 'دقيقتان',
      one: 'دقيقة',
      zero: 'الآن',
    );
    return '$_temp0';
  }

  @override
  String problemRadarAgeHours(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n ساعة',
      many: '$n ساعة',
      few: '$n ساعات',
      two: 'ساعتان',
      one: 'ساعة',
      zero: 'الآن',
    );
    return '$_temp0';
  }

  @override
  String problemRadarAgeDays(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n يوم',
      many: '$n يومًا',
      few: '$n أيام',
      two: 'يومان',
      one: 'يوم',
      zero: 'اليوم',
    );
    return '$_temp0';
  }

  @override
  String get problemRadarStatusPending => 'قيد الانتظار';

  @override
  String get problemRadarStatusConfirmed => 'اتأكد';

  @override
  String get problemRadarStatusPreparing => 'قيد التجهيز';

  @override
  String get problemRadarStatusReady => 'جاهز';

  @override
  String get problemRadarStatusDelivering => 'في الطريق';

  @override
  String get problemRadarStatusDelivered => 'اتسلّم';

  @override
  String get problemRadarStatusFailed => 'فشل';

  @override
  String get problemRadarStatusSent => 'اتبعت';

  @override
  String get problemRadarStatusLocked => 'مقفل';

  @override
  String get problemRadarStatusExpired => 'منتهي';

  @override
  String get problemRadarStatusWithinAllowance => 'ضمن المسموح';

  @override
  String get problemRadarStatusOverAllowance => 'فوق المسموح';

  @override
  String get problemRadarWhereMerchantConfirm =>
      'الطلبات: بانتظار تأكيد التاجر';

  @override
  String get problemRadarWhereDispatch => 'التوزيع: البحث عن كابتن';

  @override
  String get problemRadarWhereRedispatch => 'التوزيع: إعادة الإرسال';

  @override
  String get problemRadarWherePreparing => 'الطلبات: قيد التجهيز';

  @override
  String get problemRadarWhereInTransit => 'التوصيل: في الطريق';

  @override
  String get problemRadarWhereCashCollection => 'التوصيل: تحصيل النقدية';

  @override
  String get problemRadarWhereTopupReview => 'المحفظة: مراجعة الشحن';

  @override
  String get problemRadarWhereDriverDelay => 'التوصيل: تأخر الكابتن';

  @override
  String get problemRadarWherePush => 'الإشعارات: الإشعارات الفورية';

  @override
  String get problemRadarWherePayment => 'تأكيد الطلب: الدفع';

  @override
  String get problemRadarWhereVerifyOtp => 'الدخول: التحقق من الرمز';

  @override
  String get problemRadarWhereOtpSent => 'الدخول: إرسال الرمز';

  @override
  String get problemRadarNoRows => 'مفيش حاجة تتعرض للإشارة دي.';

  @override
  String problemRadarRef(String ref) {
    return '#$ref';
  }

  @override
  String get problemRadarRules => 'القواعد والحدود';

  @override
  String get problemRadarThresholdAmber => 'الانتباه من';

  @override
  String get problemRadarThresholdRed => 'المشكلة من';

  @override
  String get problemRadarRuleEnabled => 'أظهر الإشارة دي';

  @override
  String get problemRadarClassLabel => 'النوع';

  @override
  String get problemRadarActionEn => 'الإجراء المقترح (إنجليزي)';

  @override
  String get problemRadarActionAr => 'الإجراء المقترح (عربي)';

  @override
  String get problemRadarSaved => 'اتحفظ';

  @override
  String get problemRadarInvalidThreshold =>
      'قيمة المشكلة لازم تكون أكبر من أو تساوي قيمة الانتباه.';

  @override
  String get problemRadarSignalOrderPendingUnconfirmed =>
      'طلبات تنتظر تأكيد التاجر';

  @override
  String get problemRadarSignalOrderReadyNoDriver => 'طلبات جاهزة بدون كابتن';

  @override
  String get problemRadarSignalOrderDispatchFailed => 'فشل إرسال الكابتن';

  @override
  String get problemRadarSignalOrderPrepLate => 'تأخر في التحضير';

  @override
  String get problemRadarSignalOrderDeliveryLate => 'توصيل متأخر';

  @override
  String get problemRadarSignalMerchantUnanswered => 'تجار لا يردون';

  @override
  String get problemRadarSignalCashNotCollected => 'نقدية غير محصلة';

  @override
  String get problemRadarSignalTopupPendingLong => 'طلبات شحن بانتظار المراجعة';

  @override
  String get problemRadarSignalDriverDelays => 'بلاغات تأخر السائقين';

  @override
  String get problemRadarSignalPushFailed => 'إشعارات فاشلة';

  @override
  String get problemRadarSignalPaymentFailed => 'مدفوعات فاشلة';

  @override
  String get problemRadarSignalOtpLockouts => 'أرقام مقفلة من رمز التحقق';

  @override
  String get problemRadarSignalOtpExpiredUnverified => 'رموز انتهت دون استخدام';

  @override
  String get orderAgain => 'اطلب مرة أخرى';

  @override
  String get orderAgainClosed => 'المتجر مغلق الآن. جرّب مرة أخرى عند فتحه.';

  @override
  String get orderAgainNoneAvailable => 'المنتجات دي مش متاحة دلوقتي.';

  @override
  String orderAgainSomeUnavailable(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count منتج ماتضافوش: مش متاحة أو محتاجة اختيارات من صفحاتها.',
      many: '$count منتج ماتضافوش: مش متاحة أو محتاجة اختيارات من صفحاتها.',
      few: '$count منتجات ماتضافوش: مش متاحة أو محتاجة اختيارات من صفحاتها.',
      two: 'منتجين ماتضافوش: مش متاحين أو محتاجين اختيارات من صفحاتهم.',
      one: 'منتج واحد ماتضافش: مش متاح أو محتاج اختيارات من صفحته.',
      zero: 'كل المنتجات متاحة تتضاف تاني.',
    );
    return '$_temp0';
  }

  @override
  String get directTitle => 'التحويل المباشر';

  @override
  String get directMethods => 'طرق دفع العملاء';

  @override
  String get directEnable => 'استقبال تحويلات مباشرة';

  @override
  String get directExplain =>
      'العميل بيحوّل لمحلك مباشرة. أجرة التوصيل كاملة مستحقة للمنصة وبتتسوى شهريًا بعد تأكيد المالك. دي مش بيانات شحن الرصيد.';

  @override
  String get directAdd => 'إضافة طريقة دفع';

  @override
  String get directPayee => 'رقم الاستقبال أو عنوان إنستاباي';

  @override
  String get directLabel => 'اسم توضيحي (اختياري)';

  @override
  String get directWallet => 'محفظة موبايل';

  @override
  String get directInsta => 'إنستاباي';

  @override
  String get directEmpty => 'لسه مفيش طرق دفع';

  @override
  String get directEmptyHelp =>
      'ضيف لحد ٣ طرق، وبعدها فعّل التحويل المباشر لما المنصة تتيحه.';

  @override
  String get directError => 'مقدرناش نكمل الخطوة دي. حدّث وجرب تاني.';

  @override
  String get directNotLive => 'التحويل المباشر لسه مش متاح. طرق الدفع محفوظة.';

  @override
  String get directNeedMethod => 'ضيف طريقة دفع الأول.';

  @override
  String get directInvalid =>
      'راجع البيانات. عنوان الاستقبال من ٣ لـ٨٠ حرف لاتيني أو رقم أو مسافة أو @ . _ + -';

  @override
  String get directLimit => 'تقدر تحفظ لحد ٣ طرق دفع.';

  @override
  String get directRate => 'تعديلات كتير في وقت قصير. جرّب بعد شوية.';

  @override
  String get directDuplicate => 'طريقة الدفع دي محفوظة بالفعل.';

  @override
  String get directSaved => 'اتحفظ';

  @override
  String get directRemove => 'إزالة طريقة الدفع؟';

  @override
  String get directRemoveHelp =>
      'الطلبات الحالية بتحتفظ ببيانات الاستقبال الأصلية.';

  @override
  String get directDues => 'أجرة التوصيل المستحقة';

  @override
  String get directDuesHelp =>
      'أجرة التوصيل كاملة للطلبات المكتملة بالتحويل المباشر. تسجيل الدفع مش تسوية نهائية إلا بعد تأكيد المالك. آخر 200 عملية.';

  @override
  String get directDuesEmpty => 'لسه مفيش رسوم مستحقة';

  @override
  String get directDueOpen => 'مستحق الدفع';

  @override
  String get directDueMarked => 'في انتظار تأكيد المالك';

  @override
  String get directDueSettled => 'تمت التسوية';

  @override
  String get directDueWaived => 'اتعفى عنه';

  @override
  String get directDisputed => 'مراجعة المالك';

  @override
  String get directDueDate => 'تاريخ الاستحقاق';

  @override
  String get directMarkDue => 'دفعت للمنصة';

  @override
  String get directMarkDueConfirm =>
      'أكد بس بعد ما تدفع للمنصة. المالك هيراجع التحويل.';

  @override
  String get directAwaitQuote => 'في انتظار تحديد أجرة التوصيل';

  @override
  String get directAwaitDriver => 'في انتظار موافقة الكابتن';

  @override
  String get directAcceptTotal => 'الموافقة على أجرة التوصيل والإجمالي';

  @override
  String get directPay => 'حوّل للمتجر';

  @override
  String get directMarkPaid => 'حوّلت المبلغ بالكامل';

  @override
  String get directMarkPaidHelp =>
      'أكد بس بعد نجاح التحويل في تطبيق الدفع. الزر ده مش بيحوّل فلوس نيابة عنك.';

  @override
  String get directPaidMarked => 'التحويل اتسجل. مستنيين المحل يأكد الاستلام.';

  @override
  String get directConfirmed => 'المتجر أكد استلام المبلغ';

  @override
  String get directClosed => 'اتقفل بدون تأكيد الدفع';

  @override
  String get directCancelledPaid =>
      'الطلب اتلغى. لو حوّلت أي مبلغ، تواصل مع المتجر لاسترداده مباشرة.';

  @override
  String get directFee => 'أجرة التوصيل';

  @override
  String get directPropose => 'اقتراح أجرة التوصيل';

  @override
  String get directReceived => 'استلمت المبلغ بالكامل';

  @override
  String get directNotReceived => 'المبلغ موصلش';

  @override
  String get directNotReceivedHelp =>
      'ده بيفتح نزاع يراجعه المالك، من غير تطبيق عقوبة.';

  @override
  String get directQuoteExpiry => 'العرض ينتهي';

  @override
  String get directConfirmDeadline => 'آخر موعد لتأكيد الاستلام';

  @override
  String get directExpired => 'العرض انتهى أو اتغير. حدّث قبل ما تكمل.';

  @override
  String get directDecline => 'رفض العرض';

  @override
  String get directAcceptFee => 'الموافقة على أجرة التوصيل';

  @override
  String get directInactive => 'مفيش تحويل مباشر للطلب ده';

  @override
  String get directUnknown => 'حالة الدفع مش متاحة. حدّث قبل أي خطوة.';

  @override
  String get directNoOffers => 'مفيش طلبات تحويل مباشر منتظرة';

  @override
  String get directDriverQueue => 'عروض رسوم توصيل المتاجر';

  @override
  String get directReceivedHelp =>
      'أكد بس بعد ما التحويل بالكامل يظهر في حسابك. بلاغ العميل مش إثبات استلام.';

  @override
  String get directAcceptHelp =>
      'ده بيثبّت أجرة التوصيل والإجمالي المعروضين. حوّل بس بعد الموافقة.';

  @override
  String get directDriverHelp =>
      'الموافقة بتثبّت أجرة التوصيل دي. المحل عليه أجرة التوصيل كاملة للمنصة في طلبات التحويل المباشر.';

  @override
  String get directFeeInvalid =>
      'اكتب مبلغ صفر أو أكتر، لحد رقمين بعد العلامة. الخادم بيراجع حدود المالك.';

  @override
  String get directWaiting => 'في انتظار الخطوة الجاية';

  @override
  String get directCancelled => 'التحويل المباشر اتقفل بسبب إلغاء الطلب.';

  @override
  String get directFeeBounds =>
      'أجرة التوصيل خارج حدود المالك. راجع الدعم لمعرفة النطاق المتاح.';

  @override
  String get directNoDriver => 'لازم كابتن يتحدد قبل اقتراح أجرة التوصيل.';

  @override
  String get directLimitsMissing => 'المالك لسه محددش حدود أجرة التوصيل.';

  @override
  String directExpiresIn(String time) {
    return 'ينتهي خلال $time دقيقة';
  }

  @override
  String directDeadlineIn(String time) {
    return 'تأكيد الاستلام خلال $time ساعة';
  }

  @override
  String get directTimeExpired => 'انتهت المدة. حدّث لمعرفة الحالة الحالية.';

  @override
  String get directDriverOffer => 'المحل عارض أجرة التوصيل دي';

  @override
  String get directDuesShort => 'المستحقات';

  @override
  String get directCustomerExplain =>
      'هتحوّل للمحل مباشرة بعد موافقتك على أجرة التوصيل والإجمالي. مفيش تحويل تلقائي.';

  @override
  String get directOffersShort => 'عروض التوصيل';

  @override
  String get podTitle => 'إثبات التسليم';

  @override
  String get podNoCode => 'مش قادر تستخدم كود التسليم؟';

  @override
  String get podPhoto => 'صوّر مكان التسليم';

  @override
  String get podPhotoHint =>
      'صوّر الطلب في مكان التسليم. بلاش وشوش أو بطاقات أو مستندات خاصة.';

  @override
  String get podReason => 'ليه الكود متستخدمش؟';

  @override
  String get podAbsent => 'العميل مش موجود';

  @override
  String get podCodeFailed => 'الكود مش شغال';

  @override
  String get podOther => 'سبب تاني';

  @override
  String get podReasonText => 'توضيح قصير';

  @override
  String get podFlag => 'التسليم ده هيتعلّم للمراجعة. تحصيل الكاش خطوة منفصلة.';

  @override
  String get podSubmit => 'تأكيد التسليم بالصورة';

  @override
  String get podRetryPhoto => 'تصوير تاني';

  @override
  String get podReady => 'الصورة جاهزة';

  @override
  String get podError => 'مقدرناش نحفظ الإثبات. التسليم لسه متأكدش. جرّب تاني.';

  @override
  String get podInvalidPhoto =>
      'استخدم صورة JPEG أو PNG أو WebP أقل من 10 ميجابايت.';

  @override
  String get podReasonRequired => 'اختار سبب أو اكتب توضيح من 3 لـ300 حرف.';

  @override
  String get podCode => 'اتسلّم بكود تحقق';

  @override
  String get podFallback => 'تسليم بصورة من غير كود. محتاج مراجعة.';

  @override
  String get podUnknown => 'مفيش إثبات متحقق منه مسجّل';

  @override
  String get podViewPhoto => 'عرض صورة التسليم';

  @override
  String get podReadError => 'إثبات التسليم مش متاح. جرّب تاني.';

  @override
  String get podPhotoError => 'مقدرناش نعرض الصورة. اقفل وافتحها تاني.';

  @override
  String get podCustomerDone => 'اتسلّم بصورة تأكيد';

  @override
  String get podCameraDenied =>
      'اسمح باستخدام الكاميرا من إعدادات جهازك وجرب تاني.';

  @override
  String get podWrongState => 'التوصيل ده مش شغّال دلوقتي. ارجع وحدّث.';

  @override
  String get podNotAssigned => 'التوصيل ده مش متعيّن ليك. ارجع وحدّث.';

  @override
  String get podDisabledHint => 'صوّر واختار سبب عشان تقدر تأكد التسليم.';

  @override
  String get adminOwnerOnly => 'صاحب الحساب بس اللي يقدر يعمل ده دلوقتي.';

  @override
  String get walletTitle => 'حساب العمولة';

  @override
  String get walletOwed => 'عليك للمنصة';

  @override
  String get walletAvailable => 'المتاح';

  @override
  String get walletAvailableUnknown => 'مش متاح دلوقتي';

  @override
  String get walletDues => 'اللي عليك';

  @override
  String walletDuesLine(String amount) {
    return 'اللي عليك $amount';
  }

  @override
  String get walletDuesUnknown => 'لسه مش نهائي';

  @override
  String get walletCompensations => 'تعويضات';

  @override
  String get walletPrepaidCredit => 'رصيد مدفوع مقدمًا';

  @override
  String get walletCredit => 'رصيدك';

  @override
  String get walletSettled => 'الحساب مسدّد';

  @override
  String get walletStateGrace =>
      'سدّد خلال فترة السماح علشان تفضل تستقبل طلبات.';

  @override
  String get walletStateWarning => 'محلك هيتقفل قريب لو ما شحنتش الحساب.';

  @override
  String get walletStateLocked =>
      'محلك مقفول قدام الطلبات الجديدة لحد ما تشحن الحساب. الطلبات الجارية هتكمل عادي.';

  @override
  String walletGraceEnds(String date) {
    return 'سدّد قبل $date';
  }

  @override
  String walletDebtCap(String amount) {
    return 'بيتقفل تلقائي لما يوصل $amount عليك';
  }

  @override
  String get walletTopupAction => 'حوّلت مبلغ';

  @override
  String get walletTopupHelp =>
      'حوّل المبلغ للمنصة وبعدها اكتب المبلغ ورقم التحويل. المنصة بتراجعه وتضيفه لحسابك.';

  @override
  String get walletTopupHelpNoDestination =>
      'لو حوّلت مبلغ قبل كده، اكتب المبلغ ورقم التحويل هنا. المنصة بتراجعه وتضيفه لحسابك. التحويلات الجديدة ابعتها بعد ما بيانات الدفع تظهر.';

  @override
  String get walletTopupAmount => 'المبلغ';

  @override
  String get walletTopupRef => 'رقم التحويل';

  @override
  String get walletTopupSent => 'اتبعت طلب الشحن. هيتضاف بعد المراجعة.';

  @override
  String get walletTopupPending => 'في انتظار المراجعة';

  @override
  String get walletTopupApproved => 'اتضاف';

  @override
  String get walletTopupRejected => 'مرفوض';

  @override
  String get commissionTopupsTitle => 'شحن رصيد العمولة';

  @override
  String get commissionTopupsEmpty => 'مفيش طلبات شحن هنا';

  @override
  String get commissionTopupApproveTitle => 'قبول طلب الشحن';

  @override
  String get commissionTopupRejectTitle => 'رفض طلب الشحن';

  @override
  String commissionTopupRequestedLine(Object amount, Object symbol) {
    return 'المطلوب: $amount $symbol';
  }

  @override
  String get commissionTopupCreditedAmount => 'المبلغ المضاف';

  @override
  String get commissionTopupReason => 'السبب';

  @override
  String get commissionTopupReasonHint =>
      'مطلوب لو هتضيف أقل من المطلوب أو هترفض';

  @override
  String get commissionTopupReasonRequired =>
      'اكتب السبب لو هتضيف أقل من المطلوب أو هترفض';

  @override
  String commissionTopupReasonLine(Object reason) {
    return 'ملاحظة: $reason';
  }

  @override
  String get commissionTopupReplyAttach => 'ضيف سكرينشوت للرد (اختياري)';

  @override
  String get commissionTopupReplyChange => 'غيّر السكرينشوت';

  @override
  String commissionTopupCreditedOf(
    Object credited,
    Object requested,
    Object symbol,
  ) {
    return 'اتضاف $credited من $requested $symbol';
  }

  @override
  String commissionTopupPriorClaims(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'نفس الرقم اتحط في $count طلب قبل كده واتراجعت',
      many: 'نفس الرقم اتحط في $count طلب قبل كده واتراجعت',
      few: 'نفس الرقم اتحط في $count طلبات قبل كده واتراجعت',
      two: 'نفس الرقم اتحط في طلبين قبل كده واتراجعوا',
      one: 'نفس الرقم اتحط في طلب واحد قبل كده واتراجع',
      zero: 'نفس الرقم ماتستخدمش في أي طلب قبل كده',
    );
    return '$_temp0';
  }

  @override
  String get commissionTopupProofView => 'شوف الإثبات';

  @override
  String get commissionTopupProofTitle => 'الإثبات';

  @override
  String get commissionTopupCreditScale => 'استخدم رقمين عشريين على الأكثر.';

  @override
  String get commissionTopupCreditTooHigh =>
      'المبلغ المضاف مينفعش يكون أكتر من المطلوب.';

  @override
  String get commissionTopupErrInvalidAmount =>
      'المبلغ ده مش صحيح. راجعه وجرّب تاني.';

  @override
  String get commissionTopupErrReasonRequired => 'اكتب سبب الأول.';

  @override
  String get commissionTopupErrInvalidProof =>
      'مقدرناش نتحقق من صورة الرد. ارفعها تاني.';

  @override
  String get commissionTopupErrForbidden => 'مش مسموح لك تراجع الطلب ده.';

  @override
  String get commissionTopupReplyView => 'شوف الرد';

  @override
  String get commissionTopupSaved => 'المراجعة اتحفظت';

  @override
  String get commissionTopupConfirmTitle => 'تأكيد المراجعة';

  @override
  String commissionTopupConfirmShop(Object name) {
    return 'المتجر: $name';
  }

  @override
  String commissionTopupConfirmRef(Object reference) {
    return 'الرقم المرجعي: $reference';
  }

  @override
  String commissionTopupConfirmRequested(Object requested, Object symbol) {
    return 'المطلوب: $requested $symbol';
  }

  @override
  String commissionTopupConfirmCredit(Object credited, Object symbol) {
    return 'هيتضاف للمتجر: $credited $symbol';
  }

  @override
  String commissionTopupConfirmCreditLower(Object credited, Object symbol) {
    return 'هيتضاف للمتجر: $credited $symbol (أقل من المطلوب)';
  }

  @override
  String get commissionTopupConfirmRejectNote => 'الشحنة دي هتترفض';

  @override
  String get commissionTopupProofFailed => 'مقدرناش نفتح الإثبات. جرّب تاني.';

  @override
  String commissionTopupFailed(Object code) {
    return 'المراجعة فشلت ($code)';
  }

  @override
  String get walletTopupsTitle => 'طلبات الشحن';

  @override
  String walletTopupCreditedOf(Object credited, Object requested) {
    return 'اتضاف $credited من المطلوب $requested';
  }

  @override
  String walletTopupReason(Object reason) {
    return 'ملاحظة: $reason';
  }

  @override
  String get walletTopupViewReply => 'شوف الرد';

  @override
  String get walletTopupReplyUnavailable => 'مش قادر نفتح الرد';

  @override
  String get walletLedgerTitle => 'سجل الحساب';

  @override
  String get walletLedgerEmpty => 'مفيش حركات لسه';

  @override
  String get walletKindTopup => 'شحن';

  @override
  String get walletKindCommission => 'عمولة الطلب';

  @override
  String get walletKindDelivery => 'عمولة التوصيل';

  @override
  String get walletKindReversal => 'عمولة مرتجعة';

  @override
  String get walletKindAdjust => 'تسوية';

  @override
  String get walletLocked => 'محلك مقفول لأن حساب العمولة متأخر.';

  @override
  String get walletDebt => 'سدّد حساب العمولة الأول قبل ما تغيّر ده.';

  @override
  String get handoffConfirm => 'سلّمت أجرة التوصيل';

  @override
  String get handoffConfirmDriver => 'استلمت أجرة التوصيل';

  @override
  String get handoffConfirmBody => 'أكّد بس لو الفلوس اتسلمت فعلاً.';

  @override
  String get handoffComplain => 'بلّغ عن مشكلة';

  @override
  String get handoffReasonHint => 'إيه اللي حصل؟';

  @override
  String get handoffDone => 'اتحفظ';

  @override
  String get handoffComplaintSent => 'البلاغ اتبعت للمنصة.';

  @override
  String get handoffUnderReview => 'البلاغ اتبعت. المنصة بتراجعه.';

  @override
  String get handoffWaitingOther => 'إنت أكدت. مستنيين الطرف التاني يأكد.';

  @override
  String get handoffAwaitDriver =>
      'مستنيين تأكيدك: أكّد لما التاجر يدفعلك أجرة التوصيل.';

  @override
  String get handoffAwaitMerchant =>
      'مستنيين تأكيدك: أكّد لما تدفع للسائق أجرة التوصيل.';

  @override
  String get handoffLoadFailed => 'معرفناش نحمّل تأكيدات أجرة التوصيل.';

  @override
  String get handoffErrNotFound => 'سجل أجرة التوصيل ده مش موجود.';

  @override
  String get handoffErrState => 'سجل أجرة التوصيل اتغيّر. بنعرض آخر حالة.';

  @override
  String get handoffReasonShort => 'اكتب 3 حروف على الأقل.';

  @override
  String handoffShopLabel(String shop) {
    return 'المتجر: $shop';
  }

  @override
  String get handoffScopeUnknown =>
      'بنحدّث تأكيدات أجرة التوصيل. جرّب تاني بعد شوية.';

  @override
  String get walletAmountInvalid => 'اكتب مبلغ أكبر من صفر، زي 200 أو 150.50.';

  @override
  String get walletErrPending =>
      'عندك طلبات شحن كتير مستنية. استنى المراجعة الأول.';

  @override
  String get walletErrProof => 'الإثبات المرفق مش صالح.';

  @override
  String get walletErrNoMerchant => 'مفيش محل لحسابك ده.';

  @override
  String get walletAccountInstapay => 'إنستا باي';

  @override
  String get walletAccountVodafone => 'فودافون كاش';

  @override
  String get walletAccountsUnavailable =>
      'بيانات الدفع مش متاحة دلوقتي. اسحب للتحديث.';

  @override
  String get walletErrKeyStore =>
      'معرفناش نحفظ الطلب ده بأمان على الجهاز، فمفيش حاجة اتبعتت. فضّي مساحة وجرّب تاني.';

  @override
  String get walletPayeeCopy => 'نسخ';

  @override
  String get walletPayeeCopied => 'اتنسخ';

  @override
  String get walletGraceNeutral =>
      'سدّد المبلغ اللي عليك علشان محلك يفضل مفتوح.';

  @override
  String get merchantRemoved => 'التاجر اتحذف';

  @override
  String get complaintDelete => 'مسح الشكوى';

  @override
  String get complaintDeleteConfirmTitle => 'تمسح الشكوى دي؟';

  @override
  String get complaintDeleteConfirmBody =>
      'الشكوى وإشعاراتها هتتمسح نهائي. أي محادثة أو عقوبة مرتبطة بها هتفضل موجودة بس مش هتبقى مربوطة بالشكوى.';

  @override
  String get complaintDeleted => 'الشكوى اتمسحت';

  @override
  String get complaintDeleteFailed => 'معرفناش نمسح الشكوى. جرّب تاني.';

  @override
  String get complaintStatusSaved => 'الحالة اتحدثت';

  @override
  String get complaintNoteAdded => 'الملاحظة اتضافت';

  @override
  String get complaintDeleteNoPermission => 'مفيش عندك صلاحية تمسح الشكوى دي.';

  @override
  String get complaintDecisionLabel => 'قرارك للعميل';

  @override
  String get complaintDecisionHint =>
      'العميل بيشوف النص ده. ملاحظات الإدارة الداخلية بتفضل سرّية.';

  @override
  String get complaintResolutionNote => 'قرار الإدارة';

  @override
  String get complaintUnderReview => 'قيد المراجعة';

  @override
  String get myRolesTitle => 'حساباتك';

  @override
  String get myRolesExplain =>
      'تقدر تستخدم دلوقتي بأكتر من نوع حساب بنفس الدخول. علشان تبدّل، افتح تطبيق دلوقتي التاني وادخل بنفس الحساب.';

  @override
  String get myRolesSignInWith => 'ادخل بالحساب ده:';

  @override
  String get myRolesMainAccount => 'ده حسابك الأساسي';

  @override
  String myRolesOpenApp(String app) {
    return 'افتح تطبيق $app';
  }

  @override
  String get myRolesAppCustomer => 'دلوقتي';

  @override
  String get myRolesAppDriver => 'دلوقتي دليفرى';

  @override
  String get myRolesAppProvider => 'دلوقتي تاجر';

  @override
  String myRolesOpenAppStore(String app) {
    return 'افتح تطبيق $app، فيه لوحة متجرك';
  }

  @override
  String get permMemberView => 'شوف الأعضاء';

  @override
  String get permMemberViewTimeline => 'شوف سجل العضو';

  @override
  String get permMemberViewComplaints => 'شوف شكاوى العضو';

  @override
  String get permMemberViewDocuments => 'شوف مستندات العضو';

  @override
  String get permMemberViewLocation => 'شوف مكان العضو';

  @override
  String get permMemberViewChatHistory => 'اقرا محادثات العضو';

  @override
  String get permMemberWarn => 'وجّه إنذار للأعضاء';

  @override
  String get permMemberRestrict => 'قيّد حساب العضو';

  @override
  String get permMemberSuspend => 'أوقف حساب العضو';

  @override
  String get permMemberModerate => 'راجع طلبات الأعضاء';

  @override
  String get permMemberBan => 'احظر الأعضاء';

  @override
  String get permMemberDelete => 'احذف حسابات الأعضاء';

  @override
  String get permOrderView => 'شوف الطلبات';

  @override
  String get permOrderManage => 'إدارة الطلبات';

  @override
  String get permOrderDispatch => 'وزّع الطلبات على السواقين';

  @override
  String get permOrderCancel => 'الغي الطلبات';

  @override
  String get permMerchantView => 'شوف التجار';

  @override
  String get permMerchantEdit => 'عدّل بيانات التجار';

  @override
  String get permMerchantApprove => 'وافق على التجار';

  @override
  String get permMerchantSuspend => 'أوقف التجار';

  @override
  String get permPharmacyLicenseApprove => 'وافق على تراخيص الصيدليات';

  @override
  String get permDriverView => 'شوف السواقين';

  @override
  String get permDriverApprove => 'وافق على السواقين';

  @override
  String get permDriverVerify => 'وثّق السواقين';

  @override
  String get permDriverSuspend => 'أوقف السواقين';

  @override
  String get permOfferCreate => 'اعمل عروض';

  @override
  String get permOfferReview => 'راجع العروض';

  @override
  String get permOfferApprove => 'وافق على العروض';

  @override
  String get permOfferPublish => 'انشر العروض';

  @override
  String get permFinancialView => 'شوف شاشات الفلوس';

  @override
  String get permFinancialSettlementApprove => 'وافق على التسويات';

  @override
  String get permFinancialTopupApprove => 'وافق على الشحن';

  @override
  String get permFinancialWalletManage => 'إدارة المحافظ';

  @override
  String get permFinancialCollect => 'تحصيل الفلوس';

  @override
  String get permPlatformRevenue => 'شوف أرباح المنصة';

  @override
  String get permEscalationView => 'شوف الحالات المصعّدة';

  @override
  String get permEscalationResolve => 'احسم الحالات المصعّدة';

  @override
  String get permEmergencyView => 'شوف الطوارئ';

  @override
  String get permEmergencyAudio => 'اسمع تسجيلات الطوارئ';

  @override
  String get permAdminCreate => 'اعمل أدمن جديد';

  @override
  String get permAdminAssign => 'عيّن الأدمن';

  @override
  String get permAdminRoleAssign => 'غيّر أدوار الأدمن';

  @override
  String get permAdminRegionAssign => 'حدد مناطق الأدمن';

  @override
  String get permAdminSupervisorAssign => 'حدد مين مسؤول عن الأدمن';

  @override
  String get permAdminSuspend => 'أوقف الأدمن';

  @override
  String get permAnalyticsView => 'شوف التقارير';

  @override
  String get permAuditLogView => 'شوف سجل النشاط';

  @override
  String get permSettingsView => 'شوف الإعدادات';

  @override
  String get permSettingsEdit => 'غيّر الإعدادات';

  @override
  String get permVerificationGrant => 'اديّ علامة التوثيق';

  @override
  String get permGroupMembers => 'الأعضاء';

  @override
  String get permGroupOrders => 'الطلبات';

  @override
  String get permGroupMerchants => 'التجار';

  @override
  String get permGroupDrivers => 'السواقين';

  @override
  String get permGroupOffers => 'العروض';

  @override
  String get permGroupFinance => 'الفلوس';

  @override
  String get permGroupSupport => 'الدعم والطوارئ';

  @override
  String get permGroupAdmins => 'الأدمن';

  @override
  String get permGroupPlatform => 'التقارير والإعدادات';

  @override
  String permGroupCount(int granted, int total) {
    return '$granted من $total شغّالة';
  }

  @override
  String get permOwnerOnlyHint =>
      'في صلاحيات (الفلوس والحظر والحذف وإدارة الأدمن وغيرها) صاحب الحساب بس هو اللي يغيّرها.';

  @override
  String get permNeedAreaFirst => 'حدد منطقة الأدمن الأول وجرب تاني.';

  @override
  String get permNothingToRevoke =>
      'مش هتقدر تشيل الصلاحية دي. صاحب الحساب هو اللي حطها أو هي برة منطقتك.';

  @override
  String get permNotHeld => 'تقدر تدّي بس الصلاحيات اللي معاك أنت.';

  @override
  String get permAreaOutOfScope => 'المنطقة دي برة منطقتك.';

  @override
  String get permNotYourAdmin => 'الأدمن ده مش تابع ليك.';

  @override
  String permPartialFail(int count, String names) {
    return 'الدور اتحفظ، بس $count من تغييرات الصلاحيات ماتمتش: $names.';
  }

  @override
  String permGroupCountLocked(int granted, int total, int locked) {
    return '$granted من $total شغّالة · $locked لصاحب الحساب بس';
  }

  @override
  String get permStateOn => 'شغّال';

  @override
  String get permStateOff => 'مش شغّال';

  @override
  String get permStateOwnerOnly => 'لصاحب الحساب بس';

  @override
  String get permLockedReason => 'صاحب الحساب بس هو اللي يغيّر الصلاحية دي.';

  @override
  String get permSearchEmpty => 'مفيش صلاحية تطابق بحثك.';

  @override
  String get permConfirmTitle => 'تدّي الصلاحية دي؟';

  @override
  String permConfirmBody(String name) {
    return '\"$name\" بتدّي وصول للفلوس أو لإدارة أدمن تانيين. متأكد؟';
  }

  @override
  String get permConfirmYes => 'أيوه، اديها';

  @override
  String permGroupAllLocked(int locked) {
    return '$locked لصاحب الحساب بس';
  }

  @override
  String get permDifferentScope =>
      'الصلاحية دي موجودة للأدمن ده في منطقة تانية. شيلها من هناك الأول.';

  @override
  String get permStateOnOwnerOnly => 'شغّال · لصاحب الحساب بس';

  @override
  String get idVerificationTitle => 'توثيق الحساب بالبطاقة';

  @override
  String get idVerificationNone => 'لسه متقدمش';

  @override
  String get idVerificationNoneSubtitle => 'صوّر البطاقة وقدّمها';

  @override
  String get idVerificationPending => 'تحت المراجعة';

  @override
  String get idVerificationPendingSubtitle => 'بنراجع طلبك دلوقتي';

  @override
  String get idVerificationVerified => 'موثّق';

  @override
  String get idVerificationVerifiedSubtitle => 'حسابك موثّق';

  @override
  String get idVerificationRejected => 'اترفض';

  @override
  String idVerificationRejectedReason(String reason) {
    return 'اترفض: $reason';
  }

  @override
  String get idVerificationSheetIntro => 'صوّر البطاقة الشخصية وحسابك هيتوثّق';

  @override
  String get idVerificationPickPhoto => 'صوّر البطاقة';

  @override
  String get idVerificationRetakePhoto => 'صوّر تاني';

  @override
  String get idVerificationPrivacy => 'الصورة بتظهر للإدارة بس';

  @override
  String get idVerificationSubmit => 'إرسال الطلب';

  @override
  String get idVerificationSuccessTitle => 'طلبك وصل';

  @override
  String get idVerificationSuccessBody => 'هنراجع الصورة ونرد عليك قريب';

  @override
  String get idVerificationAlreadyPending => 'عندك طلب تحت المراجعة بالفعل';

  @override
  String get idVerificationAlreadyVerified => 'حسابك موثّق بالفعل';

  @override
  String get idVerificationSubmitFailed => 'الطلب ماوصلش. جرّب تاني';

  @override
  String get idVerificationUnsupportedType =>
      'نوع الملف ده مش مدعوم. اختار صورة';

  @override
  String get idVerificationTooLarge => 'الملف كبير أوي. لازم ميزيدش عن 10 ميجا';

  @override
  String get workRequestsTabApplications => 'طلبات الشغل';

  @override
  String get workRequestsTabIdVerifications => 'توثيق الحساب';

  @override
  String get idVerificationsEmpty => 'مفيش طلبات توثيق هنا';

  @override
  String get idVerificationRejectReasonHint => 'اكتب سبب الرفض هنا';

  @override
  String get idVerificationReasonShownToCustomer => 'السبب هيظهر للعميل';

  @override
  String get driverNotOperational =>
      'حسابك مش قادر يسلّم طلبات دلوقتي. كلّم الدعم.';

  @override
  String get rolesMatrixTitle => 'الأدوار والصلاحيات';

  @override
  String get rolesMatrixIntro =>
      'المالك يملك كل الصلاحيات. باقي المشرفين لديهم الافتراضي الخاص بمستواهم داخل منطقتهم وفرعهم، بالإضافة إلى ما يمنحه لهم المالك أو مشرفهم. الافتراضي يختلف بحسب المستوى: مشرف القرية لديه الطلبات في قريته فقط، ومشرف المركز أو المحافظة لديه مجموعة التشغيل، فالعمود يخص مستواك أنت. ومنع المالك يلغي الصلاحية حتى لو كان الافتراضي يمنحها، والمنح لا يرفع المنع. الخادم هو من يطبّق ذلك، وهذه الصفحة للعرض فقط.';

  @override
  String get rolesMatrixColPermission => 'الصلاحية';

  @override
  String get rolesMatrixColOwner => 'المالك';

  @override
  String get rolesMatrixColAdmin => 'الافتراضي لمستواك';

  @override
  String get rolesMatrixColGrant => 'من يمكنه منحها';

  @override
  String get rolesMatrixColYouHold => 'تملكها الآن';

  @override
  String get rolesMatrixYouHoldYes => 'نعم';

  @override
  String get rolesMatrixYouHoldNo => 'لا';

  @override
  String get rolesMatrixYouHoldFailed =>
      'تعذّرت قراءة صلاحياتك، فالعمود اللي بيبيّن اللي تملكه مخفي.';

  @override
  String get permissionReachMemberChanged =>
      'اتغيّر العضو وانت بتفتح النافذة، فماحصلش أي تغيير. افتحها تاني للعضو اللي تقصده.';

  @override
  String get permissionReachReplaceEverywhere =>
      'الصلاحية دي سارية في كل مصر دلوقتي. إضافة منطقة بتستبدل ده: بتفضل للمشرف في المنطقة دي.';

  @override
  String get permissionReachReplaceFailedRestored =>
      'فشل منح المنطقة، فأُعيد منح كل مصر. لم يتغيّر شيء.';

  @override
  String get permissionReachReplaceFailedLost =>
      'فشل منح المنطقة وتعذّرت إعادة منح كل مصر. المشرف ده فقد الصلاحية؛ امنحها له من جديد.';

  @override
  String get permissionReachChanged =>
      'تغيّر منح المشرف ده أثناء التأكيد، فمااتحذفش حاجة. راجع القايمة وأكّد من جديد.';

  @override
  String get rolesMatrixYes => 'نعم';

  @override
  String get rolesMatrixIfGranted => 'عند المنح فقط';

  @override
  String get rolesMatrixOwnerOnly => 'المالك فقط';

  @override
  String get rolesMatrixOwnerOrSupervisor => 'المالك أو المشرف';

  @override
  String get rolesMatrixLoadFailed =>
      'مقدرناش نحمّل جدول الصلاحيات. جرّب تاني.';

  @override
  String get extraRolesTitle => 'أدوار إضافية للحساب';

  @override
  String get extraRoleMerchant => 'تاجر';

  @override
  String get extraRoleDriver => 'كابتن';

  @override
  String get extraRoleDelivery => 'كابتن توصيل';

  @override
  String get extraRoleProvider => 'تاجر (خدمات)';

  @override
  String get extraRoleRemoveTitle => 'تشيل الدور ده؟';

  @override
  String get extraRoleRemoveBody => 'العضو مش هيعرف يبدّل للتطبيق ده تاني.';

  @override
  String get extraRoleAdded => 'تمت إضافة الدور';

  @override
  String get extraRoleRemoved => 'تمت إزالة الدور';

  @override
  String get extraRoleRemoveConfirm => 'إزالة';

  @override
  String get permAdminCreateNotGranted =>
      'تحتاج أن يمنحك المالك صلاحية إنشاء المشرفين أولاً.';

  @override
  String get capEditorOpen => 'الأدوار والصلاحيات';

  @override
  String get capEditorTitle => 'الأدوار والصلاحيات';

  @override
  String get capEditorRolesTitle => 'الأدوار';

  @override
  String get capEditorCapsTitle => 'الصلاحيات';

  @override
  String get capEditorDefaultNote =>
      'الصلاحيات اللي بتيجي مع دور الأدمن تلقائي بتظهر مفعّلة ومينفعش تتقفل من هنا.';

  @override
  String get capEditorNotAdmin =>
      'العضو ده لسه مش أدمن. خليه أدمن الأول وبعدين اديله الصلاحيات.';

  @override
  String get capEditorNoAccess => 'مش مسموحلك تشوف صلاحيات العضو ده.';

  @override
  String get capEditorLoadFailedTitle => 'مقدرناش نحمّل الصلاحيات';

  @override
  String get capEditorLoadFailedBody => 'اتأكد من النت وجرّب تاني.';

  @override
  String capEditorScopeArea(String area) {
    return 'التغييرات هتتطبق على: $area';
  }

  @override
  String get capEditorScopeAll => 'التغييرات هتتطبق في كل المناطق';

  @override
  String capEditorSave(int count) {
    return 'حفظ التغييرات ($count)';
  }

  @override
  String get capEditorSaveNone => 'مفيش تغييرات';

  @override
  String get capEditorDiscard => 'تجاهل';

  @override
  String get capEditorSaved => 'اتحدّثت الصلاحيات';

  @override
  String capEditorPartial(int failed, int total) {
    return '$failed من $total تغييرات اترفضت. الباقي اتحفظ.';
  }

  @override
  String capEditorPending(int count) {
    return '$count لسه متحفظتش';
  }

  @override
  String get capEditorLeaveTitle => 'تخرج من غير حفظ؟';

  @override
  String get capEditorLeaveBody => 'التغييرات اللي لسه متحفظتش هتضيع.';

  @override
  String get capEditorLeaveYes => 'اخرج';

  @override
  String get capEditorStateDefault => 'مفعّلة تلقائي';

  @override
  String get storeShareTitle => 'مشاركة المتجر';

  @override
  String get storeShareScan => 'امسح الكود عشان تفتح المتجر في دلوقتي';

  @override
  String get storeShareCopyLink => 'انسخ اللينك';

  @override
  String get storeShareCopied => 'اتنسخ اللينك';

  @override
  String get acceptDeliveries => 'قبول التوصيلات';

  @override
  String get acceptingDeliveries => 'تقبل التوصيلات الجديدة';

  @override
  String get notAcceptingDeliveries => 'لا تقبل التوصيلات الجديدة';

  @override
  String get driverApplicationTitle => 'طلب انضمام الكابتن';

  @override
  String get plateOnRegistration => 'اللوحة على رخصة السيارة';

  @override
  String get plateOnProfile => 'اللوحة على البروفايل';

  @override
  String get plateMismatch =>
      'اللوحة اللي على البروفايل مش مطابقة للوحة اللي في صورة الرخصة';

  @override
  String get duplicateIdentityBanner => 'يمكن يكون كابتن مكرر';

  @override
  String get duplicatePhoneMatches => 'في كابتن تاني بنفس رقم الموبايل';

  @override
  String get duplicateNationalIdMatches => 'في كابتن تاني بنفس رقم البطاقة';

  @override
  String get identityReviewTitle => 'مراجعة البطاقة';

  @override
  String get nationalIdHint => '14 رقم من صورة البطاقة';

  @override
  String get nationalIdInvalid => 'رقم البطاقة لازم يكون 14 رقم';

  @override
  String get nationalIdRequired => 'سجّل رقم البطاقة قبل الموافقة';

  @override
  String get identityDocumentMissing => 'مفيش صورة بطاقة على الملف';

  @override
  String get duplicateNationalId => 'رقم البطاقة ده مسجّل لكابتن تاني';

  @override
  String get duplicateIdentity => 'في كابتن تاني بنفس الموبايل أو رقم البطاقة';

  @override
  String get identityOnFile => 'صورة البطاقة';

  @override
  String get identityGraceUntil => 'مهلة البطاقة لحد';

  @override
  String get identitySuspended => 'الطلبات الجديدة واقفة لحد ما البطاقة تتقبل';

  @override
  String get backgroundCheckTitle => 'الفحص الجنائي';

  @override
  String get backgroundCheckNotChecked => 'لسه ماتفحصش';

  @override
  String get backgroundCheckInProgress => 'بنتفحص';

  @override
  String get backgroundCheckClean => 'الفحص خلص: سليم';

  @override
  String get backgroundCheckNotClean => 'الفحص خلص: فيه مشكلة';

  @override
  String get backgroundCheckRecord => 'تسجيل نتيجة الفحص';

  @override
  String get backgroundCheckStatus => 'النتيجة';

  @override
  String get backgroundCheckNote => 'ملاحظة';

  @override
  String get backgroundNoteMissing => 'ملاحظة الفحص مطلوبة';

  @override
  String get rejectReasonMissing => 'لازم تكتب سبب الرفض';

  @override
  String get insuranceExpires => 'ينتهي';

  @override
  String get insuranceExpired => 'التأمين منتهي';

  @override
  String get readyToApproveHint => 'الطلب ناقصه مستندات مطلوبة';

  @override
  String get activeVehicleRequired => 'لازم عربية نشطة';

  @override
  String get driverNotFound => 'الكابتن مش موجود';

  @override
  String get noPermission => 'مالكش صلاحية تعمل كده';

  @override
  String get backgroundStatusInvalid => 'اختار نتيجة فحص صحيحة';

  @override
  String get notRecorded => 'غير مسجل';

  @override
  String get rereviewRequired => 'محتاج مراجعة تانية';

  @override
  String get expiryRequired => 'حدّد تاريخ انتهاء المستند قبل الموافقة';

  @override
  String get plateShared => 'اللوحة دي موجودة كمان على عربية كابتن تاني';

  @override
  String get documentExpiryMissing => 'مفيش تاريخ انتهاء';

  @override
  String get offersOnHold => 'ضيف رقم موبايل أو جدّد مستندك عشان الطلبات ترجع';

  @override
  String get addPhoneNumber => 'ضيف رقم الموبايل';

  @override
  String get renewDocument => 'جدّد المستند';

  @override
  String get setExpiryDate => 'حدّد تاريخ الانتهاء';

  @override
  String get missingDocuments => 'مستندات ناقصة';

  @override
  String homeMoreCategories(int count) {
    return '+$count';
  }

  @override
  String get customerRefusedAction => 'العميل رفض الاستلام';

  @override
  String get customerRefusedTitle => 'العميل رفض الاستلام';

  @override
  String get customerRefusedBody =>
      'العميل مش هيستلم الطلب. أجرة التوصيل بتفضل على العميل والباقي بيرجع له، وانت بتاخد أجرة التوصيل من المنصة.';

  @override
  String get customerRefusedNoteHint => 'ملاحظة (اختياري، 300 حرف كحد أقصى)';

  @override
  String get customerRefusedRecorded =>
      'اتسجل. أجرة التوصيل بتتحسب لك والمنصة بتدفعها.';

  @override
  String get customerRefusedAlready =>
      'الرفض متسجل قبل كده، ومفيش حاجة تانية اتعملت.';

  @override
  String get customerRefusedFeeHeld =>
      'اتسجل. أجرة التوصيل متحجّزة لحد ما يتخد قرار فيها، فمش بتتحسب لك دلوقتي.';

  @override
  String get customerRefusedDeliveryProven =>
      'العميل مسح كود الاستلام، فالطلب اتسلم. مينفعش تسجل رفض.';

  @override
  String get customerRefusedFailed => 'مقدرناش نسجل الرفض. جرب تاني.';

  @override
  String get insInsuranceIsStoppedRightNow => 'التأمين واقف دلوقتي.';

  @override
  String get insTheAmountIsNotValid => 'المبلغ مش صح.';

  @override
  String get insAddTheTransferScreenshotFirst => 'لازم تضيف صورة التحويل.';

  @override
  String get insTheTransferImageWasNot =>
      'صورة التحويل مش مقبولة. ارفعها تاني.';

  @override
  String get insTheAmountIsBelowThe => 'المبلغ أقل من الحد الأدنى للتأمين.';

  @override
  String get insYouHaveTooManyTop =>
      'عندك طلبات شحن كتير لسه بتتراجع. استنى لما تخلص.';

  @override
  String get insThereIsNoFreeBalance => 'مفيش رصيد فاضي تطلب تسويته.';

  @override
  String get insYouAlreadyHaveASettlement => 'عندك طلب تسوية لسه بيتراجع.';

  @override
  String get insEnterTheAccountNumberThe => 'اكتب رقم الحساب اللي هيتحول عليه.';

  @override
  String get insTheTimeYouPickedHas => 'الوقت اللي اخترته عدّى.';

  @override
  String get insTheHalfHourForEditing => 'نص الساعة بتاعة التعديل خلصت.';

  @override
  String get insThisOrderHasNoCaptain => 'الطلب لسه مالوش كابتن.';

  @override
  String get insThisOrderIsInsideA => 'الطلب ده جوه دفعة. وافق من شاشة الدفعة.';

  @override
  String get insNotAMerchant => 'الحساب ده مش تاجر.';

  @override
  String get insNotACaptain => 'الحساب ده مش كابتن.';

  @override
  String get insTheOrderChangedRefreshThe => 'الطلب اتغيّر. حدّث الشاشة.';

  @override
  String get insSomethingWentWrongTryAgain => 'حصلت مشكلة. جرب تاني.';

  @override
  String get insCaptain => 'كابتن';

  @override
  String get insMerchant => 'تاجر';

  @override
  String get insCancel => 'إلغاء';

  @override
  String get insConfirm => 'تأكيد';

  @override
  String get insInsuranceManagement => 'إدارة التأمين';

  @override
  String get insTryAgain => 'حاول تاني';

  @override
  String get insInsuranceIsOn => 'التأمين شغال';

  @override
  String get insStoppedBalancesStillOut =>
      'التأمين واقف (الأرصدة لسه بتتسحب بالتسوية)';

  @override
  String insCaptainsMoneyEgpMerchantsMoney(String p1, String p2) {
    return 'فلوس الكباتن: $p1 جنيه · فلوس التجار: $p2 جنيه';
  }

  @override
  String get insTopUpRequests => 'طلبات الشحن';

  @override
  String get insOnlyTheOwnerCanApprove => 'الموافقة على الشحن للمالك بس.';

  @override
  String insPartyLine(String p1, String p2, String p3) {
    return '$p1: $p2 · $p3 جنيه';
  }

  @override
  String insReferenceNumber(String p1) {
    return 'رقم العملية: $p1';
  }

  @override
  String get insTopUpApproved => 'اتقبل الشحن.';

  @override
  String get insRejectTopUp => 'رفض الشحن';

  @override
  String get insReason => 'السبب';

  @override
  String get insTopUpRejected => 'اترفض الشحن.';

  @override
  String get insSettlementRequests => 'طلبات التسوية';

  @override
  String insAccountRequestedTime(String p1, String p2) {
    return 'الحساب: $p1\nالميعاد المطلوب: $p2';
  }

  @override
  String get insApproveSettlement => 'موافقة على التسوية';

  @override
  String get insTransferTimeForExampleToday =>
      'ميعاد التحويل (مثال: النهاردة بعد العصر)';

  @override
  String get insSettlementApproved => 'اتقبلت التسوية.';

  @override
  String get insPostponeSettlement => 'تأجيل التسوية';

  @override
  String get insReasonForPostponing => 'سبب التأجيل';

  @override
  String get insSettlementPostponed => 'اتأجلت التسوية.';

  @override
  String get insTransfersWaiting => 'تحويلات مستنية';

  @override
  String insAccountPromisedTime(String p1, String p2) {
    return 'الحساب: $p1\nالميعاد: $p2';
  }

  @override
  String get insTransferRecorded => 'اتسجل التحويل.';

  @override
  String get insRejectTransfer => 'رفض التحويل';

  @override
  String get insTransferRejected => 'اترفض التحويل.';

  @override
  String get insOrdersWithoutFullCover14 => 'طلبات من غير تغطية كاملة (14 يوم)';

  @override
  String insOrdersShortByEgp(String p1, String p2) {
    return '$p1 طلب · الناقص $p2 جنيه';
  }

  @override
  String get insCaptainInsurance => 'تأمين الكابتن';

  @override
  String get insShopInsurance => 'تأمين المحل';

  @override
  String get insInsurance => 'التأمين';

  @override
  String insBalanceEgp(String p1) {
    return 'الرصيد $p1 جنيه';
  }

  @override
  String insStoppedYourBalanceIsEgp(String p1) {
    return 'واقف. رصيدك $p1 جنيه وتقدر تسحبه';
  }

  @override
  String insMoneyEgp(String p1) {
    return '$p1 جنيه';
  }

  @override
  String get insTopUp => 'شحن';

  @override
  String get insWithdrawal => 'سحب';

  @override
  String get insHeldForAnOrder => 'حجز لطلب';

  @override
  String get insHoldReleased => 'فك حجز';

  @override
  String get insGuaranteePaidToTheMerchant => 'ضمان اتدفع للتاجر';

  @override
  String get insRefundToACustomer => 'استرداد لعميل';

  @override
  String get insSettlement => 'تسوية';

  @override
  String get insUnderReview => 'قيد المراجعة';

  @override
  String get insApproved => 'اتقبل';

  @override
  String get insRejected => 'اترفض';

  @override
  String get insTransferred => 'اتحوّل';

  @override
  String get insPostponed => 'اتأجل';

  @override
  String get insEnterAValidAmount => 'اكتب مبلغ صح.';

  @override
  String get insAttachTheTransferImageFirst => 'ضيف صورة التحويل الأول.';

  @override
  String get insTheTopUpRequestWas =>
      'طلب الشحن اتبعت. هيتراجع وبعدها الرصيد يزيد.';

  @override
  String get insSettlementRequestTitle => 'طلب تسوية';

  @override
  String insAmountLine(String p1) {
    return 'المبلغ: $p1';
  }

  @override
  String get insAccountNumberForTheTransfer => 'رقم الحساب اللي هيتحول عليه';

  @override
  String get insNow => 'دلوقتي';

  @override
  String get insTomorrow => 'بكرة';

  @override
  String get insAnotherDay => 'يوم تاني';

  @override
  String get insContinue => 'كمّل';

  @override
  String get insConfirmTheNumber => 'تأكيد الرقم';

  @override
  String insTheMoneyWillBeSent(String p1) {
    return 'الفلوس هتتحول على الرقم ده بالظبط:\n$p1\nمتأكد إنه صح؟';
  }

  @override
  String get insFinalConfirmation => 'تأكيد أخير';

  @override
  String insYouAreAskingToSettle(String p1) {
    return 'هتطلب تسوية $p1. بعد التحويل عندك مهلة تشحن فيها تاني، وإلا الحساب يوقف.';
  }

  @override
  String get insTheSettlementRequestWasSent =>
      'طلب التسوية اتبعت. تقدر تعدّل الرقم خلال نص ساعة.';

  @override
  String get insNo => 'لا';

  @override
  String get insYes => 'أيوه';

  @override
  String get insEditAccountNumber => 'تعديل رقم الحساب';

  @override
  String get insSave => 'احفظ';

  @override
  String get insTheNumberWasUpdated => 'الرقم اتعدّل.';

  @override
  String get insThisServiceIsNotAvailable => 'الخدمة دي مش متاحة دلوقتي.';

  @override
  String get insStoppedBanner =>
      'التأمين واقف دلوقتي. فلوسك محفوظة وتقدر تطلب تسوية وتسحبها. مفيش شحن ولا تغطية جديدة لحد ما يرجع يشتغل.';

  @override
  String get insInsuranceBalance => 'رصيد التأمين';

  @override
  String insHeldForActiveOrders(String p1) {
    return 'محجوز لطلبات شغالة: $p1';
  }

  @override
  String insFreeForNewOrders(String p1) {
    return 'فاضي للطلبات الجديدة: $p1';
  }

  @override
  String insMinimum(String p1) {
    return 'الحد الأدنى: $p1';
  }

  @override
  String get insBelowMinimumCaptain =>
      'رصيدك تحت الحد الأدنى. اشحن عشان تستلم طلبات كاش.';

  @override
  String get insBelowMinimumMerchant =>
      'رصيدك تحت الحد الأدنى. اشحن عشان التأمين يفضل شغال.';

  @override
  String get insAfterTheLastSettlementThe =>
      'بعد آخر تسوية فاتت مهلة الشحن. اشحن للحد الأدنى.';

  @override
  String get insTopUpInsurance => 'اشحن التأمين';

  @override
  String get insInstapay => 'إنستاباي';

  @override
  String get insVodafoneCash => 'فودافون كاش';

  @override
  String get insSendTheAmountToOne =>
      'حوّل المبلغ على أحد الحسابات دي، وارفع صورة التحويل. الرصيد بيزيد بعد ما المالك يراجع.';

  @override
  String get insAmountEgp => 'المبلغ (جنيه)';

  @override
  String get insReferenceNumberOptional => 'رقم العملية (اختياري)';

  @override
  String get insAddTheTransferScreenshot => 'ضيف صورة التحويل';

  @override
  String insScreenshotAdded(String p1) {
    return 'الصورة اتضافت: $p1';
  }

  @override
  String get insSendTheTopUpRequest => 'ابعت طلب الشحن';

  @override
  String get insWithdrawBalance => 'سحب الرصيد';

  @override
  String get insYouCanRequestASettlement =>
      'تقدر تطلب تسوية الرصيد الفاضي. المالك بيراجع ويحدد ميعاد التحويل.';

  @override
  String get insRequestASettlement => 'اطلب تسوية';

  @override
  String insSettlementRequestAmount(String p1) {
    return 'طلب تسوية $p1';
  }

  @override
  String get insEditTheNumber => 'عدّل الرقم';

  @override
  String get insTransfers => 'التحويلات';

  @override
  String get insOrdersDeliveredToYouWithout =>
      'طلبات اتسلمت لك من غير تغطية كاملة';

  @override
  String insShortBy(String p1) {
    return 'الناقص $p1';
  }

  @override
  String insFromGoodsValue(String p1, String p2) {
    return 'من $p1 · $p2';
  }

  @override
  String get insActivity => 'الحركة';

  @override
  String get insNoActivityYet => 'مفيش حركة لسه.';

  @override
  String get insAcceptedTheShortfallIsOn =>
      'وافقت. النقص عليك لو الكابتن ورّد أقل.';

  @override
  String get insCaptainCoverIncomplete => 'تأمين الكابتن مش مغطي الطلب كله';

  @override
  String insCoverLine(String p1, String p2, String p3) {
    return 'مغطي $p1 من $p2 جنيه. الناقص $p3 جنيه.';
  }

  @override
  String get insYouAcceptedThisDifference => 'وافقت على الفرق ده.';

  @override
  String get insAcceptAndCarryTheDifference => 'أوافق وأتحمل الفرق';

  @override
  String pswitchTurnOnQuestion(String p1) {
    return 'تشغيل $p1؟';
  }

  @override
  String pswitchStopQuestion(String p1) {
    return 'إيقاف $p1؟';
  }

  @override
  String get pswitchReasonRequired => 'السبب (مطلوب)';

  @override
  String get pswitchTurnOnAction => 'شغّل';

  @override
  String get pswitchStopAction => 'أوقف';

  @override
  String pswitchCaptainsHoldEgp(String p1, String p2) {
    return '$p1 كابتن عندهم $p2 جنيه';
  }

  @override
  String pswitchMerchantsHoldEgp(String p1, String p2) {
    return '$p1 تاجر عندهم $p2 جنيه';
  }

  @override
  String get pswitchPeopleStillHoldMoneyInside =>
      'فيه فلوس عند ناس جوه الخدمة دي';

  @override
  String pswitchIfYouStopItTheir(String p1) {
    return '$p1\n\nلو وقفتها: محفظتهم تختفي من عندهم ومفيش شحن ولا تغطية جديدة. فلوسهم متتلمسش، وكل واحد منهم لسه يقدر يفتح محفظته ويطلب تسوية ويسحب رصيده.\n\nتكمّل الإيقاف؟';
  }

  @override
  String get pswitchNoKeepItRunning => 'لا، سيبها شغالة';

  @override
  String pswitchStopNamed(String p1) {
    return 'أوقف $p1';
  }

  @override
  String pswitchTurnedOnDone(String p1) {
    return 'اتشغّلت $p1';
  }

  @override
  String pswitchStoppedDone(String p1) {
    return 'اتوقفت $p1';
  }

  @override
  String get pswitchNothingChangedTryAgain => 'ماتغيّرتش. جرب تاني.';

  @override
  String pswitchLastChange(String p1, String p2) {
    return 'آخر تغيير: $p1، $p2';
  }

  @override
  String get pswitchPlatformSwitches => 'صلاحيات تشغيل المنصة';

  @override
  String get pswitchRefresh => 'تحديث';

  @override
  String get pswitchCouldNotLoadTheSwitches => 'مقدرناش نحمّل الصلاحيات';

  @override
  String get pswitchOn => 'شغّال';

  @override
  String get pswitchStopped => 'واقف';

  @override
  String pswitchWhenOn(String p1) {
    return 'لو شغّال: $p1';
  }

  @override
  String pswitchWhenStopped(String p1) {
    return 'لو واقف: $p1';
  }

  @override
  String pswitchMoneyHeldRightNowEgp(String p1, String p2) {
    return 'فلوس عند الناس دلوقتي: $p1 جنيه في $p2 حساب';
  }

  @override
  String get denialCardTitle => 'صلاحيات ممنوعة';

  @override
  String get denialCardEmpty => 'مفيش صلاحية ممنوعة للأدمن ده';

  @override
  String get denialDeny => 'امنع صلاحية';

  @override
  String get denialDenyTitle => 'منع صلاحية';

  @override
  String get denialDenied => 'الصلاحية اتمنعت';

  @override
  String get denialLift => 'الغاء المنع';

  @override
  String get denialLiftTitle => 'الغاء منع صلاحية';

  @override
  String denialLiftBody(String permission) {
    return 'هيتم الغاء منع $permission للأدمن ده. متأكد؟';
  }

  @override
  String get denialLifted => 'المنع اتلغى';

  @override
  String get denialReasonLabel => 'السبب';

  @override
  String get denialReasonHelper => 'اكتب السبب، عشان القرار يتفهم بعدين';

  @override
  String get denialPermissionLabel => 'الصلاحية';

  @override
  String get denialReplaced =>
      'فيه منع أحدث لنفس الصلاحية. افتح الشاشة تاني وحدد المنع الصح';

  @override
  String get denialNotIdentified =>
      'المنع اللي بتحاول تلغيه مش محدد. افتح الشاشة تاني';

  @override
  String get denialOwnerCannotBeDenied => 'مش ممكن تمنع صلاحية عن المالك';

  @override
  String get denialUnknownPermission => 'الصلاحية دي مش موجودة';

  @override
  String get appointmentCardTitle => 'حقوق التعيين';

  @override
  String get appointmentCardEmpty => 'الأدمن ده مش معاه حقوق تعيين';

  @override
  String get appointmentGrant => 'امنح حق';

  @override
  String get appointmentGrantTitle => 'منح حق تعيين';

  @override
  String get appointmentGranted => 'الحق اتمنح';

  @override
  String get appointmentRevokePathMissing =>
      'نسخة السيرفر الحالية لا تستطيع سحب صلاحية التعيين بعد، فمنحها سيكون بلا رجعة. حدّث السيرفر أولًا.';

  @override
  String get appointmentRevoke => 'اسحب';

  @override
  String get appointmentRevokeTitle => 'سحب حق تعيين';

  @override
  String appointmentRevokeBody(String permission, String region) {
    return 'هيتم سحب صلاحية $permission على $region من الأدمن ده. متأكد؟';
  }

  @override
  String get appointmentRevoked => 'الحق اتسحب';

  @override
  String get appointmentAllRegions => 'كل المناطق';

  @override
  String get appointmentUnknownRegion => 'منطقة غير معروفة';

  @override
  String get appointmentGrantChanged =>
      'حق التعيين ده اتغير من ساعة ما فتحته. القائمة اتحدثت، بص عليها قبل ما تسحب تاني.';

  @override
  String get ownerCheckFailed => 'مش عارفين نتأكد إن ده حساب المالك.';

  @override
  String get appointmentChooseRegion => 'اختار منطقة';

  @override
  String get appointmentRightLabel => 'الحق';

  @override
  String get appointmentNoSuchRight => 'الحق ده مش موجود خلاص';

  @override
  String get posCustomersTitle => 'العملاء والديون';

  @override
  String get posCustomersEmpty =>
      'مفيش عملاء لسه. ضيف أول عميل من الزرار اللي تحت.';

  @override
  String get posCustomersSearchHint => 'ابحث بالاسم أو رقم الهاتف';

  @override
  String get posCustomerNew => 'عميل جديد';

  @override
  String get posCustomerSaved => 'العميل اتحفظ';

  @override
  String get posCustomerOwes => 'عليه';

  @override
  String get posCustomerTotalOutstanding => 'إجمالي المستحق';

  @override
  String get posDebtLedgerTitle => 'حركة الحساب';

  @override
  String get posDebtEmpty => 'مفيش حركات على الحساب ده لسه';

  @override
  String get posDebtCharge => 'بيع آجل';

  @override
  String get posDebtPayment => 'دفعة';

  @override
  String get posDebtReversal => 'عكس قيد';

  @override
  String get posCustomerErrorGeneric => 'مقدرناش نحمّل البيانات. جرّب تاني.';

  @override
  String get posCustomerErrorSave => 'مقدرناش نحفظ العميل. جرّب تاني.';

  @override
  String get posCustomerErrorNoShop => 'مفيش محل مربوط بحسابك.';

  @override
  String get posCustomerErrorForbidden => 'شاشة العملاء والديون للمالك فقط.';

  @override
  String payoutErrorOverRequestLimit(String amount) {
    return 'أقصى مبلغ لطلب السحب الواحد $amount.';
  }

  @override
  String payoutErrorOverDailyLimit(String limit, String remaining) {
    return 'الحد اليومي للسحب $limit. المتبقي لك اليوم $remaining.';
  }

  @override
  String adminPayoutCapsLine(String perRequest, String perDay) {
    return 'الحد: $perRequest للطلب الواحد، و$perDay في اليوم.';
  }

  @override
  String get supplyReceiptsTotalLabel => 'إجمالي المستلم';

  @override
  String get supplyReceiptsTotalNote =>
      'محسوب من الإيصالات وقت القراءة — مش رصيد مخزّن';

  @override
  String get supplyReceiptsRangeToday => 'اليوم';

  @override
  String get supplyReceiptsRangeMonth => 'الشهر';

  @override
  String get supplyReceiptsRangeAll => 'الكل';

  @override
  String get supplyReceiptsFresh => 'محدثة';

  @override
  String get supplyReceiptsStale => 'قديمة';

  @override
  String supplyReceiptsLastSync(String when) {
    return 'آخر مزامنة: $when';
  }

  @override
  String get supplyReceiptsSection => 'الإيصالات';

  @override
  String supplyReceiptsCount(int count) {
    return '$count إيصالات';
  }

  @override
  String get supplyReceiptsEmptyTitle => 'مفيش إيصالات في الفترة دي';

  @override
  String get supplyReceiptsEmptyBody =>
      'لسه مفيش فلوس مستلمة في الفترة دي. ده مش معناه إن مفيش مبيعات — بس لسه مفيش إيصال اتسجّل هنا.';

  @override
  String supplyReceiptsOrderRef(String ref) {
    return 'طلب #$ref';
  }

  @override
  String supplyReceiptsInvoiceRef(String ref) {
    return 'فاتورة #$ref';
  }

  @override
  String get supplyReceiptsNoReference => 'بدون مرجع';

  @override
  String supplyReceiptsReference(String ref) {
    return 'مرجع: $ref';
  }

  @override
  String get supplyReceiptsWithCaptain => 'لسه مع الكابتن';

  @override
  String get supplyReceiptsCaptainTotal => 'إجمالي اللي لسه مع الكابتن';

  @override
  String get supplyReceiptsWithCaptainNote =>
      'أجرة التوصيل اللي لسه ما اتدفعتش للكابتن. أكّد لما تدفعهاله.';

  @override
  String get supplyReceiptsDriverHeading => 'أجرة توصيل لسه مستحقة لك';

  @override
  String get supplyReceiptsDriverNote =>
      'أجرة التوصيل اللي لسه ما استلمتهاش من المحل. أكّد لما تستلمها.';

  @override
  String get supplyReceiptsMethodVodafoneCash => 'فودافون كاش';

  @override
  String get supplyReceiptsTotalMixed =>
      'أكتر من عملة في الفترة دي، فمفيش إجمالي واحد.';

  @override
  String get supplyReceiptsRangeFailed =>
      'مقدرناش نحمّل إيصالات الفترة دي. ده مش معناه إن مفيش إيصالات.';

  @override
  String get supplyReceiptsRefreshFailed =>
      'آخر تحديث فشل. اللي ظاهر هو آخر قراءة ناجحة.';

  @override
  String get supplyReceiptsAmountUnspecified => 'غير محدد';

  @override
  String get supplyReceiptsPayerCounter => 'كاشير';

  @override
  String supplyReceiptsCaptainName(String name) {
    return 'كابتن $name';
  }

  @override
  String get adminPayoutCapsUnknown =>
      'مقدرناش نقرا حد السحب، فمش عارفين حد الموافقة دي.';

  @override
  String get reversalReasonRequired => 'سبب إلغاء الرفض (مطلوب)';

  @override
  String get reversalReasonHint =>
      'إيه اللي اتغيّر من وقت الرفض؟ ده بيتسجل في سجل التدقيق.';

  @override
  String get remittanceExtNoPendingRequest =>
      'مفيش طلب تمديد مستنى على الالتزام ده. بنعرض آخر حالة.';

  @override
  String get remittanceExtOverdueRefusal =>
      'الميعاد عدى خلاص، فالتمديد ما ينفعش. سلّم الكاش للمحل فى أسرع وقت.';

  @override
  String get remittanceExtAlreadyRequestedToday =>
      'طلبت تمديد النهاردة خلاص. الطلب مرة واحدة فى اليوم.';

  @override
  String get remittanceExtNotFound =>
      'الالتزام ده مش موجود أو مش بتاعك. بنعرض آخر حالة.';

  @override
  String get remittanceExtInvalidState =>
      'الالتزام ده اتقفل أو اتغيّر. بنعرض آخر حالة.';

  @override
  String get remittanceExtNotMerchant =>
      'الموافقة على التمديد من حساب صاحب المحل بس.';

  @override
  String get remittanceExtNotDriver => 'طلب التمديد من حساب الكابتن بس.';

  @override
  String get remittanceExtUnauthenticated => 'سجّل دخولك تاني وجرّب.';

  @override
  String get remittanceExtFailed => 'حصلت مشكلة والطلب ماتنفذش. جرّب تاني.';

  @override
  String remittanceDueOverdue(String due) {
    return 'الميعاد كان $due وعدى';
  }

  @override
  String remittanceDueBy(String due) {
    return 'التسليم قبل $due';
  }

  @override
  String remittanceDueByMinutes(String due, int minutes) {
    return 'التسليم قبل $due · باقى $minutes دقيقة';
  }

  @override
  String get remittanceExtGrantConfirmTitle => 'الموافقة على تمديد ساعة؟';

  @override
  String get remittanceExtRequestConfirmTitle => 'طلب تمديد ساعة من المحل؟';

  @override
  String get remittanceExtGrantConfirmBody =>
      'الكابتن هياخد ساعة زيادة على ميعاد تسليم الكاش. الميعاد الجديد هيظهر هنا بعد الموافقة.';

  @override
  String get remittanceExtRequestConfirmBody =>
      'المحل هو اللى يوافق أو لا، والميعاد ما بيتحركش غير بموافقته. الطلب مرة واحدة فى اليوم ولازم قبل ما الميعاد يعدى.';

  @override
  String get remittanceExtGranted => 'اتمددت المهلة ساعة. الميعاد الجديد تحت.';

  @override
  String get remittanceExtRequestSent =>
      'اتبعت الطلب للمحل. الميعاد زى ما هو لحد ما يوافق.';

  @override
  String get remittanceObligationsLoadFailed =>
      'معرفناش نحمّل التزامات تسليم الكاش.';

  @override
  String get remittanceCashWithCaptain => 'كاش لسه مع الكابتن';

  @override
  String get remittanceCashToHandShop => 'كاش لازم تسلّمه للمحل';

  @override
  String get remittanceCashMerchantHint =>
      'الكابتن يسلّم الكاش فى ساعتين. لو طلب ساعة زيادة، الموافقة منك هنا قبل ما الميعاد يعدى.';

  @override
  String get remittanceCashDriverHint =>
      'سلّم كاش المحل فى ساعتين. لو محتاج ساعة زيادة، اطلبها من المحل قبل ما الميعاد يعدى.';

  @override
  String remittanceCaptainName(String name) {
    return 'الكابتن: $name';
  }

  @override
  String remittanceShopName(String name) {
    return 'المحل: $name';
  }

  @override
  String get remittanceOverdueMerchant =>
      'الميعاد عدى، فمفيش تمديد. الكابتن مش هياخد شغل جديد لحد ما يسلّم.';

  @override
  String get remittanceOverdueDriver =>
      'الميعاد عدى، فمفيش تمديد. سلّم الكاش للمحل عشان ترجع تاخد شغل.';

  @override
  String get remittanceExtNotRequested =>
      'الكابتن ما طلبش تمديد على الالتزام ده.';

  @override
  String get remittanceExtWaitingShop =>
      'طلبت التمديد ومستنى موافقة المحل. الميعاد زى ما هو لحد ما يوافق.';

  @override
  String get remittanceExtCaptainAsked =>
      'الكابتن طلب ساعة زيادة على الميعاد ده.';

  @override
  String get remittanceExtGrantButton => 'الموافقة على تمديد ساعة';

  @override
  String get remittanceExtRequestButton => 'طلب تمديد ساعة من المحل';

  @override
  String get remittanceQrTitle => 'تسليم الكاش للتاجر';

  @override
  String get remittanceScanHint =>
      'امسح رمز QR اللي التاجر هيعرضه بعد ما يعدّ الكاش، أو اكتب الكود بإيدك. المسح ده هو اللي بيقفل التزامك.';

  @override
  String get remittanceEnterCode => 'كود التسليم';

  @override
  String get remittanceSuccess => 'الكاش اتسلّم، والالتزام اتقفل.';

  @override
  String get remittanceTokenInvalid =>
      'الكود ده مش صحيح. اطلب من التاجر يعرض رمز جديد.';

  @override
  String get remittanceTokenExpired =>
      'الرمز انتهت صلاحيته. اطلب من التاجر يعرض رمز جديد.';

  @override
  String get remittanceNoObligations => 'مفيش التزام كاش مفتوح للتسليم دلوقتي.';

  @override
  String get remittanceAmountTooHigh =>
      'المبلغ أكبر من الالتزام المفتوح. راجع العدّ مع التاجر.';

  @override
  String get remittanceNotDriver => 'الحساب ده مش حساب كابتن.';

  @override
  String get remittanceMerchantTitle => 'استلام كاش من الكابتن';

  @override
  String get remittanceAmountHint =>
      'عدّ الكاش اللي الكابتن سلّمه واكتب المبلغ الفعلي، وبعدين اعرض الرمز عشان الكابتن يمسحه.';

  @override
  String get remittanceCreateQr => 'إنشاء رمز التسليم';

  @override
  String get remittanceQrValidHint => 'الرمز صالح 10 دقايق وبيستخدم مرة واحدة.';

  @override
  String get pickupQrTitle => 'QR الاستلام للمحل';

  @override
  String get pickupQrShow => 'اعرض QR الاستلام للمحل';

  @override
  String get pickupQrCreate => 'إنشاء QR الاستلام';

  @override
  String get pickupQrHint =>
      'اعرض الـQR ده للمحل. الكاشير أو التاجر من برنامج التاجر بيمسحه والتوصيل بيبدأ.';

  @override
  String get pickupQrValidHint => 'الرمز صالح 5 دقايق وبيستخدم مرة واحدة.';

  @override
  String get pickupQrNotReady => 'الطلب لسه مش جاهز للاستلام.';

  @override
  String get pickupQrNotYours => 'التوصيل ده مش معيّن ليك.';

  @override
  String get pickupQrNoRide => 'مفيش توصيل شغال يبدأ دلوقتي.';

  @override
  String get pickupQrSuspended =>
      'حسابك موقوف حالياً، فالتوصيل ده ماينفعش يبدأ.';

  @override
  String get pickupQrUseCashierScan =>
      'التوصيل في المحل ده بيبدأ لما المحل يمسح QR الاستلام بتاعك، من الكاشير أو من برنامج التاجر. اعرض الـQR للمحل.';

  @override
  String get pickupQrOrderNotFound => 'مش لاقيين الطلب بتاع التوصيل ده.';

  @override
  String pickupQrExpiresIn(String time) {
    return 'الرمز هينتهي بعد $time';
  }

  @override
  String get pickupQrExpired =>
      'الرمز ده انتهت صلاحيته. اعمل رمز جديد واعرضه للمحل.';

  @override
  String get pickupQrStarted => 'التوصيل بدأ.';

  @override
  String get merchantScanCaptainQr => 'امسح QR الكابتن';

  @override
  String get merchantScanCaptainQrTitle => 'امسح QR الاستلام من الكابتن';

  @override
  String get merchantScanCaptainQrAim =>
      'وجّه الكاميرا على الـQR اللي على موبايل الكابتن';

  @override
  String get merchantScanCaptainQrManual => 'الكود اللي تحت QR الكابتن';

  @override
  String get merchantPickupStarted => 'التوصيل بدأ والأوردر خرج للتوصيل.';

  @override
  String get merchantPickupNotFound =>
      'الطلب ده مش من طلبات محلك. حدّث القائمة وحاول تاني.';

  @override
  String get merchantPickupNotAllowed =>
      'الحساب ده مالوش صلاحية يسلّم أوردرات للكباتن في المحل ده.';

  @override
  String get merchantPickupTokenInvalid =>
      'الـQR ده مش صحيح. خلي الكابتن يعرض QR جديد وامسحه تاني.';

  @override
  String get merchantPickupTokenUsed =>
      'الـQR ده اتستخدم قبل كده. حدّث القائمة وشوف حالة الطلب.';

  @override
  String get merchantPickupTokenExpired =>
      'الـQR ده انتهت صلاحيته. خلي الكابتن يعرض QR جديد وامسحه على طول.';

  @override
  String get merchantPickupTokenOrderMismatch =>
      'الـQR ده بتاع طلب تاني. افتح الطلب الصح وامسح QR الكابتن بتاعه.';

  @override
  String get merchantPickupCaptainMismatch =>
      'الكابتن اللي معاه الـQR ده مش الكابتن المعيّن للأوردر ده.';

  @override
  String get merchantPickupRideNotReady =>
      'رحلة الكابتن مش جاهزة تبدأ دلوقتي. استنى لحد ما الكابتن يوصل وبعدين امسح تاني.';

  @override
  String get merchantPickupOrderNotReady =>
      'الطلب لسه مش جاهز يخرج. ابدأ تجهيزه الأول وبعدين امسح QR الكابتن.';

  @override
  String get merchantPickupPriceNotAgreed =>
      'الكابتن لسه ماوافقش على سعر التوصيل. استنى موافقته وبعدين امسح.';

  @override
  String get merchantPickupCaptainSuspended =>
      'حساب الكابتن ده موقوف، فالتوصيل ماينفعش يبدأ. الطلب لسه عندك.';

  @override
  String get merchantPickupUseCashier =>
      'المحل ده بيبدأ التوصيل من الكاشير. امسح QR الكابتن من برنامج الكاشير بدل هنا.';

  @override
  String get pharmacyLicenseTitle => 'ترخيص الصيدلية';

  @override
  String get pharmacyLicenseOpen => 'ترخيص الصيدلية';

  @override
  String get pharmacyLicenseIntro =>
      'الصيدلية المرخصة بس وبإثبات ترخيص معتمد هي اللي تقدر تبيع دوا وتستخدم الكاشير فيه. قدّم إثبات الترخيص هنا؛ الموافقة بتفتح الباب، والرفض بيقولك السبب.';

  @override
  String get pharmacyLicenseStatusNone => 'لسه ما اتقدّمش إثبات';

  @override
  String get pharmacyLicenseStatusSubmitted => 'قيد المراجعة';

  @override
  String get pharmacyLicenseStatusApproved => 'معتمد';

  @override
  String get pharmacyLicenseStatusRevoked => 'مسحوب';

  @override
  String get pharmacyLicenseStatusRejected => 'اترفض — قدّم إثبات جديد';

  @override
  String get pharmacyLicenseStatusExpired => 'منتهي — قدّم إثبات جديد';

  @override
  String get pharmacyLicenseStatusInactive =>
      'الاعتماد مش ساري دلوقتي — قدّم إثبات جديد';

  @override
  String get pharmacyLicenseNumber => 'رقم الترخيص';

  @override
  String pharmacyLicenseNumberValue(String number) {
    return 'رقم الترخيص: $number';
  }

  @override
  String pharmacyLicenseExpiresOn(String date) {
    return 'ينتهي $date';
  }

  @override
  String pharmacyLicenseReason(String reason) {
    return 'السبب: $reason';
  }

  @override
  String get pharmacyLicensePickProof => 'اختار ملف إثبات الترخيص';

  @override
  String get pharmacyLicensePickProofFirst =>
      'اكتب رقم الترخيص واختار ملف الإثبات الأول';

  @override
  String get pharmacyLicenseSubmit => 'قدّم للمراجعة';

  @override
  String get pharmacyLicenseSubmitted => 'الإثبات اتقدّم للمراجعة';

  @override
  String get pharmacyLicenseSubmitConfirmTitle => 'راجع قبل ما تبعت';

  @override
  String pharmacyLicenseSubmitConfirmFile(String file) {
    return 'الملف: $file';
  }

  @override
  String get pharmacyLicenseSubmitConfirmBody => 'هيتبعتوا للمراجعة. متأكد؟';

  @override
  String get pharmacyLicenseViewProof => 'شوف الإثبات';

  @override
  String get pharmacyLicenseInvalidNumber => 'رقم الترخيص قصير قوي';

  @override
  String get pharmacyLicenseInvalidDocument => 'ملف الإثبات ما اتقبلش';

  @override
  String get pharmacyLicenseProofTypeNotAllowed =>
      'الملف ده مش مقبول — الإثبات لازم يكون PDF أو صورة (JPG أو PNG أو WebP)';

  @override
  String get pharmacyLicenseProofTooBig =>
      'الملف أكبر من 10 ميجا — اختار ملف أصغر';

  @override
  String get pharmacyLicenseNotAllowed => 'صاحب المحل بس هو اللي يقدّم الإثبات';

  @override
  String get pharmacyLicenseFailed => 'حصلت مشكلة. جرّب تاني';

  @override
  String get pharmacyLicenseAdminTitle => 'تراخيص الصيدليات';

  @override
  String get pharmacyLicenseAdminNone => 'مفيش حاجة في القائمة دي';

  @override
  String get pharmacyLicenseAdminApprove => 'اعتماد';

  @override
  String get pharmacyLicenseAdminReject => 'رفض';

  @override
  String get pharmacyLicenseAdminRevoke => 'سحب';

  @override
  String get pharmacyLicenseAdminReason => 'السبب';

  @override
  String get pharmacyLicenseAdminReasonOptional => 'السبب (اختياري)';

  @override
  String get pharmacyLicenseAdminExpiryOptional => 'تاريخ الانتهاء (اختياري)';

  @override
  String get pharmacyLicenseAdminDone => 'خلص';

  @override
  String get pharmacyLicenseAdminNotAllowed =>
      'مش من حقك تقرر في إثبات المحل ده';

  @override
  String get pharmacyLicenseAdminReasonRequired => 'السبب مطلوب';

  @override
  String get pharmacyLicenseAdminInvalidExpiry => 'تاريخ الانتهاء عدى خلاص';

  @override
  String get pharmacyLicenseAdminAlreadyDecided => 'الإثبات ده اتقرر فيه خلاص';

  @override
  String get pharmacyLicenseAdminNotSubmitted => 'مفيش إثبات مستني للمحل ده';

  @override
  String get pharmacyLicenseAdminNotApproved => 'الترخيص ده مش معتمد';

  @override
  String get pharmacyLicenseAdminFailed => 'حصلت مشكلة. جرّب تاني';

  @override
  String get pharmacyLicenseAdminVersionChanged =>
      'الإثبات اتغيّر بعد ما شفته — راجعه من جديد قبل ما تقرر';

  @override
  String get typePharmacy => 'صيدلية';

  @override
  String get typeJuiceShop => 'عصير';

  @override
  String get typeFood => 'أكل جاهز';

  @override
  String get typeGeneral => 'محل عام';

  @override
  String get shopTypeRequestsTitle => 'طلبات أنواع المحلات';

  @override
  String get shopTypeRequestsSubtitle =>
      'تجار كتبوا نشاطهم يدويًا وينتظرون قرار النوع';

  @override
  String get shopTypeCurrentType => 'النوع الحالي:';

  @override
  String get shopTypeRequestedActivity => 'النشاط المطلوب';

  @override
  String shopTypeRequestedNameValue(String name) {
    return 'النشاط المطلوب: $name';
  }

  @override
  String shopTypeSubmittedAt(String date) {
    return 'أُرسل $date';
  }

  @override
  String shopTypeReviewedAt(String date) {
    return 'رُوجع $date';
  }

  @override
  String shopTypeApprovedType(String type) {
    return 'النوع المعتمد: $type';
  }

  @override
  String shopTypeReviewNote(String note) {
    return 'ملاحظة المراجعة: $note';
  }

  @override
  String get shopTypeApproveTitle => 'اعتماد نوع المحل';

  @override
  String get shopTypeRejectTitle => 'رفض الطلب';

  @override
  String get shopTypeSearchType => 'ابحث عن نوع المحل';

  @override
  String get shopTypeNoTypeMatches => 'مفيش نوع مطابق لبحثك';

  @override
  String get shopTypeNoteOptional => 'ملاحظة (اختيارية)';

  @override
  String get shopTypePickTypeRequired => 'اختر نوع المحل للمتابعة';

  @override
  String get shopTypeConfirmApprove => 'تأكيد الموافقة';

  @override
  String get shopTypeConfirmReject => 'تأكيد الرفض';

  @override
  String get shopTypeApprovedDone => 'تمت الموافقة على الطلب';

  @override
  String get shopTypeRejectedDone => 'الطلب اترفض';

  @override
  String get shopTypeEmptyPending => 'مفيش طلبات أنواع محلات معلقة';

  @override
  String get shopTypeEmptyApproved => 'مفيش طلبات معتمدة لسه';

  @override
  String get shopTypeEmptyRejected => 'مفيش طلبات مرفوضة لسه';

  @override
  String get shopTypeUnavailableTitle => 'لسه مش متاح';

  @override
  String get shopTypeUnavailableBody =>
      'طلبات أنواع المحلات لسه ماتفعّلتش. جرّب تاني بعدين.';

  @override
  String get shopTypeLoadFailed => 'تعذّر تحميل طلبات أنواع المحلات';

  @override
  String get shopTypeLoadMore => 'تحميل المزيد';

  @override
  String get shopTypeNotCashierType =>
      'النوع ده مش صالح للكاشير. اختار نوع تاني.';

  @override
  String get shopTypeAlreadyDecided =>
      'الطلب ده اتحسم بالفعل واتشال من القايمة.';

  @override
  String get shopTypeNotFound => 'الطلب ده مابقاش موجود واتشال من القايمة.';

  @override
  String get shopTypeMerchantNotFound =>
      'التاجر مابقاش موجود، فاتشال الطلب ده من القايمة.';

  @override
  String get shopTypeDecideFailed => 'مقدرناش نحفظ القرار. جرّب تاني.';

  @override
  String get merchantPenaltiesTitle => 'غرامات إلغاء بعد وصول الكابتن';

  @override
  String get merchantPenaltiesSubtitle =>
      'غرامات الطلبات اللي اتلغت بعد وصول الكابتن. أكّد أو اعترض قبل انتهاء المهلة.';

  @override
  String get merchantPenaltiesEntryHint =>
      'راجع الغرامات وأكّد أو اعترض قبل انتهاء المهلة';

  @override
  String get merchantPenaltiesEmpty => 'مفيش غرامات';

  @override
  String get merchantPenaltiesEmptyHint =>
      'معندكش غرامات إلغاء بعد وصول الكابتن.';

  @override
  String get mpStatePendingAck => 'مستنية تأكيدك';

  @override
  String get mpStateDisputed => 'اعتراضك قيد مراجعة الإدارة';

  @override
  String get mpStateEscalated => 'قيد مراجعة الإدارة بعد انتهاء مهلة التأكيد';

  @override
  String get mpStateOutstanding => 'مستحقة — لسه ما اتحصّلتش';

  @override
  String get mpStateExecuted => 'اتنفذت';

  @override
  String get mpStateCollected => 'اتحصّلت';

  @override
  String get mpStateRejected => 'اترفضت';

  @override
  String get mpStateWaived => 'اتعفى عنها';

  @override
  String get mpAckButton => 'تأكيد الغرامة';

  @override
  String get mpObjectButton => 'اعتراض';

  @override
  String get mpAckConfirmTitle => 'تأكيد الغرامة دي؟';

  @override
  String get mpAckConfirmBody =>
      'التأكيد بينفّذ الغرامة من محفظتك. لو مش موافق، اعترض بدل التأكيد.';

  @override
  String get mpObjectTitle => 'اعتراض على الغرامة';

  @override
  String get mpObjectNoteHint => 'سبب الاعتراض (هيوصل لمراجعة الإدارة)';

  @override
  String get mpObjectSubmit => 'إرسال الاعتراض';

  @override
  String mpDeadlineRemaining(Object hours, Object minutes) {
    return 'متبقي $hours ساعة و$minutes دقيقة للتأكيد أو الاعتراض';
  }

  @override
  String get mpDeadlinePassed => 'انتهت مهلة التأكيد';

  @override
  String mpOrderLabel(Object order) {
    return 'طلب $order';
  }

  @override
  String get mpRecordedAt => 'وقت التسجيل';

  @override
  String get mpReasonLabel => 'السبب';

  @override
  String get mpCodeExecuted => 'اتنفذت الغرامة';

  @override
  String get mpCodeDisputed => 'اعتراضك اتبعت لمراجعة الإدارة';

  @override
  String get mpCodeEscalatedObjectionRecorded =>
      'اتسجّل اعتراضك وهيتراجع مع التصعيد';

  @override
  String get mpCodeInAdminReview => 'الغرامة قيد مراجعة الإدارة';

  @override
  String get mpCodeNotPending => 'الغرامة دي مش مستنية قرار دلوقتي';

  @override
  String get mpCodeGenericError => 'حصلت مشكلة، حاول تاني';

  @override
  String get adminMerchantPenaltiesTitle => 'مراجعة غرامات التاجر';

  @override
  String get adminMpFilterDisputed => 'اعتراضات';

  @override
  String get adminMpFilterEscalated => 'مصعّدة';

  @override
  String get adminMpFilterAll => 'الكل';

  @override
  String get adminMpEmpty => 'مفيش حاجة للمراجعة';

  @override
  String get adminMpEmptyHint => 'مفيش غرامات تاجر مطابقة للفلتر ده.';

  @override
  String get adminMpAccept => 'قبول الغرامة';

  @override
  String get adminMpReject => 'رفض الغرامة';

  @override
  String get adminMpDecisionNoteHint => 'ملحوظة القرار (اختياري)';

  @override
  String get adminMpDecisionDone => 'اتسجّل القرار';

  @override
  String get adminMpDecisionFailed => 'القرار ما اتسجّلش';

  @override
  String get adminMpTotalAmount => 'إجمالي الغرامة';

  @override
  String get adminMpCaptainShare => 'نصيب الكابتن';

  @override
  String get adminMpPlatformShare => 'نصيب المنصة';

  @override
  String get adminMpObjectionNote => 'ملحوظة الاعتراض';

  @override
  String get adminMpEscalationEvidence => 'أدلة التصعيد';

  @override
  String get adminMpAckDeadline => 'مهلة التأكيد تنتهي';

  @override
  String get adminMpObjectedAt => 'وقت الاعتراض';

  @override
  String get adminMpEscalatedAt => 'وقت التصعيد';

  @override
  String get adminMpAckTimeoutLabel => 'مهلة تأكيد التاجر (ساعات)';

  @override
  String adminMpAckTimeoutCurrent(Object hours) {
    return 'المهلة الحالية: $hours ساعة';
  }

  @override
  String get adminMpAckTimeoutUnknown => 'المهلة الحالية مش متظبطة';

  @override
  String get adminMpAckTimeoutHint => 'عدد الساعات، مثال 48';

  @override
  String get adminMpAckTimeoutSave => 'حفظ المهلة';

  @override
  String adminMpAckTimeoutSaved(Object hours) {
    return 'اتحفظت المهلة: $hours ساعة';
  }

  @override
  String get adminMpAckTimeoutInvalid => 'اكتب عدد ساعات صحيح';

  @override
  String get captainCompensationsTitle => 'تعويضات إلغاء بعد وصولك';

  @override
  String get captainCompensationsEmpty =>
      'لسه مفيش تعويضات. لما تاجر يلغي بعد ما توصل، تعويضك هيظهر هنا.';

  @override
  String get capStatePendingAck => 'مستنية تأكيد التاجر';

  @override
  String get capStateDisputed => 'قيد مراجعة الإدارة';

  @override
  String get capStateEscalated =>
      'قيد مراجعة الإدارة بعد انتهاء مهلة تأكيد التاجر';

  @override
  String get capStateOutstanding => 'اتأكدت — مستنية التحصيل';

  @override
  String get capStateExecuted => 'اتنفذت';

  @override
  String get capStateRejected => 'اترفضت';

  @override
  String get capStateWaived => 'اتعفى عن التاجر';

  @override
  String get adminMpMerchant => 'التاجر';

  @override
  String get adminMpAcceptedDistance => 'مسافة القبول';

  @override
  String get adminMpArrivalDistance => 'مسافة الوصول عند الإلغاء';

  @override
  String get adminMpEvidenceOrder => 'الطلب';

  @override
  String get adminMpEvidenceAmount => 'إجمالي الغرامة';

  @override
  String get adminMpEvidenceCaptainShare => 'نصيب الكابتن';

  @override
  String get adminMpEvidencePlatformShare => 'نصيب المنصة';

  @override
  String get adminMpEvidenceReason => 'سبب الإلغاء';

  @override
  String get adminMpEvidenceCreatedAt => 'وقت تسجيل الغرامة';

  @override
  String get adminMpEvidenceDeadline => 'مهلة التأكيد';

  @override
  String get adminMpEvidenceReminderAt => 'وقت التذكير';

  @override
  String get adminMpEvidenceEscalatedAt => 'وقت التصعيد';

  @override
  String get adminMpEvidenceNotifications => 'إشعارات وصلت التاجر';

  @override
  String adminMpEvidenceDistanceKm(String value) {
    return '$value كم';
  }

  @override
  String adminMpEvidenceDistanceM(String value) {
    return '$value متر';
  }

  @override
  String get adminHandoffFollowups => 'متابعة التسليمات المعلّقة';

  @override
  String get handoffFollowupsEmpty => 'مفيش حاجة محتاجة متابعة';

  @override
  String get handoffFollowupsEmptyBody =>
      'أي شكوى، أو تسليم أكّده طرف ونسييه التاني أكتر من ٢٤ ساعة، بيظهر هنا.';

  @override
  String get handoffFollowupOrder => 'طلب';

  @override
  String get handoffFollowupResolve => 'إغلاق المتابعة';

  @override
  String get handoffFollowupResolveHint => 'ملاحظة (اختياري)';

  @override
  String get handoffFollowupResolved => 'المتابعة اتقفلت';

  @override
  String get handoffStatePending => 'مستنية تأكيد الطرفين';

  @override
  String get handoffStateMerchantConfirmed => 'التاجر أكد، مستنيين السواق';

  @override
  String get handoffStateDriverConfirmed => 'السواق أكد، مستنيين التاجر';

  @override
  String get handoffStateComplaint => 'عليها شكوى';

  @override
  String get handoffComplaintFromDriver => 'الشكوى من الكابتن';

  @override
  String get handoffComplaintFromMerchant => 'الشكوى من التاجر';

  @override
  String get handoffStateBothConfirmed => 'الطرفين أكدوا';

  @override
  String get handoffStateResolved => 'اتقفلت';

  @override
  String get languagePhoneOption => 'حسب لغة الهاتف';

  @override
  String get languageFirstRunTitle => 'اختر لغتك';

  @override
  String get authSignInCancelled => 'تسجيل الدخول اتلغى.';

  @override
  String get locationLatitudeLabel => 'الموقع (خط العرض)';

  @override
  String get locationLongitudeLabel => 'الموقع (خط الطول)';

  @override
  String get unitKilo => 'كيلو';

  @override
  String unitKilos(int count) {
    return '$count كيلو';
  }

  @override
  String get unitKiloAndQuarter => 'كيلو وربع';

  @override
  String get unitKiloAndHalf => 'كيلو ونص';

  @override
  String get unitThreeQuarterKilo => 'تلات أرباع كيلو';

  @override
  String unitGrams(int count) {
    return '$count جرام';
  }

  @override
  String unitForAmount(String amount) {
    return 'بـ $amount جنيه';
  }

  @override
  String get unitBundle => 'ربطة';

  @override
  String get unitOnePiece => 'وحدة واحدة';

  @override
  String unitPack(int count) {
    return 'عبوة $count';
  }

  @override
  String get unitCarton => 'كرتونة';

  @override
  String get unitLiter => 'لتر';

  @override
  String unitLiters(String count) {
    return '$count لتر';
  }

  @override
  String unitApproxKilo(String count) {
    return '≈ $count كيلو';
  }

  @override
  String unitApproxGrams(int count) {
    return '≈ $count جرام';
  }
}
