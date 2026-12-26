// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Ukrainian (`uk`).
class AppLocalizationsUk extends AppLocalizations {
  AppLocalizationsUk([String locale = 'uk']) : super(locale);

  @override
  String get noSavedAddressesMessage =>
      'Заощаджуйте свій будинок, роботу або будь-яке місце, щоб замовити швидше наступного разу.';

  @override
  String get accuracyApproximate =>
      'Ваше розташування приблизно. Налаштуйте шпильку на карті, якщо потрібно.';

  @override
  String get appTitle => 'Delwaqty';

  @override
  String get home => 'Головна';

  @override
  String get hello => 'Привітання';

  @override
  String helloName(String name) {
    return 'Привіт, $name 👋';
  }

  @override
  String get goodEvening => 'Добрий вечір';

  @override
  String get fastestWayToOrder => 'Найшвидший спосіб замовлення';

  @override
  String get places => 'Місця';

  @override
  String get freeDeliveryPromoSub => 'На замовлення понад 200 EGP';

  @override
  String get offersPromoSub => 'Ексклюзивні пропозиції на обраних магазинах';

  @override
  String get welcome => 'Ласкаво просимо';

  @override
  String get login => 'Увійти';

  @override
  String get signIn => 'Увійти';

  @override
  String get emailOrPhone => 'Електронна пошта або телефон';

  @override
  String get emailOrUsername => 'Електронна пошта або ім\'я користувача';

  @override
  String get rememberMe => 'Пам\'ятка';

  @override
  String get or => 'або';

  @override
  String get logout => 'Вийти';

  @override
  String get confirmLogout => 'Ви впевнені, що ви хочете увійти?';

  @override
  String get register => 'Реєстрація';

  @override
  String get createAccount => 'Створити обліковий запис';

  @override
  String get fillDetailsToStart => 'Заповнювати деталі, щоб розпочати роботу';

  @override
  String get preferencesTitle => 'Напрямки';

  @override
  String get customizeExperience => 'Налаштуйте свій досвід';

  @override
  String get receiveUpdatesOffers => 'Отримати оновлення та пропозиції';

  @override
  String get findNearbyServices => 'Знайти найближчі послуги';

  @override
  String get reviewAndConfirm => 'Огляд & Підтвердження';

  @override
  String get reviewSummaryHint =>
      'Переконайтеся, що все виправити перед створенням облікового запису';

  @override
  String get accountTypeLabel => 'Тип рахунку';

  @override
  String get documentsAttached => 'Документи прикріплено';

  @override
  String get noDocumentsRequired => 'Немає необхідних документів';

  @override
  String get email => 'Електронна пошта';

  @override
  String get location => 'Місцезнаходження';

  @override
  String get password => 'Пароль';

  @override
  String get forgotPassword => 'Забули пароль?';

  @override
  String get resetPassword => 'Зареєструвати пароль';

  @override
  String get settings => 'Налаштування';

  @override
  String get openSettings => 'Відкрити налаштування';

  @override
  String get profile => 'Профіль';

  @override
  String get language => 'Мова';

  @override
  String get theme => 'Теґи';

  @override
  String get darkMode => 'Темний режим';

  @override
  String get lightMode => 'Легкий режим';

  @override
  String get systemMode => 'Система';

  @override
  String get save => 'Зберегти';

  @override
  String get merchantDeliveryPolicyTitle => 'Умови доставки';

  @override
  String get merchantDeliveryPolicySaved => 'Умови доставки оновлено';

  @override
  String get merchantDeliveryPolicyFailed =>
      'Чи не можна оновити умови доставки';

  @override
  String merchantDeliveryPolicyOpenGroup(int otherStoreCount) {
    return 'Цей магазин входить до відкритої групи оформлення замовлення. Інших магазинів у ній: $otherStoreCount. Дочекайтеся завершення групи, перш ніж змінювати спосіб доставки, або зверніться до підтримки, якщо вона залишиться відкритою.';
  }

  @override
  String merchantDeliveryPolicyOpenGroupsWithOthers(int groupCount) {
    return 'Цей магазин входить до $groupCount відкритих груп оформлення замовлення, у яких беруть участь інші магазини. Дочекайтеся їх завершення перед зміною способу доставки або зверніться до підтримки, якщо вони залишаться відкритими.';
  }

  @override
  String merchantDeliveryPolicyOpenGroupsOwnStore(int groupCount) {
    return 'Цей магазин входить до $groupCount відкритих груп оформлення замовлення, у яких є лише він. Дочекайтеся їх завершення перед зміною способу доставки або зверніться до підтримки, якщо вони залишаться відкритими.';
  }

  @override
  String merchantDeliveryPolicyRange(String min, String max) {
    return 'Введіть від $min до $max';
  }

  @override
  String get merchantDeliveryPolicyMinutes => 'хв';

  @override
  String get merchantDeliveryPolicyReasonOptional => 'Додатково';

  @override
  String get cancel => 'Скасувати';

  @override
  String get delete => 'Видалити';

  @override
  String get edit => 'Редагувати';

  @override
  String get submit => 'Надіслати';

  @override
  String get loading => 'Завантаження...';

  @override
  String get error => 'Помилка';

  @override
  String get success => 'Успіх';

  @override
  String get noData => 'Немає даних, доступних';

  @override
  String get retry => 'Повторити';

  @override
  String get confirm => 'Підтвердити';

  @override
  String get yes => 'Так';

  @override
  String get no => 'Ні';

  @override
  String get ok => 'OK';

  @override
  String get appName => 'Delwaqty';

  @override
  String get share => 'Поділитися';

  @override
  String get appNameAr => 'دلوقتي';

  @override
  String get splashTagline => 'Що потрібно. Один додаток.';

  @override
  String get splashTaglineAlt => 'Every need. One app.';

  @override
  String get egyptStatementLead => 'Єгипет.';

  @override
  String get egyptStatementBody => 'Завжди рухає світ уперед.';

  @override
  String get egyptStatementLeadAlt => 'Egypt.';

  @override
  String get egyptStatementBodyAlt => 'Always moving the world forward.';

  @override
  String get madeInEgypt => 'Зроблено в Єгипті';

  @override
  String get madeInEgyptAlt => 'Made in Egypt 🇪🇬';

  @override
  String get splashLoading => 'Підготовити свій досвід...';

  @override
  String get onboardingNext => 'Далі';

  @override
  String get onboardingSkip => 'Пропустити';

  @override
  String get onboardingDone => 'Почати';

  @override
  String get onboardingTitle1 => 'Всі ваші потреби... в одному додатку';

  @override
  String get onboardingDesc1 =>
      'Замовити продукти харчування, книжкові послуги і магазин в інтернеті з магазинів біля вас. Все, що вам потрібно, прямо в пальці.';

  @override
  String get onboardingTitle2 => 'Замовити їжу';

  @override
  String get onboardingDesc2 =>
      'Відкрийте для себе ресторани, розгляньте меню, налаштуйте свій коктейль, і отримаєте його швидко до ваших дверей.';

  @override
  String get onboardingTitle3 => 'Замовити квитки';

  @override
  String get onboardingDesc3 =>
      'Чистка, електрика, сантехніка, ремонт змінного струму — книга перевірених професіоналів за секундами.';

  @override
  String get onboardingTitle4 => 'Відстежити замовлення';

  @override
  String get onboardingDesc4 =>
      'Відстеження в режимі реального часу, карта в реальному часі, драйвер ETA та миттєві повідомлення для кожного замовлення.';

  @override
  String get onboardingTitle5 => 'Почати зараз';

  @override
  String get onboardingDesc5 =>
      'Все обертається навколо Delwaqty. Ваш суперзастосунок для повсякденного життя.';

  @override
  String get welcomeTitle => 'Привітання Delwaqty';

  @override
  String get welcomeSubtitle => 'Замовляйте. Купуйте. Все в Delwaqty.';

  @override
  String get welcomeLoginButton => 'У мене вже є обліковий запис';

  @override
  String get welcomeRegisterButton => 'Створити новий обліковий запис';

  @override
  String get welcomeGuestButton => 'Продовжити в гостях';

  @override
  String get fullName => 'Повне ім\'я';

  @override
  String get confirmPassword => 'Підтвердити пароль';

  @override
  String get alreadyHaveAccount => 'У вас є обліковий запис?';

  @override
  String get dontHaveAccount => 'Чи не існує облікового запису?';

  @override
  String get resetEmailSent =>
      'Ваш пароль було змінено. Ви можете зареєструватися зараз.';

  @override
  String get resetEmailHint =>
      'Введіть номер телефону та підтвердьте його через WhatsApp, потім оберіть новий пароль.';

  @override
  String get backToLogin => 'Повернутися до входу';

  @override
  String get noConnection => 'Ні підключення до Інтернету';

  @override
  String get connectionRestored => 'Відновлено підключення до Інтернету';

  @override
  String get continueAsGuest => 'Продовжити в гостях';

  @override
  String get getStarted => 'Почати';

  @override
  String get appearance => 'Зовнішній вигляд';

  @override
  String get notifications => 'Сповіщення';

  @override
  String get rewards => 'Перегородки';

  @override
  String get rewardsHint => 'День народження та ювілейні нагороди';

  @override
  String get noRewards => 'Ні винагороди ще';

  @override
  String get noRewardsMessage =>
      'На Ваш день народження надається винагорода та на Вашому рахунку.';

  @override
  String get rewardBirthday => 'Нагорода День Народження';

  @override
  String get rewardAnniversary => 'Ювілейна винагорода';

  @override
  String rewardPeriodBirthday(int year) {
    return 'Подарунок День Народження $year';
  }

  @override
  String rewardPeriodAnniversary(int years) {
    return 'З нами $years роки';
  }

  @override
  String get rewardStatusGranted => 'Нагородження';

  @override
  String get rewardStatusClaimed => 'Коктейль';

  @override
  String get rewardStatusExpired => 'Очікується';

  @override
  String get benefitNone => 'Подарунок';

  @override
  String get benefitCoupon => 'Купони';

  @override
  String get benefitPromoCode => 'Промокод';

  @override
  String get benefitOffer => 'Пропозиція';

  @override
  String get benefitCodeCopy => 'Промокод';

  @override
  String get benefitFreeDelivery => 'Безкоштовна доставка';

  @override
  String get back => 'Назад';

  @override
  String get requiredField => 'Потрібні';

  @override
  String get search => 'Пошук';

  @override
  String get searchHint => 'Шукати...';

  @override
  String get searchNoResults => 'Немає результатів';

  @override
  String get searchNoResultsMessage =>
      'Спробуйте різні формати пошуку або переглядайте категорії.';

  @override
  String get sortBy => 'Сортувати за';

  @override
  String get sortByDistance => 'Відстань';

  @override
  String get sortByRating => 'Рейтинги';

  @override
  String get sortByPrice => 'Ціна';

  @override
  String get popular => 'Популярний';

  @override
  String get restaurants => 'Ресторани';

  @override
  String get grocery => 'Продукти';

  @override
  String get supermarket => 'Супермаркет';

  @override
  String get fruits => 'Фрукти та яйця';

  @override
  String get meat => 'М\'ясо та птиця';

  @override
  String get seafood => 'Морепродукти';

  @override
  String get bakery => 'Хлібобулочний';

  @override
  String get sweets => 'Цукерки & Десерти';

  @override
  String get flowers => 'Квіти та подарунки';

  @override
  String get clothing => 'Одягнена';

  @override
  String get shoes => 'Туфлі';

  @override
  String get electronics => 'Електроніка';

  @override
  String get mobile => 'Мобільні телефони';

  @override
  String get furniture => 'М\'які меблі';

  @override
  String get fashion => 'Мода';

  @override
  String get appliances => 'Головна Техніка';

  @override
  String get homeServices => 'Головна Послуги';

  @override
  String get cafe => 'Кафе та напої';

  @override
  String get petShop => 'Магазини домашніх тварин';

  @override
  String get fitness => 'Фітнес та тренажери';

  @override
  String get gas => 'Газові станції';

  @override
  String get carwash => 'Автомобільна мийка';

  @override
  String get delivery => 'Доставка';

  @override
  String get offers => 'Пропозиції';

  @override
  String get recommended => 'Рекомендовані';

  @override
  String get nearby => 'Поруч';

  @override
  String get recentOrders => 'Останні замовлення';

  @override
  String get viewAll => 'Переглянути все';

  @override
  String get mainCategories => 'Основні категорії';

  @override
  String get discoverNearby => 'Відкрийте для себе';

  @override
  String get homeHeadline => 'Delwaqty .. все, що потрібно';

  @override
  String get homeHeadlineSub => 'Ресторани • магазини • послуги . і більше';

  @override
  String get discoverBest => 'Знайти кращий';

  @override
  String get nearbySubtitle => 'Найкращі варіанти вашого розташування';

  @override
  String get closest => 'Неподалік';

  @override
  String get topRated => 'Топ Номінальний';

  @override
  String get egyptStatementTitle => 'Єгипет';

  @override
  String get egyptStatementTagline => 'Завжди перемістіть світ вперед';

  @override
  String get greetingSubtitle =>
      'Завжди з вами ... всі ваші потреби в одному місці';

  @override
  String get addToCart => 'Додати в кошик';

  @override
  String get cart => 'Кошик';

  @override
  String get checkout => 'Оформити замовлення';

  @override
  String get placeOrder => 'Замовлення місця';

  @override
  String get orderPlaced => 'Зареєструватися!';

  @override
  String get orderTracking => 'Відстежити замовлення';

  @override
  String get orderHistory => 'Історія замовлення';

  @override
  String get myOrders => 'Мої замовлення';

  @override
  String get deliveryAddress => 'Адреса доставки';

  @override
  String get paymentMethod => 'Спосіб оплати';

  @override
  String get orderSummary => 'Замовити резюме';

  @override
  String get subtotal => 'Позагальна';

  @override
  String get deliveryFee => 'Вартість доставки';

  @override
  String get tax => 'Податки';

  @override
  String get total => 'Разом';

  @override
  String get estimatedTime => 'Орієнтовний час';

  @override
  String get estimatedArrival => 'Орієнтовне прибуття';

  @override
  String get minutes => 'хв';

  @override
  String get orderStatus => 'Статус замовлення';

  @override
  String get deliveryStatus => 'Статус доставки';

  @override
  String get driverAssignedPending => 'Водій буде присвоєно найближчим часом';

  @override
  String get driverSearchRetried => 'Пошук драйвера знову';

  @override
  String get dispatchStuckMessage =>
      'Ні водієві, прийнятий ще. Переконайтеся, що у вас є підключення до Інтернету і спробуйте ще раз.';

  @override
  String get deliveryAddressNotFound =>
      'Не знайшовши цю адресу. Будь ласка, введіть більш конкретну адресу.';

  @override
  String get loginRequired => 'Спочатку увійдіть';

  @override
  String get thisDevice => 'Пристрої';

  @override
  String get accountDeletionInfo =>
      'Ви вийшли з облікового запису. Якщо видалення облікового запису не вдалося, напишіть нам на delwaqty.app@gmail.com';

  @override
  String get emptyCart => 'Ваш кошик порожній';

  @override
  String get emptyCartMessage => 'Почати роботу з ресторанами та магазинами.';

  @override
  String get clearCart => 'Очистити кошик';

  @override
  String get browseMerchants => 'Бруней-Даруссалам';

  @override
  String get proceedToCheckout => 'Процедури для виїзду';

  @override
  String get noOrders => 'Немає замовлень';

  @override
  String get noOrdersMessage => 'Історія ваших замовлень з\'явиться тут.';

  @override
  String get categoriesTitle => 'Категорії';

  @override
  String get workingHours => 'Робочі години';

  @override
  String get deliveryTime => 'Час доставки';

  @override
  String get rating => 'Рейтинг';

  @override
  String get reviews => 'Відгуки';

  @override
  String get menu => 'Меню';

  @override
  String get details => 'Детальніше';

  @override
  String get gallery => 'Книжкова';

  @override
  String get offersTab => 'Пропозиції';

  @override
  String get branches => 'Галузі';

  @override
  String get addBranch => 'Додати відділення';

  @override
  String get branchName => 'Назва відділення';

  @override
  String get phone => 'Телефон';

  @override
  String get address => 'Адреса';

  @override
  String get selectBranch => 'Виберіть відділення';

  @override
  String get applyCoupon => 'Застосувати купон';

  @override
  String get couponCode => 'Код купона';

  @override
  String get removeCoupon => 'Видалити купон';

  @override
  String get couponApplied => 'Застосувати купон!';

  @override
  String get couponInvalid => 'Недійсний код купона';

  @override
  String get quantity => 'Кількість';

  @override
  String get specialInstructions => 'Особлива інструкція';

  @override
  String get specialInstructionsHint => 'Будь-які алергії або переваги?';

  @override
  String get orderConfirmed => 'Замовлення підтверджено';

  @override
  String get orderConfirmedMessage =>
      'Ваше замовлення було підтверджено, і купець готує його.';

  @override
  String get preparing => 'Підготовка';

  @override
  String get ready => 'Готово';

  @override
  String get outForDelivery => 'Для доставки';

  @override
  String get delivered => 'Доставлено';

  @override
  String get cancelled => 'Скасування';

  @override
  String get rateOrder => 'Оцініть замовлення';

  @override
  String get reorder => 'Замовити знову';

  @override
  String get callDriver => 'Дзвоните до драйвера';

  @override
  String get chatDriver => 'Чат з водієм';

  @override
  String get shareLocation => 'Місцезнаходження';

  @override
  String get thankYou => 'Дякуємо!';

  @override
  String get orderSuccessMessage =>
      'Ваше замовлення успішно оформлено. Ви можете відстежувати його в реальному часі.';

  @override
  String get backToHome => 'Додому';

  @override
  String get trackYourOrder => 'Відстежити замовлення';

  @override
  String get itemAddedToCart => 'Додати в кошик';

  @override
  String get viewCart => 'Переглянути кошик';

  @override
  String get selectDeliveryAddress => 'Адреса доставки';

  @override
  String get addNewAddress => 'Додати нову адресу';

  @override
  String get addressLabel => 'Етикетка (наприклад, Головна)';

  @override
  String get addressLocationRequired =>
      'Підберіть розташування на карті, щоб зберегти цю адресу.';

  @override
  String get addressSaved => 'Адреса збережена.';

  @override
  String get savedAddresses => 'Збережені адреси';

  @override
  String get myAddresses => 'Моя адреса';

  @override
  String get addAddress => 'Додати адресу';

  @override
  String get addressLabelHint => 'Ім\'я (будинки, Робота ...)';

  @override
  String get setAsDefaultAddress => 'Встановити як за замовчуванням';

  @override
  String get defaultAddressBadge => 'За замовчуванням';

  @override
  String get deleteAddressConfirm => 'Видалити цю збережену адресу?';

  @override
  String get addressDeleted => 'Адреса видалено';

  @override
  String get addressUpdated => 'Адреса оновлений';

  @override
  String get noSavedAddresses => 'Не збережені адреси';

  @override
  String get addressLine1 => 'Адресна лінія 1';

  @override
  String get addressLine2 => 'Адресна лінія 2';

  @override
  String get city => 'Місто';

  @override
  String get postalCode => 'Поштовий індекс';

  @override
  String get cashOnDelivery => 'Оплата готівкою при отриманні';

  @override
  String get cashOnDeliveryHint => 'Збірний кур\'єром з доставкою';

  @override
  String get totalIncludesDelivery => 'Разом, доставка включено';

  @override
  String get creditCard => 'Кредитна картка';

  @override
  String get digitalWallet => 'Цифровий гаманець';

  @override
  String get selectPaymentMethod => 'Оберіть спосіб оплати';

  @override
  String get apply => 'Застосувати';

  @override
  String get orderDetails => 'Деталі замовлення';

  @override
  String get orderTimeline => 'Замовити час';

  @override
  String itemCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count товарів',
      many: '$count товарів',
      few: '$count товари',
      one: '$count товар',
      zero: 'Немає товарів',
    );
    return '$_temp0';
  }

  @override
  String get itemCountOther => 'Письма';

  @override
  String get egp => 'ЕГП';

  @override
  String get provTabCashier => 'Касира';

  @override
  String get provTabMenu => 'Меню';

  @override
  String get provManageMenu => 'Меню управління';

  @override
  String get provTabItems => 'Пункт';

  @override
  String get provManageItems => 'Керування предметами';

  @override
  String get provTabTableBookings => 'Бронювання столиків';

  @override
  String get provTabJobs => 'Вакансії';

  @override
  String get provServiceRequests => 'Сервісні запити';

  @override
  String get provTabLessonRequests => 'Уроки запитів';

  @override
  String get provTabAppointments => 'Записи';

  @override
  String get provTabMyServices => 'Мої послуги';

  @override
  String get provTabMyLessons => 'Мій урок';

  @override
  String get provMyServicesPrices => 'Послуги та ціни';

  @override
  String get provMyLessonsPrices => 'Наші уроки та ціни';

  @override
  String get provPricesAdminManaged =>
      'Ціни встановлюються командою адміністратора. Зв\'язатися з нами';

  @override
  String get provEmptyServices =>
      'Немає послуг, що реєструються на вашому обліковому записі, але';

  @override
  String get provEmptyLessons =>
      'Немає уроків, які зареєструються на вашому обліковому записі, але';

  @override
  String get provHourlyRate => 'Почасова ставка';

  @override
  String get provFixedPrice => 'Фіксована ціна';

  @override
  String get provPriceNotSet => 'Ціна не встановлена адміністратором';

  @override
  String get searchRestaurants => 'Пошук ресторанів...';

  @override
  String get searchProducts => 'Пошук товарів';

  @override
  String get filters => 'Фільтри';

  @override
  String get openNow => 'Відкрито зараз';

  @override
  String get priceRange => 'Діапазон цін';

  @override
  String get freeDelivery => 'Безкоштовна доставка';

  @override
  String get minOrder => 'Мінуси';

  @override
  String addMoreToReachMinOrder(String amount, String currency) {
    return 'Подати заявку $amount $currency більше, ніж мінімальне замовлення';
  }

  @override
  String get highestRated => 'Найвища номінальна';

  @override
  String get discount => 'Знижка';

  @override
  String get enterCouponCode => 'Введіть код купона';

  @override
  String get resolved => 'Запобігання';

  @override
  String get pending => 'В очікуванні';

  @override
  String get confirmed => 'Підтверджений';

  @override
  String get pickedUp => 'Підібрані';

  @override
  String get inTransit => 'Перехід';

  @override
  String get onboardingTitle6 => 'Інтернет магазин';

  @override
  String get onboardingDesc6 =>
      'Від крупи до електроніки, моди до меблів — магазин від сотні магазинів і отримати швидку доставку.';

  @override
  String get loginWithGoogle => 'Продовжити з Google';

  @override
  String get loginWithApple => 'Продовжити з Apple';

  @override
  String get loginWithFacebook => 'Продовжити з Facebook';

  @override
  String get loginWithPhone => 'Продовжити роботу з телефоном';

  @override
  String get orContinueWith => 'Або продовжити через';

  @override
  String get agreementPrefix => 'Ви погоджуєтесь з нами ';

  @override
  String get termsOfService => 'Умови надання послуг';

  @override
  String get and => ' і ';

  @override
  String get privacyPolicy => 'Політика конфіденційності';

  @override
  String get superAppTagline => 'Ваш щоденний супер додаток';

  @override
  String get allServicesInOneApp => 'Всі послуги в одному додатку';

  @override
  String get fastDelivery => 'Швидка доставка';

  @override
  String get fastDeliveryDesc =>
      'Отримайте ваші замовлення, доставлені протягом декількох хвилин';

  @override
  String get trustedMerchants => 'Довірені агенти';

  @override
  String get trustedMerchantsDesc =>
      'Тільки перевірені та зверху оброблені магазини';

  @override
  String get liveTracking => 'Відстежити посилку';

  @override
  String get liveTrackingDesc =>
      'Відстежуйте замовлення в режимі реального часу';

  @override
  String get guestMode => 'Гість режим';

  @override
  String get guestModeHint =>
      'Зареєструйтеся, щоб отримати доступ до ваших замовлень, улюблених та профілів.';

  @override
  String get noResults => 'Немає результатів';

  @override
  String get errorLoading =>
      'Хтось пішов неправильно. Будь ласка, спробуйте ще раз.';

  @override
  String get nearbyEmptyHint =>
      'Поблизу продавців не знайдено. Спробуйте розширити пошук.';

  @override
  String get nearbyServiceEmptyHint =>
      'Поруч немає виконавців послуг. Спробуйте розширити пошук.';

  @override
  String homeDistanceKm(String km) {
    return '$km км';
  }

  @override
  String homeDistanceMeters(String m) {
    return '$m м.кв';
  }

  @override
  String get homeNearbyWidened => 'Не дуже багато місць, тому це найближче.';

  @override
  String get checkYourEmail => 'Перевірити електронну пошту';

  @override
  String emailConfirmationSent(Object email) {
    return 'Ми надіслали посилання для підтвердження на $email. Перевірте вхідні та натисніть посилання, щоб активувати обліковий запис.';
  }

  @override
  String get goToLogin => 'Перейти до вмісту';

  @override
  String get admin => 'Адмін';

  @override
  String get discover => 'Огляд';

  @override
  String get searchMerchantsProducts => 'Пошук продавців, товарів ...';

  @override
  String get all => 'Всі';

  @override
  String get featured => 'Вибрані';

  @override
  String get allMerchants => 'Всі товари';

  @override
  String get noMerchantsFound => 'Не знайдено купців';

  @override
  String get open => 'Відкрити';

  @override
  String get closed => 'Зачинено';

  @override
  String get markAllRead => 'Ознайомитися з усіма читаннями';

  @override
  String get noNotifications => 'Немає повідомлень';

  @override
  String get noNotificationsMessage =>
      'Ти все спійманий! Тут з’являться нові повідомлення.';

  @override
  String get totalUsers => 'Усього користувачів';

  @override
  String get totalMerchants => 'Продавці';

  @override
  String get totalOrders => 'Всього замовлень';

  @override
  String get revenue => 'Виноград';

  @override
  String get activeDrivers => 'Активні драйвери';

  @override
  String get recentActivity => 'Недавня діяльність';

  @override
  String get noDataAvailable => 'Немає даних, доступних';

  @override
  String get noRecentActivity => 'Немає недавньої активності';

  @override
  String get errorLoadingMetrics => 'метрика завантаження помилок';

  @override
  String get errorLoadingActivity => 'Діяльність завантаження помилок';

  @override
  String get userManagement => 'Управління Користувачами';

  @override
  String get searchUsers => 'Пошук користувачів';

  @override
  String get addUser => 'Додати користувача адміністратора';

  @override
  String get noUsersFound => 'Не знайдено користувачів';

  @override
  String get activate => 'Активувати';

  @override
  String get suspend => 'Суспенд';

  @override
  String get role => 'Рольові';

  @override
  String get create => 'Створити';

  @override
  String get orderManagement => 'Управління замовленням';

  @override
  String get searchOrders => 'Пошук замовлень...';

  @override
  String get filterOrders => 'Замовлення фільтра';

  @override
  String get noOrdersFound => 'Не знайдено замовлення';

  @override
  String get noOrdersFoundHint => 'Нові замовлення покажуть тут';

  @override
  String get markInTransit => 'Марка в переїзді';

  @override
  String get markDelivered => 'Марка, що здійснила';

  @override
  String get cancelOrder => 'Замовити дзвінок';

  @override
  String get merchantManagement => 'Управління магазинами';

  @override
  String get searchMerchantsAdmin => 'Пошук продавців ...';

  @override
  String get noMerchantsAdmin => 'Не знайдено купців';

  @override
  String get filter => 'Фільтри';

  @override
  String get verify => 'Підтвердити';

  @override
  String get setPending => 'Комплектація';

  @override
  String get platformSettings => 'Налаштування платформи';

  @override
  String get generalSettings => 'Загальні налаштування';

  @override
  String get supportEmail => 'Підтримка електронної пошти';

  @override
  String get maxDriversPerZone => 'Max Драйвери за зони';

  @override
  String get defaultDeliveryRadiusKm =>
      'Максимальний радіус доставки за замовчуванням (км)';

  @override
  String get maintenanceMode => 'Режим технічного обслуговування';

  @override
  String get maintenanceModeDesc => 'Тимчасово відключити додаток';

  @override
  String get saveSettings => 'Зберегти налаштування';

  @override
  String get settingsSaved => 'Налаштування збережених';

  @override
  String get settingsFailed => 'Не вдалося зберегти налаштування';

  @override
  String get account => 'Обліковий запис';

  @override
  String get privacySecurity => 'Конфіденційність та безпека';

  @override
  String get helpCenter => 'Довідковий центр';

  @override
  String get about => 'Про застосунок';

  @override
  String get version => 'Версія 1.0.0';

  @override
  String get legal => 'Законодавство';

  @override
  String get verified => 'Перевірено';

  @override
  String get riyadhSaudiArabia => 'Riyadh, Саудівська Аравія';

  @override
  String get searchingForLocation => 'Пошук по місцезнаходження...';

  @override
  String get locationUnavailable => 'Місцезнаходження недоступне';

  @override
  String get dineIn => 'Діна в';

  @override
  String get takeaway => 'Випадок';

  @override
  String get reserveATable => 'Зарезервувати столик';

  @override
  String get noBranches => 'Немає доступних гілок';

  @override
  String get primaryBranch => 'Основне відділення';

  @override
  String get distanceAway => 'доля';

  @override
  String get km => 'км';

  @override
  String get prepTime => 'Час прибуття';

  @override
  String avgPrepTime(Object minutes) {
    return 'Ауг. $minutes хв';
  }

  @override
  String opensAt(Object time) {
    return 'Відкрито $time';
  }

  @override
  String closesAt(Object time) {
    return 'Закрити $time';
  }

  @override
  String get closedToday => 'Закрити сьогодні';

  @override
  String get openToday => 'Відкритий сьогодні';

  @override
  String get selectDate => 'Виберіть дату';

  @override
  String get selectTime => 'Виберіть час';

  @override
  String get partySize => 'Розмір партії';

  @override
  String get guests => 'гості';

  @override
  String get availableSlots => 'Доступні слоти';

  @override
  String get noSlotsAvailable => 'Немає доступних слотів для цієї дати';

  @override
  String get confirmReservation => 'Підтвердити бронювання';

  @override
  String get reservationConfirmed => 'Бронювання Підтвердити!';

  @override
  String get reservationPending => 'Резервне копіювання';

  @override
  String get reservationCancelled => 'Бронювання Скасований';

  @override
  String get cancelReservation => 'Скасувати бронювання';

  @override
  String get modifyReservation => 'Перевірити бронювання';

  @override
  String get specialRequests => 'Спеціальні пропозиції';

  @override
  String get specialRequestsHint =>
      'Будь-які харчові потреби або переваги для сидіння?';

  @override
  String get duration => 'Тривалість';

  @override
  String minutesValue(Object value) {
    return '$value хв';
  }

  @override
  String get myReservations => 'Мої бронювання';

  @override
  String get noReservations => 'Немає бронювань';

  @override
  String get noReservationsMessage =>
      'Забронюйте столик у улюбленому ресторані.';

  @override
  String get upcomingReservations => 'Майбутні';

  @override
  String get pastReservations => 'Письма';

  @override
  String get activeOffers => 'Активні пропозиції';

  @override
  String get noOffersAvailable => 'Немає пропозицій';

  @override
  String validUntil(Object date) {
    return 'Дійсно до $date';
  }

  @override
  String minOrderRequired(Object amount, Object currency) {
    return 'Мін. Замовити $amount $currency';
  }

  @override
  String get useOffer => 'Скористатися пропозицією';

  @override
  String get offerExpired => 'Пропозиція завершена';

  @override
  String get automaticOffers => 'Автозапчасті пропозиції';

  @override
  String percentageOff(Object value) {
    return '$value% знижки';
  }

  @override
  String fixedOff(Object amount, Object currency) {
    return '$amount $currency знижка';
  }

  @override
  String get deliveryZones => 'Зони доставки';

  @override
  String get deliveryAvailableFeeAtCheckout =>
      'Доставка доступна для цього магазину — плата за доставку та час, показаний при оформленні замовлення';

  @override
  String get deliversTo => 'Достави';

  @override
  String zoneDeliveryFee(Object currency, Object fee) {
    return 'Доставка: $fee $currency';
  }

  @override
  String zoneMinOrder(Object amount, Object currency) {
    return 'Мін. Замовити: $amount $currency';
  }

  @override
  String estimatedDeliveryTime(Object minutes) {
    return 'до$minutes хв';
  }

  @override
  String get chooseOptions => 'Оберіть опції';

  @override
  String get requiredOption => 'Потрібні';

  @override
  String get optionalOption => 'Додатково';

  @override
  String get selectOne => 'Виберіть один';

  @override
  String selectUpTo(Object count) {
    return 'Виберіть $count';
  }

  @override
  String additionalCost(Object amount, Object currency) {
    return '+$amount $currency';
  }

  @override
  String get searchMenu => 'Пошук у меню...';

  @override
  String get noProductsInCategory => 'Немає товарів в цій категорії';

  @override
  String get popularItems => 'Популярні товари';

  @override
  String get mostRequested => 'Найбільш затребувані';

  @override
  String get allCategories => 'Всі';

  @override
  String get outOfStock => 'Немає в наявності';

  @override
  String get inStock => 'В наявності';

  @override
  String get writeReview => 'Напишіть відгук';

  @override
  String get ratingBreakdown => 'Рейтинг Відхилення';

  @override
  String ratingBreakdownIncludesProducts(Object count) {
    return 'Містить оцінки ресторану та товарів ($count)';
  }

  @override
  String basedOnReviews(Object count) {
    return 'На основі $count Відгуки';
  }

  @override
  String get noReviewsYet => 'Немає відгуків';

  @override
  String get noComment => 'Немає коментарів';

  @override
  String get beTheFirst => 'Будьте першим, хто залишив відгук!';

  @override
  String get yourRating => 'Ваш рейтинг';

  @override
  String get yourReview => 'Ваш відгук';

  @override
  String get submitReview => 'Подати відгук';

  @override
  String get reviewAlreadySubmitted => 'Ви вже переглядали цей порядок.';

  @override
  String get reviewSubmitted => 'Огляд подано! Дякую.';

  @override
  String get reviewNeedsDeliveredOrder =>
      'Ви можете оцінити цей магазин після того, як ви отримаєте свій перший замовлення з нього.';

  @override
  String get reviewAlreadyRatedStore => 'Ви вже оціните цей магазин.';

  @override
  String get serviceReviewNeedsCompletedBooking =>
      'Ви можете оцінити цей сервіс після завершення першого бронювання.';

  @override
  String get selectBranchFirst => 'Будь ласка, оберіть відділення першим';

  @override
  String get today => 'Сьогодні';

  @override
  String get tomorrow => 'Завтра';

  @override
  String get fullMenu => 'Повне меню';

  @override
  String get viewFullMenu => 'Переглянути меню';

  @override
  String get allOffers => 'Всі пропозиції';

  @override
  String get allReviews => 'Всі відгуки';

  @override
  String get contactInfo => 'Контактна інформація';

  @override
  String get directions => 'Маршрут';

  @override
  String get shareRestaurant => 'Поділитися рестораном';

  @override
  String get reportRestaurant => 'Звіти';

  @override
  String get merchantDashboard => 'Панель продавця';

  @override
  String get overview => 'Огляд';

  @override
  String get days => 'Дні народження';

  @override
  String get analytics => 'Аналітика';

  @override
  String get quickActions => 'Короткі дії';

  @override
  String get todayOrders => 'Сьогоднішні замовлення';

  @override
  String get viewOrders => 'Переглянути замовлення';

  @override
  String get manageProducts => 'Продукція';

  @override
  String get createOffer => 'Створити пропозицію';

  @override
  String get manageOffers => 'Керування пропозиціями';

  @override
  String get yourOffers => 'Ваші пропозиції';

  @override
  String get addOffer => 'Додати пропозицію';

  @override
  String get editOffer => 'Редагувати пропозицію';

  @override
  String get deleteOffer => 'Пропозиція для видалення';

  @override
  String get offerTitle => 'Назва пропозиції';

  @override
  String get enterOfferTitle => 'Введіть назву пропозиції';

  @override
  String get offerDescription => 'Опис (необов\'язково)';

  @override
  String get enterOfferDescription => 'Опис вакансії';

  @override
  String get discountType => 'Тип знижки';

  @override
  String get percentage => 'Проценти';

  @override
  String get fixedAmount => 'Фіксоване кріплення';

  @override
  String get discountValue => 'Вартість знижки';

  @override
  String get enterDiscountValue => 'Введіть значення знижки';

  @override
  String get minimumOrder => 'Мін. Замовити';

  @override
  String get enterMinimumOrder => 'Введіть мінімальний розмір замовлення';

  @override
  String get maximumDiscount => 'Максимальна знижка (за бажанням)';

  @override
  String get enterMaximumDiscount => 'Введіть максимальну знижку';

  @override
  String get startDate => 'Дата початку';

  @override
  String get endDate => 'Дата закінчення';

  @override
  String get activateOffer => 'Актуальна пропозиція';

  @override
  String get deactivateOffer => 'Пропозиція деактивації';

  @override
  String get confirmDeleteOffer =>
      'Ви впевнені, що ви хочете видалити цю пропозицію?';

  @override
  String get offerCreated => 'Пропозиція, створена успішно';

  @override
  String get offerUpdated => 'Пропозиція оновлена успішно';

  @override
  String get offerDeleted => 'Отримувати видалені успішно';

  @override
  String get noOffersYet => 'Немає пропозицій';

  @override
  String get noOffersMessage =>
      'Створіть свою першу пропозицію для залучення клієнтів';

  @override
  String get searchOffers => 'Пошук пропозицій...';

  @override
  String get orders => 'Замовлення';

  @override
  String get accepted => 'Прийнято';

  @override
  String get customer => 'Клієнт';

  @override
  String get accept => 'Прийняти';

  @override
  String get reject => 'Відхилити';

  @override
  String get startPreparing => 'Старт підготовки';

  @override
  String get markReady => 'Марк Готовий';

  @override
  String get editProduct => 'Редагування продукту';

  @override
  String get addProduct => 'Додати товар';

  @override
  String get productPrice => 'Ціна';

  @override
  String get comparePrice => 'Стара ціна (покупка)';

  @override
  String get productDescription => 'Опис';

  @override
  String get productCategory => 'Категорія';

  @override
  String get productStock => 'Кількість акцій';

  @override
  String get productAvailable => 'Доступні для клієнтів';

  @override
  String get productImageUrl => 'URL-адреса зображення (необов\'язково)';

  @override
  String get saveProduct => 'Зберегти продукт';

  @override
  String get productSaved => 'Продукт збережений';

  @override
  String get productSaveFailed => 'Збережіть не вдалося, спробуйте знову';

  @override
  String get saveChanges => 'Збереження змін';

  @override
  String get invalidImageUrl => 'Недійсна URL-адреса зображення';

  @override
  String get addProductImage => 'Додати зображення товару';

  @override
  String get productName => 'Назва продукту';

  @override
  String get enterProductName => 'Ім\'я продукту';

  @override
  String get fieldRequired => 'Це поле обов\'язково';

  @override
  String get description => 'Опис';

  @override
  String get enterDescription => 'Вкажіть опис';

  @override
  String get price => 'Ціна';

  @override
  String get invalidPrice => 'Будь ласка, введіть дійсну ціну';

  @override
  String get category => 'Категорія';

  @override
  String get enterCategory => 'Введіть категорію';

  @override
  String get imageUrl => 'URL-адреси';

  @override
  String get available => 'Доступно';

  @override
  String get unavailable => 'Недоступно';

  @override
  String get productAvailableHint => 'Доступність продукту';

  @override
  String get featuredProductHint => 'Показати цей продукт на головній сторінці';

  @override
  String get productUpdated => 'Продукт оновлений успішно';

  @override
  String get productCreated => 'Продукт, створений успішно';

  @override
  String get noProductsFound => 'Не знайдено товарів';

  @override
  String get noResultsFound => 'Немає результатів';

  @override
  String get deleteProduct => 'Видалити продукт';

  @override
  String get areYouSureYouWantToDelete => 'Ви впевнені, що хочете видалити';

  @override
  String get areYouSureYouWantToLogout => 'Ви впевнені, що ви хочете увійти?';

  @override
  String get productDeleted => 'Видалено продукт';

  @override
  String get reservationDetails => 'Деталі бронювання';

  @override
  String partyOf(Object count) {
    return 'Партія $count';
  }

  @override
  String atTime(Object time) {
    return 'о $time';
  }

  @override
  String onDate(Object date) {
    return 'Про нас $date';
  }

  @override
  String table(Object number) {
    return 'Табл. $number';
  }

  @override
  String get seatInfo => 'Інформація про морепродукти';

  @override
  String get noItems => 'Немає товарів';

  @override
  String get addItem => 'Додати товар';

  @override
  String get removeItem => 'Видалити';

  @override
  String maxQuantity(Object quantity) {
    return 'Макс. $quantity';
  }

  @override
  String minQuantity(Object quantity) {
    return 'Мінуси $quantity';
  }

  @override
  String get monday => 'Понеділок';

  @override
  String get tuesday => 'Вівторок';

  @override
  String get wednesday => 'Середа';

  @override
  String get thursday => 'Четвер';

  @override
  String get friday => 'П\'ятниця';

  @override
  String get saturday => 'Субота';

  @override
  String get sunday => 'Недільна';

  @override
  String get tryDifferentDate => 'Спробуйте іншу дату або розмір партії.';

  @override
  String get perGuest => 'за гість';

  @override
  String get myFavorites => 'Обране';

  @override
  String get favoriteMerchants => 'Продавці';

  @override
  String get favoriteProviders => 'Постачальники послуг';

  @override
  String get favoriteProducts => 'Продукція';

  @override
  String get noFavorites => 'Немає фаворитів';

  @override
  String get noFavoritesMessage =>
      'Натисніть значок серця на будь-якому товарі чи магазині, щоб зберегти його тут.';

  @override
  String get noFavoriteProvidersMessage =>
      'Натисніть на будь-який купець, щоб зберегти його тут.';

  @override
  String get noFavoriteMerchantsMessage =>
      'Затисніть серце на будь-який магазин, щоб зберегти його тут.';

  @override
  String get noFavoriteProductsMessage =>
      'Затисніть серце на будь-який продукт, щоб зберегти його тут.';

  @override
  String get addedToFavorites => 'Додати до обраного';

  @override
  String get removedFromFavorites => 'Зняти з улюбленців';

  @override
  String get favoritesTab => 'Вибрані';

  @override
  String get noGalleryImages => 'Немає зображень галереї, доступні ще.';

  @override
  String get addOns => 'Довідники';

  @override
  String get orderCompletedTitle => 'Зареєструватися!';

  @override
  String get orderCompletedMessage =>
      'Ваше замовлення було доставлено успішно. Ви можете відстежити його в режимі реального часу.';

  @override
  String estimatedArrivalTime(Object minutes) {
    return 'Орієнтовне прибуття: $minutes хв';
  }

  @override
  String get glassCardLabel => 'Скляна картка';

  @override
  String get skeletonLoading => 'Завантаження...';

  @override
  String get menuCategories => 'Категорії';

  @override
  String get popularFirst => 'Спочатку популярні';

  @override
  String get priceLowToHigh => 'Ціна: низька до високої';

  @override
  String get priceHighToLow => 'Ціна: Висока до низьких';

  @override
  String get filterByCategory => 'Фільтр за категоріями';

  @override
  String itemAddedToCartSuccess(Object name) {
    return '$name до кошика';
  }

  @override
  String get viewFullMenuHint => 'Перегляд повного меню';

  @override
  String get restaurantGallery => 'Ресторанна галерея';

  @override
  String get shareThisRestaurant => 'Поділитися з друзями';

  @override
  String get reportIssue => 'Повідомити про проблему';

  @override
  String get callRestaurant => 'Дзвоните до ресторану';

  @override
  String get wallet => 'Гаманець';

  @override
  String get availableBalance => 'Доступний баланс';

  @override
  String get topUp => 'Поповнити';

  @override
  String get transactions => 'Трансакції';

  @override
  String get recentTransactions => 'Останні операції';

  @override
  String get noTransactions => 'Ніяких операцій';

  @override
  String get topUpToGetStarted => 'Почати свій гаманець';

  @override
  String get walletNoActivity => 'Ваш гаманець ще не працює.';

  @override
  String get selectAmount => 'Виберіть розмір';

  @override
  String get bankTransfer => 'Банківський переказ';

  @override
  String get confirmTopUp => 'Підтвердити поповнення';

  @override
  String get loginToViewWallet =>
      'Будь ласка, ввійти, щоб переглянути свій гаманець';

  @override
  String get loginToViewFavorites => 'Увійдіть, щоб переглянути обране';

  @override
  String get loginToViewReservations =>
      'Увійдіть, щоб переглянути ваші бронювання';

  @override
  String get loginToViewServiceBookings =>
      'Увійдіть, щоб переглянути ваші записи на послуги';

  @override
  String get loginToViewOrders => 'Увійдіть, щоб переглянути ваші замовлення';

  @override
  String get loginToViewAddresses =>
      'Увійдіть, щоб переглянути ваші збережені адреси';

  @override
  String get driverDashboard => 'Панель кур\'єра';

  @override
  String get deliveryAccess => 'Ваш доступ';

  @override
  String get deliveryAccessSubtitle => 'Профіль роботи з доставки';

  @override
  String get accessManagedInAdmin =>
      'Управління ролями та дозволами Delwaqty Адміністратор.';

  @override
  String get ownerFullControl => 'Власник - повний контроль доставки.';

  @override
  String get accessRole => 'Поточна роль';

  @override
  String get accessStatus => 'Статус';

  @override
  String get accessUnavailable => 'Дані доступу зараз недоступні.';

  @override
  String get online => 'Онлайн';

  @override
  String get offline => 'Оффлайн';

  @override
  String get totalDeliveries => 'Всього товарів';

  @override
  String get earnings => 'Заробіток';

  @override
  String get vehicleInfo => 'Інформація про транспорт';

  @override
  String get availableDeliveries => 'Доступні пропозиції';

  @override
  String get todayRevenue => 'Сьогоднішні події';

  @override
  String get pendingOrders => 'Замовлення в очікуванні';

  @override
  String get inProgress => 'Прогрес';

  @override
  String fieldRequiredWithName(Object field) {
    return '$field обов\'язковий';
  }

  @override
  String get emailRequired => 'Обов\'язкова електронна пошта';

  @override
  String get emailInvalid => 'Введіть дійсну адресу електронної пошти';

  @override
  String get phoneRequired => 'Номер телефону необхідний';

  @override
  String get phoneInvalid => 'Введіть дійсний номер телефону';

  @override
  String get passwordRequired => 'Пароль обов\'язково';

  @override
  String get passwordTooShort => 'Пароль повинен бути не менше 8 символів';

  @override
  String fieldMustBeAtLeast(Object field, Object min) {
    return '$field повинен бути принаймні $min Зірки';
  }

  @override
  String fieldMustBeAtMost(Object field, Object max) {
    return '$field повинні бути в більшості $max Зірки';
  }

  @override
  String get passwordsDoNotMatch => 'Пароль не відповідає';

  @override
  String get security => 'Охорона';

  @override
  String get privacy => 'Конфіденційність';

  @override
  String get changePassword => 'Зміна пароля';

  @override
  String get loginActivity => 'Вхідна діяльність';

  @override
  String get dataPrivacy => 'Дані та конфіденційність';

  @override
  String get locationSharing => 'Місцеположення';

  @override
  String get notificationPreferences => 'Відповідні переваги';

  @override
  String get sharePhoneWithCaptain => 'Поділіться своїм числом з кур\'єром';

  @override
  String get sharePhoneWithCaptainSubtitle =>
      'Вимкнено за замовчуванням. Увімкніть, щоб показувати свій номер кур’єру та магазину, доки замовлення в дорозі.';

  @override
  String get phoneShareTitle => 'Поділіться своїм номером з кур\'єром?';

  @override
  String get phoneShareBody =>
      'кур\'єр може викликати вас, якщо вони не можуть знайти адресу. Ми поділимося цим замовленням тільки.';

  @override
  String get phoneShareAction => 'Поділіться своїм номером';

  @override
  String get phoneShareNotNow => 'Не зараз';

  @override
  String get phoneShareDone =>
      'Ваш номер передано кур’єру для цього замовлення.';

  @override
  String get captainSharePhoneSetting =>
      'Поділіться своїм номером з замовником';

  @override
  String get captainSharePhoneSettingSubtitle =>
      'Вимкнено за замовчуванням. Увімкніть, щоб показувати свій номер клієнту під час доставки.';

  @override
  String get captainPhoneShareTitle => 'Поділіться своїм номером з клієнтом?';

  @override
  String get captainPhoneShareBody =>
      'Зателефонуйте нам, якщо вони не можуть знайти пікап. Ми поділимося цим замовленням тільки.';

  @override
  String get captainPhoneShareDone =>
      'Ваш номер передано клієнту для цього замовлення.';

  @override
  String get currentLocation => 'Поточне розташування';

  @override
  String get whereTo => 'Де придбати?';

  @override
  String get work => 'Робота';

  @override
  String get economy => 'Економ';

  @override
  String get comfort => 'Зручності';

  @override
  String get premium => 'Про компанію';

  @override
  String get rateDriverPrompt => 'Який водій?';

  @override
  String get addFeedback => 'Додати відгук';

  @override
  String get submitRating => 'Рейтинг дозволів';

  @override
  String get pickup => 'Самовивіз';

  @override
  String get dropoff => 'Місце доставки';

  @override
  String get distance => 'Відстань';

  @override
  String get time => 'час';

  @override
  String get type => 'Типи';

  @override
  String get close => 'Закрити';

  @override
  String get driverArriving => 'Водій прибув';

  @override
  String get arrived => 'Прибув';

  @override
  String get driverEnRoute => 'Драйвер за маршрутом';

  @override
  String get cancelReasonWrongAddress => 'Вхід на адресу Wrong';

  @override
  String get cancelReasonChangedMind => 'Змінений мій розум';

  @override
  String get cancelReasonDriverDelay => 'Драйвер дуже довго';

  @override
  String get cancelReasonOther => 'Інші причини';

  @override
  String get cheapest => 'Найдешевші';

  @override
  String get medium => 'Автомобіль середнього розміру';

  @override
  String get luxury => 'Розкішний автомобіль';

  @override
  String get enterDestination => 'Введіть адресу призначення';

  @override
  String get savedPlace => 'Ощадне місце';

  @override
  String get setDestination => 'Встановити пункт призначення';

  @override
  String get destination => 'Напрямок';

  @override
  String get matched => 'Драйвер збігається';

  @override
  String get pleaseLogIn => 'Будь ласка, ввійти';

  @override
  String errorWithMessage(Object message) {
    return 'Помилка: $message';
  }

  @override
  String get becomeADriver => 'Стати водієм';

  @override
  String get joinFleetSubtitle =>
      'Приєднуйся до нашого автопарку та запустіть прибуток';

  @override
  String get registerNow => 'Зареєструватися зараз';

  @override
  String get notSet => 'Не встановлено';

  @override
  String get clear => 'Прозорий';

  @override
  String get dateOfBirth => 'Дата народження';

  @override
  String get dateOfBirthPrivacy =>
      'Ваша дата народження є приватною. Для надання винагород на день народження і не показаний іншим користувачам.';

  @override
  String get verificationRejectedTitle => 'Перевірка відхилена';

  @override
  String get verificationRejectedMessage =>
      'Ваші реєстраційні документи були відхилені. Будь ласка, зв\'яжіться з службою підтримки або намагайтеся зареєструватися.';

  @override
  String verificationRejectionReason(Object reason) {
    return 'Причини: $reason';
  }

  @override
  String get verificationRejectReasonTitle => 'Причини відхилення';

  @override
  String get verificationRejectReasonHint =>
      'Потрібні. Це буде показано для учасника.';

  @override
  String get reapplyVerification => 'Реплі';

  @override
  String get reapplyVerificationConfirmation =>
      'Відповідність з новими документами?';

  @override
  String get reapplyVerificationSuccess =>
      'Передача підтвердження для рецензування';

  @override
  String get verificationReapplyFailed =>
      'Заборонено переадресувати перевірку. Будь ласка, спробуйте ще раз.';

  @override
  String get noDeliveriesAvailable => 'Немає доступних товарів';

  @override
  String get enterValidAmount => 'Введіть дійсну суму більше нуля';

  @override
  String get topUpSuccessful => 'Успішний розвиток';

  @override
  String topUpFailed(Object error) {
    return 'Не вдалося: $error';
  }

  @override
  String get applePay => 'Apple Pay';

  @override
  String get noTrackingData => 'Немає даних відстеження';

  @override
  String get trackingUpdatesHint => 'Відстеження оновлень з\'явиться тут.';

  @override
  String get user => 'Користувач';

  @override
  String get justNow => 'В даний час';

  @override
  String get currencySymbol => 'EGP';

  @override
  String amountWithCurrency(Object amount, Object currency) {
    return '$amount $currency';
  }

  @override
  String get goOnline => 'Перейти в онлайн';

  @override
  String get goOffline => 'Оффлайн';

  @override
  String get youAreOnline => 'Ви онлайн';

  @override
  String get youAreOffline => 'Ви офлайн';

  @override
  String get arrivedAtPickup => 'Прибув при пікапі';

  @override
  String get waitingForPassenger => 'Очікується клієнту';

  @override
  String get enterPickupOtp => 'Введіть код пікап';

  @override
  String get otpVerification => 'Код підтвердження';

  @override
  String get invalidOtp => 'Неточний код';

  @override
  String get todayEarnings => 'Сьогодні';

  @override
  String get weeklyEarnings => 'Цей тиждень';

  @override
  String get monthlyEarnings => 'На цьому місяці';

  @override
  String get withdraw => 'Зняти';

  @override
  String get withdrawRequest => 'Зняття запиту';

  @override
  String get bonuses => 'Бонуси';

  @override
  String get driverDocuments => 'Документи';

  @override
  String get drivingLicense => 'Ліцензії на водіння';

  @override
  String get vehicleRegistration => 'Реєстрація транспорту';

  @override
  String get identityDocument => 'Ідентифікаційний документ';

  @override
  String get uploadDocument => 'Завантажити документ';

  @override
  String get verificationPending => 'В очікуванні';

  @override
  String get rejected => 'Відхилено';

  @override
  String get deliveryHub => 'Дозволити';

  @override
  String get vehicleManagement => 'Управління транспортними засобами';

  @override
  String get addVehicle => 'Додати автомобіль';

  @override
  String get vehicleModel => 'Модель транспортного засобу';

  @override
  String get vehiclePlateLabel => 'Номер пластини';

  @override
  String get vehicleColorLabel => 'Колір';

  @override
  String get searchingForDriver => 'Шукаємо найближчого кур’єра…';

  @override
  String get driverOnTheWay => 'Драйвер на шляху';

  @override
  String get driverArrived => 'Ваш водій прибув';

  @override
  String get distanceLabel => 'Відстань';

  @override
  String get minutesShort => 'хв';

  @override
  String get kmShort => 'км';

  @override
  String get savedPlaces => 'Збережені місця';

  @override
  String get addHome => 'Додати будинок';

  @override
  String get addWork => 'Додати роботу';

  @override
  String get homeAddress => 'Домашня адреса';

  @override
  String get workAddress => 'Робоча адреса';

  @override
  String get favoritePlaces => 'Популярні місця';

  @override
  String get searchDestination => 'Де придбати?';

  @override
  String get confirmPickup => 'Підтвердити пікап';

  @override
  String get promoCode => 'Промокод';

  @override
  String get applyPromo => 'Застосувати';

  @override
  String get promoApplied => 'Промо-застосування';

  @override
  String get promoInvalid => 'Недійсний промокод';

  @override
  String get copyCode => 'Копіювати код';

  @override
  String get codeCopied => 'Код скопіювати!';

  @override
  String get dataExported => 'Ваші дані скопійовані до буферу обміну';

  @override
  String get cash => 'Готівка';

  @override
  String get card => 'Карта сайту';

  @override
  String get rateYourDriver => 'Оцініть драйвера';

  @override
  String get complaint => 'Скарга';

  @override
  String get fileComplaint => 'Файл Скарги';

  @override
  String get support => 'Підтримка';

  @override
  String get favoriteDrivers => 'Вибрані драйвери';

  @override
  String daysAgo(Object count) {
    return '$count дн. тому';
  }

  @override
  String hoursAgo(Object count) {
    return '$count год тому';
  }

  @override
  String minutesAgo(Object count) {
    return '$count хв тому';
  }

  @override
  String get weekdayMon => 'Пн';

  @override
  String get weekdayTue => 'Твитнуть';

  @override
  String get weekdayWed => 'Прованс';

  @override
  String get weekdayThu => 'Чорти';

  @override
  String get weekdayFri => 'П\'ятий';

  @override
  String get weekdaySat => 'Сб';

  @override
  String get weekdaySun => 'Нд';

  @override
  String get comingSoon => 'Скорочення';

  @override
  String get builtWithLove => 'Побудований з любов\'ю Delwaqty збірка';

  @override
  String get dataCreditsTitle => 'Кредитування даних';

  @override
  String get dataCreditsBody =>
      'OCHA COD-AB Єгипет (CC BY-IGO)\nПрізвища розміщення: GeoNames (CC BY 4.0) та OpenStreetMap (ODbL)';

  @override
  String get pageNotFound => 'Сторінку не знайдено';

  @override
  String get driverFound => 'Водій знайдений!';

  @override
  String get noDriversFound =>
      'Поблизу немає драйверів. Будь ласка, спробуйте ще раз.';

  @override
  String get pickupCode => 'Код купона';

  @override
  String get shareCodeWithDriver => 'Поділіться цим кодом з водієм в пікапі';

  @override
  String get luggage => 'Багаж';

  @override
  String get choosePayment => 'Спосіб оплати';

  @override
  String get promoRemoved => 'Сприяти видаленню';

  @override
  String get confirmDestination => 'Підтвердити призначення';

  @override
  String get waitingForAcceptance => 'Зв\'язатися з драйверами';

  @override
  String driversNearby(Object count) {
    return '$count Драйвери';
  }

  @override
  String get yourDriver => 'Ваш водій';

  @override
  String get vehicleDetails => 'Деталі автомобіля';

  @override
  String arrivesInMinutes(Object minutes) {
    return 'Прибуття в $minutes хв';
  }

  @override
  String get loadingMap => 'Завантаження карт...';

  @override
  String seatsAndBags(Object bags, Object seats) {
    return '$seats сидіння, $bags Пакети';
  }

  @override
  String seatsOnly(Object seats) {
    return '$seats сидіння';
  }

  @override
  String get documents => 'Документи';

  @override
  String get performance => 'Ефективність';

  @override
  String get ratings => 'Рейтинги';

  @override
  String get navigate => 'Навігація';

  @override
  String get arrive => 'Архив';

  @override
  String get incomingRequest => 'Взяти заявку на поїздку';

  @override
  String get estimatedEarnings => 'Орієнтовні заробітки';

  @override
  String get acceptanceRate => 'Нормативна ставка';

  @override
  String get pendingWithdrawals => 'Виведення в очікуванні';

  @override
  String get withdrawFunds => 'Зняття коштів';

  @override
  String get requestWithdrawal => 'Зняття запиту';

  @override
  String get withdrawalRequested => 'Зняття запиту';

  @override
  String get earningsCredited => 'Присвоюється зараховано';

  @override
  String get waitingForRides => 'Очікується запит на доставку';

  @override
  String get goOnlineToReceive =>
      'Перейти на веб-сайт, щоб отримувати запити про поїздки';

  @override
  String get arrivingAtPickup => 'Голова для пікапу';

  @override
  String get enterOtpToStart => 'Введіть код замовника для запуску доставки';

  @override
  String get confirmArrival => 'Я прибув';

  @override
  String get away => 'доля';

  @override
  String get plateNumber => 'Номер пластини';

  @override
  String get vehicleMake => 'ЗАМОВИТИ';

  @override
  String get phoneNumber => 'Номер телефону';

  @override
  String get seats => 'Кошик';

  @override
  String get withdrawalMethod => 'Метод вилучення';

  @override
  String get minimumFareNotMet => 'Мінімальна сума доставки не відповідає';

  @override
  String get amountExceedsBalance => 'Сума перевищує баланс';

  @override
  String get enterAmount => 'Введіть номер';

  @override
  String get earningsHistory => 'Історія заробітку';

  @override
  String get trip => 'Поїздка';

  @override
  String get bonus => 'Бонус';

  @override
  String get withdrawalType => 'Зняття коштів';

  @override
  String get adjustment => 'Регулювання';

  @override
  String get driverBusy => 'У вас вже є активний відпочинок';

  @override
  String get done => 'Готово';

  @override
  String get recentSearches => 'Нещодавні';

  @override
  String get favorites => 'Обране';

  @override
  String get airport => 'Аеропорт';

  @override
  String get hospital => 'Лікарня';

  @override
  String get shopping => 'Покупки';

  @override
  String get more => 'Більше';

  @override
  String get searchResults => 'Результати';

  @override
  String get searchOnMap => 'Встановити на карті';

  @override
  String get chooseOnMap => 'Виберіть на карті';

  @override
  String get saveThisPlace => 'Заощаджуйте це місце';

  @override
  String get clearAll => 'Очистити всі';

  @override
  String get networkError => 'Мережеві помилки. Перевірити підключення.';

  @override
  String get replySent => 'Відправлення відправлено';

  @override
  String get updatedSuccessfully => 'Ажурирано успішно';

  @override
  String get tryAgain => 'Спробуйте ще раз';

  @override
  String get addFavorite => 'Додати улюблений';

  @override
  String get removeFavorite => 'Видалити';

  @override
  String get placeSaved => 'Збережені місця';

  @override
  String get locationServicesOff => 'Послуги локації';

  @override
  String get rateLimitReached =>
      'Занадто багато запитів, будь ласка, почекайте мить';

  @override
  String get confirmLocation => 'Підтвердити розташування';

  @override
  String get setOnMap => 'Встановити на карті';

  @override
  String get searchPlaceholderCity => 'Пошук місця або адреси';

  @override
  String get onboardingCompleted => 'На борту завершено';

  @override
  String get onboardingTitle => 'Реєстрація';

  @override
  String get personalInfo => 'Особиста інформація';

  @override
  String get nationalId => 'Національний ідентифікаційний номер';

  @override
  String get profilePhoto => 'Веб-камера';

  @override
  String get uploadPhoto => 'Завантажити Photo';

  @override
  String get uploadDrivingLicense => 'Завантаження водіння ліцензія';

  @override
  String get uploadVehicleRegistration => 'Реєстрація автомобіля';

  @override
  String get insurance => 'Страхування';

  @override
  String get uploadInsurance => 'Завантажити Документ страхування';

  @override
  String get vehicleCategory => 'Категорія автомобіля';

  @override
  String get vehicleTukTuk => 'Тюк Тюк';

  @override
  String get vehicleTricycle => 'Трицикли';

  @override
  String get vehicleMotorcycle => 'Мотоцикли';

  @override
  String get vehicleScooter => 'Скутер';

  @override
  String get vehicleElectricScooter => 'Електричний скутер';

  @override
  String get vehicleMiniScooter => 'Міні Скутер';

  @override
  String get vehicleBicycle => 'Велосипеди';

  @override
  String get vehicleCar => 'Кар\'єра';

  @override
  String get vehicleVan => 'фургон';

  @override
  String get vehiclePickup => 'Пилки';

  @override
  String get vehicleLightTransport => 'Легкий транспорт';

  @override
  String get vehicleYear => 'Автомобільний рік';

  @override
  String get vehicleColor => 'Колір автомобіля';

  @override
  String get next => 'Далі';

  @override
  String get previous => 'Попередній';

  @override
  String get submitRegistration => 'Реєстрація';

  @override
  String get registrationSubmitted => 'Здійснено реєстрацію';

  @override
  String get registrationPendingApproval =>
      'Ваша реєстрація є затвердженням адміністратора';

  @override
  String get editVehicle => 'Редагування автомобіля';

  @override
  String get vehicleActive => 'Активний';

  @override
  String get vehicleInactive => 'Неактивний';

  @override
  String get vehicleVerified => 'Перевірено';

  @override
  String get vehicleNotVerified => 'Не перевірено';

  @override
  String get noVehicles => 'Немає транспортних засобів, зареєстрованих раніше';

  @override
  String get documentManagement => 'Управління документами';

  @override
  String get vehiclePhoto => 'Автомобіль Фото';

  @override
  String get documentPending => 'Попередній огляд';

  @override
  String get documentVerified => 'Перевірено';

  @override
  String get documentRejected => 'Відхилено';

  @override
  String get noDocuments => 'Немає документів, що завантажуються';

  @override
  String get replaceDocument => 'Замінити документ';

  @override
  String get expiresOn => 'Закінчується';

  @override
  String get rejectionReason => 'Причини введення';

  @override
  String get walletBreakdown => 'Гаманець Відхилення';

  @override
  String get bonusBalance => 'Бонуси';

  @override
  String get incentiveBalance => 'Проценти';

  @override
  String get totalWithdrawn => 'Загальний знімок';

  @override
  String get cancellationRate => 'Нормативно-правовий розрахунок';

  @override
  String stepOf(Object current, Object total) {
    return 'Кроки $current з $total';
  }

  @override
  String get tapToUpload => 'Натисніть, щоб завантажити';

  @override
  String get uploadComingSoon =>
      'Функція завантаження буде доступна найближчим часом';

  @override
  String get tawsila => 'Поїздка';

  @override
  String get tawsilaDesc => 'Забронювати поїздку в будь-який час';

  @override
  String get directDelivery => 'Пряма доставка';

  @override
  String get whereToDeliver => 'Де доставити?';

  @override
  String get pickupFrom => 'Підібратися з?';

  @override
  String get describeYourOrder => 'Опишіть своє замовлення';

  @override
  String get requestDelivery => 'Замовити доставку';

  @override
  String get superAdmin => 'СуперАдмін';

  @override
  String get deliverTo => 'Доставити до';

  @override
  String get setMyLocation => 'Налаштуйте своє місце';

  @override
  String get placeDescription => 'Опишіть розташування або пам\'ятки';

  @override
  String get placeDescriptionHint =>
      'Приклад: Поруч з супермаркетом, корпус 5, квартира 3';

  @override
  String get customerPhone => 'Номер телефону';

  @override
  String get customerPhoneHint => 'Ваш номер телефону для водія';

  @override
  String get saveNumber => 'Заощаджувати номер';

  @override
  String get numberSaved => 'Збережений номер телефону';

  @override
  String get shoppingList => 'Список товарів';

  @override
  String get itemName => 'Назва товару';

  @override
  String get itemPrice => 'Орієнтовна ціна';

  @override
  String get itemQuantity => 'Кількість';

  @override
  String get approvePurchase => 'Затвердження придбання';

  @override
  String get rejectPurchase => 'Відхилити';

  @override
  String get totalCost => 'Вартість';

  @override
  String get serviceFee => 'Плата за обслуговування';

  @override
  String get grandTotal => 'Загальна сума';

  @override
  String get invoice => 'Інвойс';

  @override
  String get invoiceDetails => 'Деталі вступу';

  @override
  String get previousOrders => 'Попереднє замовлення';

  @override
  String get noPreviousOrders => 'Попередніх замовлень ще немає';

  @override
  String get priceListReceived => 'Отримано прайс-лист';

  @override
  String get priceListDescription =>
      'Будь ласка, перевірте витрати та затвердження';

  @override
  String get orderItems => 'Замовити товари';

  @override
  String get priceBreakdown => 'Ціна Відхилення';

  @override
  String get deliveryCostLabel => 'Доставка';

  @override
  String get serviceFeeLabel => 'Сервіси';

  @override
  String get errorLoadingData => 'Дані про завантаження помилок';

  @override
  String get family => 'Сім\'я';

  @override
  String get friend => 'Дружини';

  @override
  String get colleague => 'Колегія';

  @override
  String get other => 'Інша';

  @override
  String get call => 'Зателефонувати';

  @override
  String get pushNotification => 'Пушка';

  @override
  String get both => 'Яка';

  @override
  String get deleteContact => 'Видалити контакт';

  @override
  String deleteContactConfirmation(Object name) {
    return 'Видаляє $name від ваших перевірених контактів?';
  }

  @override
  String get editContact => 'Редагувати контакти';

  @override
  String get name => 'Ім\'я';

  @override
  String get emailOptional => 'Електронна пошта (необов\'язково)';

  @override
  String get relationship => 'Зв\'язки';

  @override
  String get notificationMethod => 'Спосіб сповіщення';

  @override
  String get notificationsDisabled => 'Вимкнено';

  @override
  String get editLabel => 'Редагування';

  @override
  String get saveLabel => 'Зберегти';

  @override
  String get deleteLabel => 'Видаляє';

  @override
  String get unitKg => 'Кг';

  @override
  String get unitPiece => 'Кількість';

  @override
  String get unitNone => 'Немає';

  @override
  String get pieceUnitBox => 'Колеса';

  @override
  String get pieceUnitCarton => 'Картон';

  @override
  String get pieceUnitLiter => 'Література';

  @override
  String get selectUnit => 'Одиниця';

  @override
  String get weightNone => 'Немає дробу';

  @override
  String get weightQuarter => 'Квартал кг';

  @override
  String get weightHalf => 'Половина кг';

  @override
  String get weightThird => '3-х кг';

  @override
  String get weightThreeQuarters => 'Три квартали кг';

  @override
  String get weightEighth => 'Восьмий кг';

  @override
  String get weightFifth => 'П\'ятий кг';

  @override
  String get weightBundle => 'Бундл';

  @override
  String get gettingLocation => 'Отримання місця розташування...';

  @override
  String get locationError => 'Чи не вистачить ваше місце розташування';

  @override
  String get accuracyInsufficient =>
      'Точність струму недостатня (1 м потрібно). Перемістіть біля вікна або перейдіть до відкритого майданчика і спробуйте знову.';

  @override
  String get improvingAccuracy => 'Покращення точності розташування...';

  @override
  String get retryLocation => 'птиця';

  @override
  String get retryNow => 'Віджети зараз';

  @override
  String get trackingNotFound =>
      'Не знайдено. Чи може бути скасовано або приховано.';

  @override
  String get trackingLoadTimeout =>
      'На відміну від доставки. Перевірити підключення і спробувати знову.';

  @override
  String get yesterday => 'Учора';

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
      'Delwaqty - Ваш сервіс і доставка. Ми з\'єднуємо вас з кращими ресторанами і магазинами в області швидкого і надійного сервісу.';

  @override
  String get supportEmailAddress => 'support@delwaqty.com';

  @override
  String get driverManagement => 'Управління доставкою';

  @override
  String get active => 'Активний';

  @override
  String get accountDeactivated => 'Деактивовано';

  @override
  String get searchDrivers => 'Пошук по назві або телефону...';

  @override
  String get noAdminDriversFound => 'Не знайдено драйверів';

  @override
  String get noDriversMatch =>
      'Без драйверів, які відповідають критеріям пошуку.';

  @override
  String get suspended => 'Підвіска';

  @override
  String get tripsLabel => 'подорожі';

  @override
  String get plateLabel => 'Тарілка:';

  @override
  String get searching => 'Шукаємо';

  @override
  String get completed => 'Заповнений';

  @override
  String get seated => 'За столом';

  @override
  String get assigned => 'Визначено';

  @override
  String get deliveryManagement => 'Управління доставкою';

  @override
  String get food => 'Їжа';

  @override
  String get parcel => 'Пиріг';

  @override
  String get package => 'Пакети';

  @override
  String get noDeliveriesFound => 'Немає відправлень';

  @override
  String get noDeliveriesCreated => 'Немає відправлень, які були створені ще.';

  @override
  String get noDeliveriesSelectedType =>
      'Немає поставок з вибраним типом обслуговування.';

  @override
  String get deliveryNumber => 'Доставка #';

  @override
  String get from => 'Від';

  @override
  String get to => 'Доля';

  @override
  String get updateStatus => 'Оновити статус';

  @override
  String get markPickedUp => 'Mark Picked Вгору';

  @override
  String get revenueOverview => 'Огляд доходів';

  @override
  String get revenueChart => 'Діаграма зворотного зв\'язку';

  @override
  String get orderTrends => 'Замовити Тенденції';

  @override
  String get zeroOrdersToday => '0 замовлення сьогодні';

  @override
  String get peakHours => 'Час Піка';

  @override
  String get topMerchants => 'Кращі товари';

  @override
  String get noDataYet => 'Немає даних';

  @override
  String get merchantPerformancePlaceholder =>
      'Тут з\'являться дані про результати діяльності компанії Merchant.';

  @override
  String get driverPerformance => 'Продуктивність доставки';

  @override
  String get driverPerformancePlaceholder =>
      'Тут з\'явиться метрика виконання доставки.';

  @override
  String get typeSupermarket => 'Супермаркет';

  @override
  String get typeFruits => 'Фрукти та яйця';

  @override
  String get typeMeat => 'М\'ясо та птиця';

  @override
  String get typeSeafood => 'Морепродукти';

  @override
  String get typeSweets => 'Солодощі';

  @override
  String get typeClothing => 'Одягнена';

  @override
  String get typeShoes => 'Туфлі';

  @override
  String get typeMobile => 'Мобільні';

  @override
  String get typeAppliances => 'Побутова техніка';

  @override
  String get typeCafe => 'Кефі';

  @override
  String get typePetShop => 'Зоомагазин';

  @override
  String get typeFitness => 'Фітнес';

  @override
  String get typeGas => 'Гази';

  @override
  String get typeCarwash => 'Автомобільна мийка';

  @override
  String get typePerfumes => 'Перфуми';

  @override
  String get typeAdvertising => 'Реклама та просування';

  @override
  String get typeSpices => 'Пиріжки';

  @override
  String get typeDairy => 'Дурний';

  @override
  String get typeAccessories => 'Аксесуари для жінок';

  @override
  String get typeButcher => 'Бутчер';

  @override
  String get typeVegetables => 'Овочі та фрукти';

  @override
  String get tosLastUpdated => 'Останнє оновлення: 1 січня 2025';

  @override
  String get tosSection1Title => '1,1 км Приймання термінів';

  @override
  String get tosSection1Body =>
      'За допомогою доступу або використання Delwaqty Ви погоджуєтесь з цими Правилами обслуговування. Якщо ви не погоджуєтесь з цими умовами, будь ласка, не використовуйте наші послуги. Ми залишаємо за собою право змінювати ці умови в будь-який час, і продовжуємо використання сервісу є прийняттям будь-яких змін.';

  @override
  String get tosSection2Title => '2,2 км Опис послуги';

  @override
  String get tosSection2Body =>
      'Delwaqty надає платформу на вимогу, що з’єднує користувачів із місцевими ресторанами, магазинами та постачальниками доставки для доставки їжі, доставки замовлень і послуг доставки. Ми виступаємо посередником між клієнтами та постачальниками послуг і не надаємо послуги доставки безпосередньо.';

  @override
  String get tosSection3Title => '3. У. Облікові записи користувачів';

  @override
  String get tosSection3Body =>
      'Ви повинні створити обліковий запис для використання Delwaqty послуги. Ви несете відповідальність за збереження конфіденційності ваших облікових даних та за всі дії, які відбуваються під вашим обліковим записом. Ви погоджуєтесь надавати точну та повну інформацію при реєстрації та зберігати інформацію про обліковий запис до дати. Ви повинні бути принаймні 18 років, щоб створити обліковий запис.';

  @override
  String get tosSection4Title => '4. Умань Замовлення та платежі';

  @override
  String get tosSection4Body =>
      'Коли ви розміщуєте замовлення через Delwaqty, Ви погоджуєтесь сплатити загальну суму, яка відображається при оформленні замовлення, включаючи ціну товару, плату за доставку, плату за обслуговування та будь-які відповідні податки. Оплата здійснюється готівкою в кур\'єрську доставку. Ціни можуть відрізнятися в залежності від місця розташування, попиту та акційних пропозицій. Повернення коштів здійснюється згідно з політикою повернення коштів.';

  @override
  String get tosSection5Title => '5. Умань Доставка та обслуговування';

  @override
  String get tosSection5Body =>
      'Заявки про доставку та обслуговування надаються незалежними драйверами та торговими марками. Delwaqty полегшує підключення, але не несе відповідальності за якість, безпеку або юридичність послуг, що надаються. Орієнтовна доставка і час прибуття приблизні і не гарантується. Користувачі повинні забезпечити точне пікапування та скидання.';

  @override
  String get tosSection6Title => '6. Жнівень Конфіденційність';

  @override
  String get tosSection6Body =>
      'Ваше використання Delwaqty Наша політика конфіденційності. Використовуючи наші послуги, ви погоджуєтесь на збір та використання вашої особистої інформації, описаної в Політиці конфіденційності. Ми збираємо дані, необхідні для надання та вдосконалення наших послуг, включаючи дані про розташування для надання послуг.';

  @override
  String get tosSection7Title => '7. Навігація Лімітація відповідальності';

  @override
  String get tosSection7Body =>
      'До максимальної кількості, дозволеної законом, Delwaqty не несе відповідальності за будь-які непрямі, випадкові, спеціальні або неточні пошкодження, що виникають або у зв\'язку з використанням наших послуг. Наша загальна відповідальність не повинна перевищувати суму, яку ви платите за конкретну послугу, що дає підставу позову. Ми не несемо відповідальності за затримки, анулювання, або проблеми якості, викликані сторонніми постачальниками.';

  @override
  String get ppLastUpdated => 'Останнє оновлення: 1 січня 2025';

  @override
  String get ppSection1Title => '1,1 км Збір інформації';

  @override
  String get ppSection1Body =>
      'Ми збираємо інформацію, яку ви надаєте безпосередньо, включаючи Ваше ім\'я, адресу електронної пошти, номер телефону, платіжну інформацію та адресу доставки. Ми також збираємо інформацію про пристрій, такі як тип пристрою, операційна система та унікальні ідентифікатори пристроїв. Коли ви використовуєте наші послуги, ми автоматично збираємо дані про розташування та інформацію про використання, такі як історія замовлення та налаштування.';

  @override
  String get ppSection2Title => '2,2 км Як ми використовуємо інформацію';

  @override
  String get ppSection2Body =>
      'Ми використовуємо інформацію для надання, підтримки та вдосконалення наших послуг, технологічних транзакцій, надсилання оновлень замовлень та повідомлень, персоналізації вашого досвіду, виявлення та запобігання шахрайству та спілкування з вами про акції та оновлення. Ми також можемо використовувати сукупні та анонімізовані дані для вдосконалення аналітики та сервісу.';

  @override
  String get ppSection3Title => '3. У. Місцезнаходження даних';

  @override
  String get ppSection3Body =>
      'Delwaqty збирає та використовує дані вашого місцезнаходження для надання послуг з доставки. Ми можемо збирати приблизне розташування у фоновому режимі для оптимізації сервісу. Ви можете керувати доступом до місця розташування через налаштування вашого пристрою, але відключення розташування може обмежити функціональність наших послуг.';

  @override
  String get ppSection4Title => '4. Умань Обмін даними';

  @override
  String get ppSection4Body =>
      'Ми ділимося інформацією з драйверами та торговими компаніями тільки для виконання Ваших замовлень (наприклад, Ваше ім\'я та адреса доставки для доставки). Ми можемо поділитися даними з платіжними процесорами, постачальниками хмарних сервісів та аналітичними послугами. Ми не продаємо Вашу персональну інформацію третім особам для своїх маркетингових цілей.';

  @override
  String get ppSection5Title => '5. Умань Безпека даних';

  @override
  String get ppSection5Body =>
      'Ми впроваджуємо галузеві заходи безпеки для захисту вашої особистої інформації, включаючи шифрування під час передачі та у стані спокою, безпечні сервери та регулярні перевірки безпеки. Ми прагнемо захистити ваші дані, але жоден спосіб електронної передачі або зберігання не є безпечним на 100%, і ми не можемо гарантувати абсолютну безпеку.';

  @override
  String get ppSection6Title => '6. Жнівень Ваше право';

  @override
  String get ppSection6Body =>
      'Ви маєте право на доступ, виправлення або видалення вашої особистої інформації в будь-який час через налаштування програми. Ви також можете запросити копію ваших даних, вимкніть маркетингові комунікації, а також керувати налаштуваннями конфіденційності. Щоб здійснити ці права, зв\'яжіться з нами support@delwaqty.com.';

  @override
  String get ppSection7Title => '7. Навігація Конфіденційність дітей';

  @override
  String get ppSection7Body =>
      'Delwaqty послуги не призначені для фізичних осіб віком від 18 років. Ми не знаємо, щоб зібрати персональну інформацію від дітей. Якщо ми усвідомлюємо, що дитина надала нам персональну інформацію, ми зробимо кроки для видалення такої інформації оперативно.';

  @override
  String get ppSection8Title => '8. Умань Зміни в політиці';

  @override
  String get ppSection8Body =>
      'Ми можемо оновлювати цю Політику конфіденційності з часу відображення змін у наших практиках або правових умовах. Ми повідомимо Вам про зміни будь-яких матеріалів, розміщуючи оновлену політику в додатку та по електронній пошті або натиснути повідомлення. Ваше подальше використання сервісу після зміни є прийняттям оновленої політики.';

  @override
  String get helpSection => 'Питання та відповіді';

  @override
  String get faqQuestion1 => 'Як оформити замовлення?';

  @override
  String get faqAnswer1 =>
      'Просто перегляньте ресторани або магазини біля вас, додайте товари в кошик, підтвердіть свою адресу доставки, і натисніть кнопку Замовлення. Ви сплачуєте готівкою кур\'єром на доставку.';

  @override
  String get faqQuestion2 => 'Як відстежити замовлення?';

  @override
  String get faqAnswer2 =>
      'Після підтвердження замовлення ви можете відслідковувати його в режимі реального часу з вкладки Замовлення. Ви побачите розташування водія, оцінивши час прибуття та оновлення стану на кожному етапі доставки.';

  @override
  String get faqQuestion3 => 'Як стати постачальником послуг?';

  @override
  String get faqAnswer3 =>
      'Натисніть на опцію Постачальника Послуг у додатку та заповніть реєстраційну форму. Вам необхідно надати Ваш ідентифікатор, інформацію про транспортні засоби, а також ліцензію на водіння. Після перевірки ви можете розпочати прийом заявок на доставку.';

  @override
  String get faqQuestion4 => 'Як додати гроші в гаманець?';

  @override
  String get faqAnswer4 =>
      'Перейти до розділу Wallet з меню бічних барів і натисніть кнопку Top Up. Виберіть бажаний спосіб оплати і введіть суму. Ваш баланс буде оновлено миттєво після успішної оплати.';

  @override
  String get faqQuestion5 => 'Як звернутися до служби підтримки?';

  @override
  String get faqAnswer5 =>
      'Ви можете зв\'язатися з нашою службою підтримки, написавши на support@delwaqty.com, або через розділ «Зв\'яжіться з нами» у застосунку. Наша команда доступна цілодобово, щоб допомогти вам з будь-якими проблемами або питаннями.';

  @override
  String get faqQuestion6 => 'Як звітувати проблему?';

  @override
  String get faqAnswer6 =>
      'Перейдіть до історії замовлення, оберіть відповідне замовлення, і натисніть кнопку Звіт Проблем. Оберіть категорію питання, додайте опис, і наша команда швидко рецензує та відреагує.';

  @override
  String get unknown => 'Невідомо';

  @override
  String get sms => 'SMS';

  @override
  String get dispatching => 'Розпорядження';

  @override
  String get delivering => 'Розсилка';

  @override
  String get kmUnit => 'км';

  @override
  String get kgUnit => 'кг/м';

  @override
  String get mockOrderConfirmed => 'Замовити Підтверджений';

  @override
  String get mockOrderConfirmedBody =>
      'Ваше замовлення від Al Baik було підтверджено та підготовлено.';

  @override
  String get mockDeliveryOnWay => 'Доставка по дорозі';

  @override
  String get mockDeliveryOnWayBody =>
      'Ваше замовлення від Panda Grocery на шляху. ETA: 15 хв.';

  @override
  String get mockNewOffer => 'Нова пропозиція доступна';

  @override
  String get mockNewOfferBody =>
      'Отримайте 20% від вашого наступного замовлення від вибраних ресторанів!';

  @override
  String get mockServiceReminder => 'Нагадування про послугу';

  @override
  String get mockServiceReminderBody =>
      'Зареєструйтеся на прийом змінного струму до 10 ранку.';

  @override
  String get mockWelcomeTitle => 'Привітання Delwaqty';

  @override
  String get mockWelcomeBody =>
      'Вивчайте ресторани, магазини та послуги в одному додатку.';

  @override
  String get driver => 'Водій';

  @override
  String get merchant => 'Продавець';

  @override
  String get merchantStaff => 'Персонал магазину';

  @override
  String get owner => 'Власники';

  @override
  String get rolePortals => 'Рольові портали';

  @override
  String get adminPanel => 'Панель адміністратора';

  @override
  String get restaurant => 'Ресторан';

  @override
  String get market => 'Ринок';

  @override
  String get onboarding => 'Навіси';

  @override
  String get splash => 'Екран запуску';

  @override
  String get auth => 'Авторизація';

  @override
  String get roleOwner => 'Власники';

  @override
  String get roleAdmin => 'Адмін';

  @override
  String get typeRestaurant => 'Ресторан';

  @override
  String get typeGrocery => 'Продукти';

  @override
  String get typeFlowers => 'Квіти';

  @override
  String get typeBakery => 'Хлібобулочний';

  @override
  String get typeElectronics => 'Електроніка';

  @override
  String get typeFurniture => 'М\'які меблі';

  @override
  String get typeMarket => 'Ринок';

  @override
  String get typeFashion => 'Мода';

  @override
  String get typeHome => 'Дім';

  @override
  String get typeOther => 'Інша';

  @override
  String get passwordUpdated => 'Пароль оновлений успішно';

  @override
  String get changePasswordDescription => 'Оновити пароль облікового запису';

  @override
  String get newPassword => 'Новий пароль';

  @override
  String get updatePassword => 'Оновлення пароля';

  @override
  String get enableTwoFactor => 'Увімкнути двофакторну аутентифікацію';

  @override
  String get twoFactorDescription =>
      'Додайте додатковий шар безпеки на свій обліковий запис';

  @override
  String get twoFactorEnabled => 'Двофакторна автентитація включена';

  @override
  String get twoFactorDisabled => 'Двофакторна автентифікації вимкнено';

  @override
  String get backupCodes => 'Коди резервного копіювання';

  @override
  String get backupCodesInfo =>
      'Генерувати резервні копії коду для відновлення облікового запису';

  @override
  String get authenticatorApp => 'Додаток для аутентифікатора';

  @override
  String get authenticatorSetup => 'Налаштуйте додаток автентифікатора';

  @override
  String get currentTime => 'Зараз';

  @override
  String get currentSession => 'Поточний час';

  @override
  String get exportMyData => 'Експорт даних';

  @override
  String get exportDataDescription =>
      'Завантажити копію ваших персональних даних';

  @override
  String get exportRequestSubmitted => 'Запит на експорт даних подано';

  @override
  String get deleteAccount => 'Видалити обліковий запис';

  @override
  String get deleteAccountDescription =>
      'Постійне видалення облікового запису та даних';

  @override
  String get deleteAccountConfirm =>
      'Цю дію не можна скасувати. Усі ваші дані буде видалено назавжди.';

  @override
  String get accountDeleted => 'Постійно видалено';

  @override
  String get dataSharing => 'Обмін даними';

  @override
  String get dataSharingDescription => 'Контроль якості ваших даних';

  @override
  String get dataSharingInfo =>
      'Ваші дані поділяться з торговими марками, як це потрібно';

  @override
  String get shareWithDriver => 'Поділитися з водієм';

  @override
  String get shareWithDriverDescription =>
      'Дозволити водіям бачити місце розташування під час поїздок';

  @override
  String get shareWithMerchant => 'Поділитися з Merchant';

  @override
  String get shareWithMerchantDescription =>
      'Дозвольте торговцям бачити Ваше місце для доставки';

  @override
  String get backgroundLocation => 'Розташування фону';

  @override
  String get backgroundLocationDescription =>
      'Дозволити доступ до місця розташування при додатку в фоновому режимі';

  @override
  String get backgroundLocationEnabled =>
      'Доступне розташування підземелля для кращого сервісу';

  @override
  String get locationPrivacyNote =>
      'Ваші дані про місцезнаходження зашифровані і використовуються тільки для надання послуг з доставки та їзди.';

  @override
  String get deliveryUpdates => 'Оновлення доставки';

  @override
  String get deliveryUpdatesDescription =>
      'Отримуйте сповіщення про зміни стану доставки';

  @override
  String get chatMessages => 'Чат повідомлення';

  @override
  String get chatMessagesDescription =>
      'Отримуйте сповіщення при отриманні повідомлення';

  @override
  String get promotions => 'Акції';

  @override
  String get promotionsDescription => 'Отримуйте акційні пропозиції та знижки';

  @override
  String get securityAlerts => 'Охорони безпеки';

  @override
  String get securityAlertsDescription =>
      'Отримай інформацію про підозрілу активність';

  @override
  String get somethingWentWrong =>
      'Хтось пішов неправильно. Будь ласка, спробуйте ще раз.';

  @override
  String get locationPermissionRequired => 'Дозвіл на локацію обов\'язково';

  @override
  String get securityCenter => 'Центр безпеки';

  @override
  String get trustedDevices => 'Довірені пристрої';

  @override
  String get mainSection => 'Головний розділ';

  @override
  String get servicesSection => 'Послуги';

  @override
  String get servicesDirectorySubtitle => 'Послуги, які спрощують ваш день';

  @override
  String get servicesDirectorySearchHint => 'Знайдіть послугу...';

  @override
  String get servicesOpenNow => 'Зараз відчинено';

  @override
  String get servicesClosedNow => 'Зачинено';

  @override
  String get servicesDirections => 'Маршрут';

  @override
  String get servicesCall => 'Зателефонувати';

  @override
  String servicesCallWithNumber(String number) {
    return 'Зателефонувати · $number';
  }

  @override
  String get servicesPharmacyPhoneNote =>
      'Ціни та замовлення узгоджуються з аптекою телефоном';

  @override
  String get servicesMapNote =>
      'Карта є лише на картці аптеки. Усе інше — мітка й адреса, так легше слабкому телефону.';

  @override
  String get allServices => 'Всі послуги';

  @override
  String get providerServices => 'Послуги, які ви надаєте';

  @override
  String get providerServicesHint =>
      'Виберіть один або більше — ваші послуги будуть показані клієнтам';

  @override
  String get bookingServices => 'Послуги бронювання';

  @override
  String get supportSection => 'Підтримка';

  @override
  String get complaints => 'Скарги';

  @override
  String get complaintsManagement => 'Управління скаргами';

  @override
  String get noComplaints => 'Немає скарг';

  @override
  String get noComplaintsDescription =>
      'Скарги з\'являться тут, як тільки подаються.';

  @override
  String get submitComplaint => 'Подати Скаргу';

  @override
  String get myComplaints => 'Мій Скарги';

  @override
  String get suggestions => 'Сугести';

  @override
  String get suggestionsProfileSubtitle =>
      'Поділіться ідеями для поліпшення платформи';

  @override
  String get newSuggestion => 'Нові надходження';

  @override
  String get mySuggestions => 'Мій Суггести';

  @override
  String get noSuggestions => 'Немає пропозицій';

  @override
  String get noSuggestionsDescription =>
      'Ваші пропозиції з’являться тут, як тільки відправлені.';

  @override
  String get suggestionSubject => 'Тематика';

  @override
  String get suggestionDescription => 'Напишіть свою пропозицію';

  @override
  String get suggestionCategory => 'Категорія';

  @override
  String get suggestionCategoryGeneral => 'Загальне';

  @override
  String get suggestionCategoryApp => 'Додаток';

  @override
  String get suggestionCategoryFeature => 'Нова характеристика';

  @override
  String get suggestionCategoryPayment => 'Оплата';

  @override
  String get suggestionCategoryOther => 'Інша';

  @override
  String get suggestionSubmit => 'Відправити';

  @override
  String get suggestionSent => 'Ваше ім\'я досягло нас, спасибі';

  @override
  String get suggestionStatusPending => 'Нові';

  @override
  String get suggestionStatusReviewing => 'На розгляді';

  @override
  String get suggestionStatusAccepted => 'Прийнято';

  @override
  String get suggestionStatusRejected => 'Відхилено';

  @override
  String get suggestionStatusImplemented => 'Реалізовано';

  @override
  String get suggestionResolutionNote => 'Рішення замітки';

  @override
  String get suggestionFromApp => 'Від програми';

  @override
  String get suggestionAppCustomer => 'Клієнт';

  @override
  String get suggestionAppDriver => 'Кур\'єр';

  @override
  String get suggestionAppProvider => 'Продавець';

  @override
  String get suggestionAppAdmin => 'Адмін';

  @override
  String get suggestionLinkedUrl =>
      'Зв\'язане питання або завдання (посилання на посилання)';

  @override
  String get suggestionOpenLink => 'Відкрити посилання';

  @override
  String get suggestionLinkInvalid =>
      'Введіть дійсний посилання на HTTPS або залиште його порожнім';

  @override
  String get suggestionLinkTooLong =>
      'Посилання повинні бути 500 символів або менше';

  @override
  String get suggestionSaveUnconfirmed =>
      'Чи не підтвердити збереження - це може вийти через. Перевірити список і спробувати знову.';

  @override
  String get adminSuggestionsTitle => 'Закупи хостинг »';

  @override
  String get complaintType => 'Тип Скарги';

  @override
  String get complaintSubmitted => 'Скарга подана успішно';

  @override
  String get subject => 'Тематика';

  @override
  String get priority => 'Пріоритетність';

  @override
  String get addAdminNote => 'Додати запис адміністратора';

  @override
  String get addNote => 'Додати ноту';

  @override
  String get escalationQueueTitle => 'Ескортизація кіїв';

  @override
  String get escalationPending => 'Немає ескалації, що закінчуються';

  @override
  String get noEscalationsDescription =>
      'З\'являться ескорти, які з\'являються після піднятіння.';

  @override
  String get tamperAlertsTitle => 'Тампер алертів';

  @override
  String get clientPricedSection => 'Лінії Cashier-priced (ост 30 днів)';

  @override
  String get noTamperSignals => 'Ні сигнали тампера за останні 30 днів';

  @override
  String clientPricedRatioLabel(Object lines, Object pct, Object total) {
    return '$lines з $total рядків оцінено касиром ($pct%)';
  }

  @override
  String get bookingQuotePending => 'Ціна, що цитується на завершенні';

  @override
  String get finalPriceLabel => 'Базова ціна';

  @override
  String get finalPriceRequired =>
      'Введіть кінцеву ціну, щоб завершити цю броню';

  @override
  String get bookingErrInvalidTransition =>
      'Ця зміна стану не допускається для цього бронювання';

  @override
  String get bookingErrInvalidPrice => 'Введіть дійсну ціну більше нуля';

  @override
  String get bookingErrNotYours => 'Бронювання не призначене для вас';

  @override
  String get bookingErrTerminal => 'Закупи хостинг »';

  @override
  String get myBookings => 'Моя книга';

  @override
  String get noBookingsYet => 'Немає бронювання';

  @override
  String get escalationEscalate => 'Ескалювати';

  @override
  String get escalationReason => 'Причини виникнення ескорту';

  @override
  String get escalationReasonHint =>
      'Потрібні. Скарга, чому ця скарга повинна бути ескалована.';

  @override
  String get escalationRequired => 'Причина необхідно ескалувати';

  @override
  String get escalationFailed => 'Ескорт не вдалося';

  @override
  String get escalationEscalatedSuccess => 'Скарга ескалована';

  @override
  String get escalationAssignedTo => 'Присвоюється';

  @override
  String get escalationUnassigned => 'Непристойна';

  @override
  String get escalationScoped => 'Обласна';

  @override
  String get escalationGlobal => 'Глобальна';

  @override
  String get escalationOwnerQueue => 'черга власника';

  @override
  String get sanctions => 'Санкції';

  @override
  String get sanctionsManagement => 'Управління санкціями';

  @override
  String get generalPenalties => 'Загальні Penalties';

  @override
  String get generalPenaltiesSubtitle =>
      'Штрафи нанесені на всю платформу. Тільки обліковий запис власника може змінити їх.';

  @override
  String get cancelSuspensionPenalty => 'Повторне скасування штрафу';

  @override
  String get cancelSuspensionPenaltyDescription =>
      'Підтверджує обліковий запис клієнта після третього ануляції в цьому ж місяці (податок: 2).';

  @override
  String get refusalSuspensionPenalty => 'Повторна відмова від доставки штрафу';

  @override
  String get refusalSuspensionPenaltyDescription =>
      'Прихильники облікового запису клієнта після відмови від третьої доставки в той же місяць (повернення: 2 попередження).';

  @override
  String get editPenalty => 'Редагувати штраф';

  @override
  String get suspensionDaysLabel => 'Термін придатності (день)';

  @override
  String get penaltyChangeReasonHint => 'Причина зміни (за бажанням)';

  @override
  String get penaltyUpdated => 'Penalty оновлений';

  @override
  String get ownerOnlyPenalties =>
      'Загальний перелік штрафних санкцій доступний тільки на рахунок власника.';

  @override
  String get invalidSuspensionDays =>
      'Тривалість повинна бути між 1 і 365 днів';

  @override
  String get noSanctions => 'Ніяких санкцій';

  @override
  String get noSanctionsDescription => 'Видається санкція після виписки.';

  @override
  String get activeOnly => 'Активні тільки';

  @override
  String get fineAmount => 'Швидке кріплення';

  @override
  String get inactive => 'Неактивний';

  @override
  String get notes => 'Нотатки';

  @override
  String get noActiveDrivers => 'Не активні драйвери';

  @override
  String get noActiveDriversDescription =>
      'Не драйвери з останніми оновленнями розташування.';

  @override
  String get mapView => 'Карта Переглянути';

  @override
  String get mapApiKeyRequired => 'Карта API ключ обов\'язковий';

  @override
  String get activeDriversList => 'Активні драйвери';

  @override
  String get supportChat => 'Підтримка чату';

  @override
  String get noChatRooms => 'Ні чати';

  @override
  String get noChatRoomsDescription => 'Немає підтримки чат-кімнати доступні.';

  @override
  String get chatRoom => 'Номер для чату';

  @override
  String get participants => 'Учасники';

  @override
  String get noMessages => 'Немає повідомлень';

  @override
  String get typeMessage => 'Введіть повідомлення…';

  @override
  String get closeChat => 'Крупний чат';

  @override
  String get closeChatConfirm =>
      'Ви впевнені, що ви хочете закрити цей чат? Історія розмови буде видалена після 7 днів.';

  @override
  String get closeChatConfirmTitle => 'Закрити чат';

  @override
  String get chatClosed => 'Цей чат був закритий командою підтримки.';

  @override
  String get chatClosedLabel => 'Закрито';

  @override
  String get sendingMedia => 'Відправлення медіа...';

  @override
  String get sendImage => 'Надіслати зображення';

  @override
  String get sendVideo => 'Відправити відео';

  @override
  String get sendVoiceMessage => 'Відправити голосове повідомлення';

  @override
  String get voiceRecording => 'Запис… відпустіть, щоб надіслати';

  @override
  String get attachment => 'Пристрої';

  @override
  String get voiceMessage => 'Голосове повідомлення';

  @override
  String welcomeCustomerMessage(Object name) {
    return 'Привітання Delwaqty підтримка! Я $name від команди підтримки і я допоможе вам у вирішенні вашого питання.';
  }

  @override
  String get welcomeSection => 'Відділ підтримки';

  @override
  String get tapToPlay => 'Натисніть, щоб грати';

  @override
  String get tapToRecord => 'Утримуйте для запису';

  @override
  String get releaseToCancel => 'Реліз для скасування';

  @override
  String get voiceCallRequest => 'Запит на голосовий дзвінок';

  @override
  String get callAccepted => 'Заявка на прийом';

  @override
  String get callDeclined => 'Занепади';

  @override
  String get acceptCall => 'Прийняти';

  @override
  String get declineCall => 'Декілька';

  @override
  String get endCall => 'Зворотній дзвінок';

  @override
  String get callingLabel => 'Дзвінки...';

  @override
  String get callInProgress => 'Дзвоните до прогресу';

  @override
  String get callDeclinedLabel => 'Занепади';

  @override
  String get callEndedLabel => 'Повторний дзвінок';

  @override
  String get deleteChat => 'Видалити чат';

  @override
  String get deleteChatRefused =>
      'Цей чат не можна видалити: чати замовлень зберігаються 30 днів після закриття, а видалення доступне власнику або адміністратору в його регіоні. Використайте закриття.';

  @override
  String get deleteChatConfirmTitle => 'Видалити чат?';

  @override
  String get deleteChatConfirm =>
      'Цей чат і всі його повідомлення будуть остаточно видалені.';

  @override
  String get someoneIsTyping => 'Друкує…';

  @override
  String get chatSystemOwner => 'Власник системи';

  @override
  String get chatToday => 'Сьогодні';

  @override
  String get chatYesterday => 'Учора';

  @override
  String get chatSearchInChat => 'Пошук в чаті';

  @override
  String get chatMuteNotifications => 'Повідомлення про повідомлення';

  @override
  String get chatUnmuteNotifications => 'Немитні повідомлення оповіщення';

  @override
  String get chatSwipeToCancel => 'Свічка зліва для скасування';

  @override
  String get chatSwipeToCancelRtl => 'Право на скасування';

  @override
  String get chatNoSearchResults =>
      'Немає повідомлень, які відповідають вашому пошуку';

  @override
  String get chatMuted => 'Мульті';

  @override
  String get chatMuteScope =>
      'Сповіщення про навігацію повідомлень в додатку тільки';

  @override
  String get emoji => 'Емоджи';

  @override
  String get openImage => 'Відкрити зображення';

  @override
  String get downloadImage => 'Завантажити';

  @override
  String get imageDownloaded => 'Збережено в';

  @override
  String get tapToStop => 'Натисніть, щоб зупинитися';

  @override
  String get customerLabel => 'Клієнт';

  @override
  String get chatPermissions => 'Профілактика чату';

  @override
  String get chatPermissionsAdminSubtitle =>
      'Голос та медіа для всіх користувачів';

  @override
  String get chatGlobalPermissions =>
      'Особливості глобального чату (для всіх користувачів)';

  @override
  String get chatGlobalPermissionsHint =>
      'Коли функція вимкнена, її кнопка зникає з кожного чату підтримки.';

  @override
  String get chatVoiceEnabled => 'Голосові повідомлення';

  @override
  String get chatVoiceEnabledHint =>
      'Дозволяє надсилати голосові записи в чаті.';

  @override
  String get chatMediaEnabled => 'Фотографії & відео';

  @override
  String get chatMediaEnabledHint =>
      'Дозволяє надсилати зображення та відео в чаті.';

  @override
  String get chatSaved => 'Збережено';

  @override
  String get complaintNo => 'Скарга No.';

  @override
  String get startChat => 'Почати чат';

  @override
  String get newChat => 'Новий чат';

  @override
  String get selectRecipient => 'Виберіть учасника для чату';

  @override
  String get noMembersFound => 'Учасників не знайдено';

  @override
  String get chatOriginCustomer => 'Від замовника';

  @override
  String get chatOriginDriver => 'З доставкою';

  @override
  String get chatOriginAdmin => 'Від управління';

  @override
  String get chatOriginProvider => 'Мерчант (послуги)';

  @override
  String get originTag => 'Відкрито';

  @override
  String get noSupportRooms => 'Немає підтримки чатів';

  @override
  String get startSupportChatDescription =>
      'Почати розмову з командою підтримки.';

  @override
  String get editProfile => 'Редагувати профіль';

  @override
  String get username => 'Ім\'я користувача';

  @override
  String get usernameInvalid =>
      'Ім\'я користувача повинно бути 3-30 англійських літер, цифр або андерсонів, не тільки цифр';

  @override
  String get usernameTaken =>
      'Цей ім\'я користувача приймається. Спробуйте ще один.';

  @override
  String get changePhoto => 'Змінити фото';

  @override
  String get chooseFromGallery => 'Виберіть з галереї';

  @override
  String get takePhoto => 'Фотозвіт';

  @override
  String get pushNotificationsTitle => 'Пуш сповіщення';

  @override
  String get connectedDevices => 'Підключені пристрої';

  @override
  String get notificationTitle => 'Назва поштового повідомлення';

  @override
  String get notificationBody => 'Повідомлення';

  @override
  String get targetTopic => 'Цільова тема';

  @override
  String get sendPushGuide =>
      'Налаштуйте своє повідомлення, після чого відправте його з Консольу Firebase або з командним командуванням.';

  @override
  String get copyCommand => 'Копіювати команду FCM';

  @override
  String get copiedToClipboard => 'Команда копіюється до буфера обміну';

  @override
  String get sendNotification => 'Відправити повідомлення';

  @override
  String get audience => 'Цільова аудиторія';

  @override
  String get audienceAll => 'Всі Користувачі';

  @override
  String get audienceCustomer => 'Клієнти';

  @override
  String get audienceDriver => 'Кур\'єри';

  @override
  String get audienceMerchant => 'Продавці';

  @override
  String get audienceAdmin => 'Адміністратори';

  @override
  String get notificationType => 'Тип повідомлення';

  @override
  String get typeInfo => 'Інфо';

  @override
  String get typeWarning => 'Попередження';

  @override
  String get typeSuccess => 'Успіх';

  @override
  String get typeReminder => 'Реміндер';

  @override
  String get deepLink => 'Глибоке посилання (необов\'язково)';

  @override
  String sentToDevices(int count) {
    return 'Вступ до $count Пристрої';
  }

  @override
  String get sendFailed => 'Не вдалося надіслати сповіщення';

  @override
  String get loadDevicesFailed =>
      'Заборонені на завантаження підключених пристроїв';

  @override
  String get broadcastNote =>
      'Миттєві повідомлення в додатку, доставлені в режимі реального часу для підключених пристроїв через Supabase Realtime';

  @override
  String get devicesOnline => 'Онлайн';

  @override
  String get devicesOffline => 'Оффлайн';

  @override
  String get devicesReceived => 'Пристрої, отримані';

  @override
  String get deleteAllNotifications => 'Видалити всі';

  @override
  String get deleteAllNotificationsConfirm => 'Видаліть всі повідомлення?';

  @override
  String get deleteNotification => 'Видалити повідомлення';

  @override
  String get chat => 'Чат';

  @override
  String get messagesTooltip => 'Повідомлення';

  @override
  String get opTitle => 'Плати';

  @override
  String get opOrderTotal => 'Замовити загальний';

  @override
  String get opDeposit => 'Заявка на депозит';

  @override
  String get opDepositNone => 'Немає депозиту, що запитується';

  @override
  String get opPaid => 'Оплачено';

  @override
  String get opPendingConfirm => 'Очікується підтвердження';

  @override
  String get opRemaining => 'Залишилося';

  @override
  String get opPayDeposit => 'Оплатити депозит';

  @override
  String get opPayRemaining => 'Оплатити';

  @override
  String get opAmountSent => 'Сума відправлена';

  @override
  String get opSendTo => 'Відправити гроші';

  @override
  String get opNoMerchantAccount =>
      'Покупець ще не додано реквізити платежу. Повідомте їх з підтримки або чату замовлення.';

  @override
  String get opSubmit => 'Я послав';

  @override
  String get opSubmitted => 'Сент. Про це засвідчить купець.';

  @override
  String get opStatusPending => 'Офіціантка для торговця';

  @override
  String get opStatusConfirmed => 'Підтверджений';

  @override
  String get opStatusRejected => 'Відхилено';

  @override
  String get opSetDeposit => 'Заявка на депозит';

  @override
  String get opPercent => 'Доценти';

  @override
  String get opFixedAmount => 'Фіксована сума';

  @override
  String get opDepositSaved => 'Депозит збережений';

  @override
  String get opConfirmReceived => 'Підтвердження отримано';

  @override
  String get opReject => 'Відхилити';

  @override
  String get opRejectReason => 'Причини (необов\'язково)';

  @override
  String get opViewProof => 'Перегляд доказів';

  @override
  String get opMyAccounts => 'Де клієнти оплачують Вам';

  @override
  String get opAddAccount => 'Додавання реквізитів платежу';

  @override
  String get opNoAccounts =>
      'Поки немає реквізитів платежу. Додайте номер InstaPay або Vodafone Cash, щоб клієнти знали, куди надсилати завдаток.';

  @override
  String get opPaymentsButton => 'Плати';

  @override
  String get opAccountSaved => 'Збережено';

  @override
  String get opNoPayments => 'Ніяких платежів';

  @override
  String get topupNoReceiver =>
      'Платіжні реквізити для цього способу ще не додано. Будь ласка, оберіть інший метод або спробуйте знову пізніше.';

  @override
  String get topupSendToTitle => 'Відправити гроші';

  @override
  String get shareMerchant => 'Поділитися';

  @override
  String get deliveryFeeLabel => 'Вартість доставки';

  @override
  String get minimumOrderLabel => 'Мінімальне замовлення';

  @override
  String get estimatedDelivery => 'Орієнтовна доставка';

  @override
  String get knowMore => 'Дізнатися більше';

  @override
  String get callNow => 'Зателефонувати зараз';

  @override
  String get getDirections => 'Отримати напрями';

  @override
  String get similarMerchants => 'Схожі товари';

  @override
  String get noSimilarMerchants => 'Немає подібних продавців знайдено';

  @override
  String get businessInfo => 'Інформація для бізнесу';

  @override
  String get reviewPlaceholder => 'Поділіться своїм досвідом';

  @override
  String searchInMerchant(Object name) {
    return 'Пошук по сайту $name...';
  }

  @override
  String showingNProducts(Object count) {
    return 'Навігація $count Письма';
  }

  @override
  String get noResultsInMerchant => 'Немає результатів';

  @override
  String discountPercent(Object percent) {
    return '$percent% знижки';
  }

  @override
  String get platformCredit => 'Delwaqty Подарунок';

  @override
  String platformCreditAutoApplied(Object amount) {
    return 'У вас є Delwaqty подарунок $amount ЕГП. Вимкнено автоматично з цього замовлення.';
  }

  @override
  String get mostOrdered => 'Найчастіше замовляють';

  @override
  String get addedToCart => 'Додано до кошика';

  @override
  String get options => 'Варіанти';

  @override
  String get calories => 'Калорії';

  @override
  String get ingredients => 'Інгредієнт';

  @override
  String get preparationTime => 'Час підготовки';

  @override
  String get warnings => 'Повідомлень';

  @override
  String get weight => 'Вага';

  @override
  String get expiryDate => 'Термін придатності';

  @override
  String get storageInstructions => 'Інструкція по зберіганню';

  @override
  String get allergens => 'Алергени';

  @override
  String get serviceDuration => 'Тривалість послуги';

  @override
  String get whatsIncluded => 'Що входить до складу';

  @override
  String get biometricReason =>
      'Ауттентифікат з відбитком пальців для продовження';

  @override
  String get biometricFailed =>
      'Біометрична автентиція не вдалося. Будь ласка, спробуйте ще раз.';

  @override
  String get biometricNotAvailable =>
      'Біометрична автентитація не доступна на цьому пристрої';

  @override
  String get biometricLogin => 'Ввійти з відбитком пальців';

  @override
  String get biometricLoginDescription =>
      'Використовуйте відбитки пальців для швидкого входу';

  @override
  String get fingerprintLogin => 'Ввійти з відбитком пальців';

  @override
  String get fingerprintLoginDescription =>
      'Використовуйте відбитки пальців для швидкого входу';

  @override
  String get enableFingerprint => 'Увімкнути Логін відбитків пальців';

  @override
  String get fingerprintEnabled => 'Ввімкнути логін відбитків пальців';

  @override
  String get fingerprintDisabled => 'Логін відбитків пальців вимкнено';

  @override
  String get enterPasswordForFingerprint =>
      'Введіть пароль для того, щоб увімкнути пароль';

  @override
  String get enterEmailForFingerprint =>
      'Введіть вашу електронну пошту, перш за все, щоб використовувати логін відбитків пальців';

  @override
  String get noBiometricAccountSaved =>
      'Жоден збережений обліковий запис не має увімкненого входу за відбитком пальця. Увійдіть і увімкніть його в налаштуваннях.';

  @override
  String get biometricNotEnrolled =>
      'Немає відбитків пальців, що зараховуються на цей пристрій. Додайте один у налаштуваннях пристрою, щоб використовувати логін відбитків пальців.';

  @override
  String get enableBiometricPromptTitle => 'Увімкнути логін відбитків пальців?';

  @override
  String get enableBiometricPromptMessage =>
      'Ви хочете увімкнути логін відбитків пальців на наступний раз?';

  @override
  String get enableBiometricConfirm => 'Увімкнути';

  @override
  String get enableBiometricLater => 'Не зараз';

  @override
  String get biometricEnableFailed =>
      'Не дозволяйте логін відбитків пальців. Будь ласка, спробуйте ще раз.';

  @override
  String get biometricStaleCredentials =>
      'Вхід за біометрією не вдався. Збережений вхід було скинуто для безпеки. Увійдіть за електронною поштою та паролем.';

  @override
  String get saveAccount => 'Зберегти обліковий запис';

  @override
  String get savedAccounts => 'Ощадні рахунки';

  @override
  String get savedAccountsHint =>
      'Записати збережений обліковий запис, щоб зареєструватися швидко';

  @override
  String get removeAccount => 'Видалити обліковий запис';

  @override
  String removeSavedAccountConfirm(Object email) {
    return 'Видалити $email? Вхід за відбитком пальця для цього облікового запису також буде вимкнено.';
  }

  @override
  String get accountSaved => 'Збережений рахунок';

  @override
  String get accountRemoved => 'Зняття облікового запису';

  @override
  String get selectAccountType => 'Оберіть тип облікового запису';

  @override
  String get accountTypeDescription =>
      'Виберіть, як ви будете використовувати Delwaqty';

  @override
  String get userTypeCustomer => 'Клієнт';

  @override
  String get userTypeCustomerDesc => 'Замовити їжу зараз';

  @override
  String get userTypeMerchant => 'Продавець';

  @override
  String get userTypeMerchantDesc => 'Продати товари з Delwaqty';

  @override
  String get userTypeDriver => 'Драйвер для доставки';

  @override
  String get userTypeDriverDesc =>
      'Заробляйте замовлення та заробляйте замовлення Delwaqty';

  @override
  String get userTypeProvider => 'Продавець';

  @override
  String get userTypeProviderDesc => 'Запропонуйте свої послуги професійно';

  @override
  String get uploadIdCard => 'Завантажити Національний ідентифікатор';

  @override
  String get uploadIdCardHint => 'Яскраві фото Вашої національної ID';

  @override
  String get uploadTradeLicense => 'Завантаження ліцензії';

  @override
  String get uploadTradeLicenseHint => 'Яскраві фото вашої торгової ліцензії';

  @override
  String get uploadDrivingLicenseHint => 'Яскраві фото ліцензії на водіння';

  @override
  String get uploadProfilePhoto => 'Завантажити персональне фото';

  @override
  String get uploadProfilePhotoHint => 'Недавні персональні фото';

  @override
  String get camera => 'Камери';

  @override
  String get documentsRequired =>
      'Ідентифікатор та персональне фото необхідно для даного типу облікового запису';

  @override
  String get verificationPendingTitle => 'Обліковий запис Під огляд';

  @override
  String get verificationPendingMessage =>
      'Ваш обліковий запис знаходиться під рецензією адміністратора, будь ласка, почекайте.';

  @override
  String get verificationApproved => 'Затверджено';

  @override
  String get verificationRejected => 'Відхилено';

  @override
  String get adminVerifications => 'Перевірки';

  @override
  String get verificationRequests => 'Перевірка запитів';

  @override
  String get approve => 'Затвердити';

  @override
  String get noVerificationRequests =>
      'Відсутність запитань про закінчення перевірки';

  @override
  String get viewDocument => 'Переглянути документ';

  @override
  String get confirmApproveVerification =>
      'Затвердження цього запиту перевірки?';

  @override
  String get confirmRejectVerification => 'Відхилити запит на перевірку?';

  @override
  String get approvalSuccessful => 'Затвердження облікового запису';

  @override
  String get rejectionSuccessful => 'Рахунок відхилений';

  @override
  String get verificationDecisionFailed =>
      'Хтось пішов неправильно. Будь ласка, спробуйте ще раз.';

  @override
  String get idCard => 'Національне посвідчення';

  @override
  String get emailConfirmationTitle => 'Перевірити електронну пошту';

  @override
  String get emailVerifiedTitle => 'Ваш e-mail підтверджено';

  @override
  String get emailVerifiedBody =>
      'Дякуємо! Ваша електронна пошта була успішно підтверджена, і ваш обліковий запис тепер активується. Ви можете зареєструватися і насолоджуватися всім Delwaqty послуги.';

  @override
  String get emailVerifiedOk => 'Продовжити';

  @override
  String get emailNotConfirmed =>
      'Ваша електронна пошта не підтвердилася. Перевірити папку і натиснути посилання активації, яку ми відправили. Потрібно це знову?';

  @override
  String get resendActivationEmail => 'Скинути активацію електронної пошти';

  @override
  String get documentsSectionTitle => 'Завершіть перевірку';

  @override
  String get documentsSectionMessage =>
      'Завантажуйте свої документи, щоб подати свій обліковий запис для перегляду.';

  @override
  String get submitDocuments => 'Надіслати документи';

  @override
  String get documentsUploaded => 'Документи, що завантажуються успішно';

  @override
  String get documentsUploadFailed =>
      'Не вдалося завантажити документи. Будь ласка, спробуйте ще раз.';

  @override
  String get selectRegion => 'Виберіть регіон';

  @override
  String get regionSearchHint => 'Пошук губернаторів, центрів, сіл';

  @override
  String get regions => 'Регіони';

  @override
  String get regionSaved => 'Регіон збережений';

  @override
  String get regionSelectionFailed => 'Чи не вдалося зберегти регіон';

  @override
  String get regionUnavailable => 'Ця зона не доступна. Підібрати ще одну.';

  @override
  String get selectPlace => 'Виберіть це місце';

  @override
  String get allOfEgypt => 'Всі Єгипет';

  @override
  String get storefrontLocationRequired =>
      'Встановіть розташування магазину на карті спочатку, потім збережіть.';

  @override
  String get storefrontNoLocationBody =>
      'Клієнти, які знаходяться поруч, ви не можете знайти свій магазин. Встановити своє місце на карті з сторінки Storefront.';

  @override
  String get storefrontNoLocationTitle =>
      'У Вашому магазині немає місця розташування';

  @override
  String get subRegionsEmpty => 'Немає підрегіонів на цьому місці';

  @override
  String get regionDistrict => 'Район Котор';

  @override
  String get regionCity => 'Місто';

  @override
  String get regionNewCity => 'Нове місто';

  @override
  String get regionArea => 'Населений пункт';

  @override
  String get notificationToday => 'Сьогодні';

  @override
  String get notificationYesterday => 'Учора';

  @override
  String get notificationOlder => 'Старші';

  @override
  String get notificationPriorityHigh => 'Висока якість';

  @override
  String get loadMore => 'Завантажити ще';

  @override
  String get campaignTitle => 'Посада';

  @override
  String get campaignNotFound => 'Кампанію не знайдено';

  @override
  String get campaignStatus => 'Статус';

  @override
  String get campaignType => 'Типи';

  @override
  String get campaignDates => 'Дати';

  @override
  String get campaignDescription => 'Опис';

  @override
  String get adminCommandCenter => 'Командний центр';

  @override
  String get adminMembers => 'Члени';

  @override
  String get adminUsersPage => 'Користувачі';

  @override
  String get adminMerchants => 'Продавці';

  @override
  String get adminDrivers => 'Кур\'єри';

  @override
  String get permOrdersView => 'Переглянути замовлення';

  @override
  String get permOrdersManage => 'Управління замовленнями';

  @override
  String get adminOrdersPage => 'Замовлення';

  @override
  String get adminDeliveries => 'Делівери';

  @override
  String get adminEscalations => 'Ескалації';

  @override
  String get adminFinancialCenter => 'Фінансовий центр';

  @override
  String get adminTransactionLedger => 'Трансакція Ledger';

  @override
  String get adminWalletIntelligence => 'Розвідка на гаманці';

  @override
  String get adminServicePerformance => 'Продуктивність';

  @override
  String get adminServices => 'Послуги';

  @override
  String get adminServiceCompletion => 'КОМПЛЕКЦІЯ';

  @override
  String get adminSLA => 'Дотримання SLA';

  @override
  String get adminServicePerformancePending =>
      'Обробка даних про продуктивність послуг';

  @override
  String get adminSLAPlaceholder => 'SLA обробка даних';

  @override
  String get adminServiceCompletionPending => 'Переробка даних по службі';

  @override
  String get adminAnalytics => 'Аналітика';

  @override
  String get adminPushNotifications => 'Пуш сповіщення';

  @override
  String get adminDeliveryIntelligence => 'Розвідка про доставку';

  @override
  String get adminMerchantIntelligence => 'Інформаційна інформація';

  @override
  String get adminProviderIntelligence => 'Інформаційна інформація';

  @override
  String get adminSettingsPage => 'Настроювання';

  @override
  String get adminSettingsMenu => 'Меню налаштувань';

  @override
  String get adminPlatformConfig => 'Налаштування платформи';

  @override
  String get adminMore => 'Дії';

  @override
  String get adminQuickActions => 'Короткі дії';

  @override
  String get adminOperationsSection => 'Операції';

  @override
  String get adminSupportSection => 'Підтримка';

  @override
  String get adminFinancialSection => 'Фінанси';

  @override
  String get adminMarketingSection => 'Продакшн';

  @override
  String get adminAdvancedSection => 'Розширені';

  @override
  String get adminCollapse => 'Меню адміністратора Collapse';

  @override
  String get adminExpand => 'Меню адміністратора';

  @override
  String get adminLeadershipSection => 'Лідерство';

  @override
  String get adminMembersSection => 'Члени';

  @override
  String get adminPlatformSection => 'Платформи';

  @override
  String get adminAdministrationSection => 'Адміністрування';

  @override
  String get adminSettingsGroupSection => 'Налаштування адміністратора';

  @override
  String get adminShellMenu => 'Меню адміністратора';

  @override
  String get adminCommissions => 'Комісії';

  @override
  String get adminCommissionManagement => 'Комісії';

  @override
  String get adminCommissionManagementDesc =>
      'Налаштування діючих правил комісій для кожного типу облікового запису, типу послуги та категорії послуги';

  @override
  String get adminApprovals => 'Затвердження';

  @override
  String get adminApprovalsCenter => 'Затверджуючий центр';

  @override
  String get adminApprovalsCenterDesc =>
      'Визначте заставу адміністратора, видалення учасника, санкція, запити про затвердження кампанії та налаштування';

  @override
  String get adminPersonalSettings => 'Особисті налаштування';

  @override
  String get adminPersonalSettingsDesc =>
      'Налаштування, що зберігаються на цьому пристрої';

  @override
  String get adminGlobalSettings => 'Налаштування глобальної платформи';

  @override
  String get adminGlobalSettingsDesc =>
      'конфігурація платформи, яка впливає на кожен адміністратор';

  @override
  String get adminLanguage => 'Мова адміністратора';

  @override
  String get adminLanguageDesc =>
      'Незалежно від мови програми. Арабська за замовчуванням';

  @override
  String get commissionAccountGroup => 'Типи облікових записів';

  @override
  String get commissionServiceTypeGroup => 'Типи обслуговування';

  @override
  String get commissionServiceTypeCourier => 'Кур\'єр';

  @override
  String get commissionServiceTypeDocumentDelivery => 'Доставка документів';

  @override
  String get commissionServiceTypeFlowerDelivery => 'Доставка квітів';

  @override
  String get commissionServiceTypeFoodDelivery => 'Доставка їжі';

  @override
  String get commissionServiceTypeGroceryDelivery =>
      'Доставка гречаної продукції';

  @override
  String get commissionServiceTypeMarketplaceDelivery => 'Доставка майданчика';

  @override
  String get commissionServiceTypePackageDelivery => 'Доставка пакетів';

  @override
  String get commissionServiceTypeRetailDelivery => 'Роздрібна доставка';

  @override
  String get commissionServiceTypeRide => 'Поїздка';

  @override
  String get commissionServiceCategoryGroup => 'Категорії послуг';

  @override
  String get commissionChange => 'Зміна тарифу';

  @override
  String get commissionNewRate => 'Нова ставка (%)';

  @override
  String get commissionRateHint => 'Курс між 0 та 50';

  @override
  String get commissionSave => 'Економія курсу';

  @override
  String get commissionRateUpdated => 'Курс комісії оновлено';

  @override
  String get commissionRateFailed => 'Заборонено оновлювати курс комісій';

  @override
  String get commissionEffectiveFrom => 'Ефективність від';

  @override
  String commissionScheduled(String rate, String date) {
    return 'Графік роботи: $rate% від $date';
  }

  @override
  String get commissionNoExpiry => 'Немає витривалості';

  @override
  String get commissionActive => 'Активний';

  @override
  String get commissionHistory => 'Історія';

  @override
  String get commissionAccountCustomer => 'Клієнти';

  @override
  String get commissionAccountAdmin => 'Платформовий персонал';

  @override
  String get commissionAccountDriver => 'Кур\'єри';

  @override
  String get commissionAccountProvider => 'Продавці';

  @override
  String get commissionAccountMerchant => 'Продавці';

  @override
  String get commissionCategoryRestaurant => 'Ресторани';

  @override
  String get commissionCategoryGrocery => 'Гвинти';

  @override
  String get commissionCategoryMarketplace => 'Торговий майданчик';

  @override
  String get commissionCategoryPlumbing => 'Сантехніка';

  @override
  String get commissionCategoryElectrical => 'Електротехніка';

  @override
  String get commissionCategoryCleaning => 'Чистка';

  @override
  String get approvalRequest => 'Затвердження Запиту';

  @override
  String get approvalRequests => 'Затвердження запитів';

  @override
  String get approvalDecide => 'Вирішити';

  @override
  String get approveRequest => 'Затвердити';

  @override
  String get rejectRequest => 'Відхилити';

  @override
  String get rejectionReasonHint => 'Відмова вимагає причини';

  @override
  String get approvalApproved => 'Затверджено';

  @override
  String get approvalRejected => 'Відхилено';

  @override
  String get approvalPending => 'В очікуванні';

  @override
  String get approvalRequestApproved => 'Затверджений запит';

  @override
  String get approvalRequestRejected => 'Запит відхилений';

  @override
  String get approvalConfirmApprove => 'Затвердження цього запиту?';

  @override
  String get approvalConfirmReject => 'Відхилити цей запит?';

  @override
  String get approvalDecisionFailed =>
      'Не вдалося прийняти рішення щодо запиту';

  @override
  String get requestedBy => 'Запит від';

  @override
  String get requester => 'Заявник';

  @override
  String get reason => 'Причина';

  @override
  String get noPendingApprovals =>
      'Відсутність запитань про затвердження за попереднім записом';

  @override
  String get reqTypeAdminCreate => 'Створення адміністратора';

  @override
  String get reqTypeAdminRole => 'Зміна ролі адміністратора';

  @override
  String get reqTypeAdminRegion => 'Зміна регіону';

  @override
  String get reqTypeAdminSupervisor => 'Зміна рівня';

  @override
  String get reqTypeAdminDeactivate => 'Деактивувати адмін';

  @override
  String get reqTypeCampaign => 'Затвердження кампанії';

  @override
  String get reqTypeMemberBan => 'Блокування учасника';

  @override
  String get reqTypeMemberDelete => 'Реєстрація учасників';

  @override
  String get reqTypeOfferApprove => 'Затвердження пропозицій';

  @override
  String get reqTypeOfferPublish => 'Оприлюднено';

  @override
  String get reqTypeRewardConfig => 'Переадресація зміни налаштувань';

  @override
  String get periodToday => 'Сьогодні';

  @override
  String get periodWeek => 'На цьому тижні';

  @override
  String get periodMonth => 'В цьому місяці';

  @override
  String get periodQuarter => 'Цей квартал';

  @override
  String get periodAll => 'Всі';

  @override
  String get dashGroupPlatform => 'Платформи';

  @override
  String get dashGroupOperations => 'Операції';

  @override
  String get dashGroupFinancial => 'Фінанси';

  @override
  String get dashGroupRisk => 'Ризик';

  @override
  String get kpiTotalUsers => 'Всього користувачів';

  @override
  String get kpiActiveMerchants => 'Активні торговці';

  @override
  String get kpiOnlineDrivers => 'Онлайн драйвери';

  @override
  String get kpiPendingVerification => 'Перевірки в очікуванні';

  @override
  String get kpiTotalOrders => 'Всього замовлень';

  @override
  String get kpiOpenComplaints => 'Відкриті скарги';

  @override
  String get kpiActiveSanctions => 'Активні санкції';

  @override
  String get kpiTotalGmv => 'Всього GMV';

  @override
  String get kpiPlatformCommission => 'Платформова комісія';

  @override
  String get kpiWalletLiability => 'Обов\'язкова відповідальність';

  @override
  String get kpiPaymentFailures => 'Платіжні збої';

  @override
  String get kpiPendingWithdrawals => 'Виведення в очікуванні';

  @override
  String get kpiCancelledOrders => 'Скасовані замовлення';

  @override
  String get kpiPendingOrders => 'Замовлення в очікуванні';

  @override
  String get revenueGmv => 'Всього GMV';

  @override
  String get revenuePlatformCommission => 'Платформова комісія';

  @override
  String get revenueDeliveryGmv => 'Сливники GMV';

  @override
  String get operationalAlertsTitle => 'Оперативні сповіщення';

  @override
  String get noOperationalAlerts => 'Не оповіщення';

  @override
  String get platformHealthy => 'Платформа працює нормально';

  @override
  String get allGovernorates => 'Всі губернатори';

  @override
  String get weeksAgo => 'тиж. тому';

  @override
  String get recentActivityTitle => 'Недавня діяльність';

  @override
  String get memberNotFound => 'Учасника не знайдено';

  @override
  String get memberNotFoundMessage =>
      'Цей учасник не існує або ви не маєте доступу.';

  @override
  String get unnamed => 'Неназв\'язаний';

  @override
  String get onlineBadge => 'онлайн';

  @override
  String lastSeenLabel(Object time) {
    return 'Останнє повідомлення: $time';
  }

  @override
  String get identitySection => 'Іноземець';

  @override
  String get userTypeLabel => 'Тип користувача';

  @override
  String get avatarUrl => 'Аватар URL';

  @override
  String get tradeLicense => 'Торгова ліцензія';

  @override
  String get verificationSection => 'Верифікація';

  @override
  String get failedToLoad => 'Заборонено на навантаження';

  @override
  String get noVerificationAttempts => 'Відсутні спроби перевірки';

  @override
  String get attempts => 'Аттемпти';

  @override
  String get reviewedBy => 'Відгуків';

  @override
  String get approveVerification => 'Затвердження Верифікація';

  @override
  String get rejectVerification => 'Перевірка об\'єкта';

  @override
  String get approvalNote => 'Додаткова затвердження';

  @override
  String get rejectionReasonRequired => 'Причини введення *';

  @override
  String get locationSection => 'Місцезнаходження';

  @override
  String get governorate => 'Мухафаза';

  @override
  String get coordinates => 'Координати';

  @override
  String get lastLocationUpdate => 'Останнє оновлення розташування';

  @override
  String get activityTimelineSection => 'Час роботи';

  @override
  String get failedToLoadTimeline => 'Заборонено на завантаження часової лінії';

  @override
  String get noEventsYet => 'Немає подій';

  @override
  String get totalSpending => 'Загальний стрибок';

  @override
  String get deliveriesSection => 'Делівери';

  @override
  String get merchantOrdersSection => 'Замовлення торгової марки';

  @override
  String get jobsSection => 'Вакансії';

  @override
  String get ordersRequestsSection => 'Замовлення та запити';

  @override
  String get responseRate => 'Оцініть відгук';

  @override
  String get completionRate => 'Ставка на додання';

  @override
  String get serviceArea => 'Сервісна зона';

  @override
  String get walletFinancialsSection => 'Гаманець та фінанси';

  @override
  String get failedToLoadFinancials => 'Заборонено навантажити фінанси';

  @override
  String get noFinancialData => 'Немає фінансових даних';

  @override
  String get balance => 'Баланс';

  @override
  String get availableStat => 'Доступно';

  @override
  String get totalEarned => 'Загальний Зароблений';

  @override
  String get withdrawnStat => 'Знято';

  @override
  String get commissionsStat => 'Угоди';

  @override
  String get refunds => 'Повернення коштів';

  @override
  String get earningsCommissionsSection => 'Заробітки та комісії';

  @override
  String get noEarningsData => 'Немає даних про заробіток';

  @override
  String get driverNetEarningsRecent => 'Чистий прибуток (відсотні поїздки)';

  @override
  String get driverTripNetEarnings => 'Заробіток поїзда (мережа)';

  @override
  String get driverEarningsAdjustments => 'Регулювання (корекції)';

  @override
  String get driverTotalEarnings => 'Всього заробітку';

  @override
  String get grossEarnings => 'Валовий Заробіток';

  @override
  String get commissionRate => 'Ставка комісії';

  @override
  String get netEarnings => 'Чистий Заробіток';

  @override
  String get paid => 'Оплачено';

  @override
  String get complaintsSection => 'Скарги';

  @override
  String get noComplaintsFound => 'Не знайдено скарги';

  @override
  String get resolvedStat => 'Запобігання';

  @override
  String get escalated => 'Ескальовано';

  @override
  String get urgent => 'Умань';

  @override
  String get latestComplaints => 'Останні Скарги';

  @override
  String get noSupportConversations => 'Не підтримує розмови';

  @override
  String get conversations => 'Розпорядження';

  @override
  String get emergencyStat => 'Аварійна';

  @override
  String get sanctionsSection => 'Санкції';

  @override
  String get activeSanctions => 'Активні санкції';

  @override
  String get issueSanction => 'Видання санкції';

  @override
  String get sanctionType => 'Типи';

  @override
  String get warning => 'Попередження';

  @override
  String get fine => 'Вишуканий';

  @override
  String get suspension => 'Підвіска';

  @override
  String get temporaryBan => 'Тимчасовий банк';

  @override
  String get permanentBan => 'Постійний банк';

  @override
  String get enterSanctionReason => 'Введіть причину для санкції';

  @override
  String get issue => 'Видавництво';

  @override
  String get sanctionIssued => 'Видання санкції';

  @override
  String issuedBy(Object issuer) {
    return 'від $issuer';
  }

  @override
  String get revoke => 'Скасувати доступ';

  @override
  String get revokeSanction => 'Санкція Ревек';

  @override
  String revokeQuestion(Object type) {
    return 'Скасувати $type?';
  }

  @override
  String get enterRevocationReason => 'Введіть причину відкликання';

  @override
  String get sanctionRevoked => 'Відкликання санкції';

  @override
  String get documentsSection => 'Документи';

  @override
  String get documentSubmitted => 'надіслано';

  @override
  String get adminActionsSection => 'Дії адміністратора';

  @override
  String get verificationDecision => 'Рішення про перевірку';

  @override
  String get restrictAccount => 'Обліковий запис';

  @override
  String get suspendAccount => 'Підтвердити рахунок';

  @override
  String get restoreAccount => 'Відновлення облікового запису';

  @override
  String actionAccountTitle(Object action) {
    return '$action облікового запису';
  }

  @override
  String actionConfirmMessage(Object action) {
    return 'Ви впевнені, що ви хочете $action цей рахунок?';
  }

  @override
  String get enterReason => 'Введіть причину';

  @override
  String get restorationUnsupported =>
      'Відновлення не підтримується через API; зверніться до власника для відновлення облікового запису';

  @override
  String accountActionCompleted(Object action) {
    return 'Дію «$action» виконано для облікового запису';
  }

  @override
  String failedWithError(Object error) {
    return 'Не вдалося: $error';
  }

  @override
  String get submitDeletionRequest => 'Подати заявку на видалення';

  @override
  String get deletionRequestSubmitted =>
      'Заява про визнання, подана за погодження';

  @override
  String get deleteAccountMessage =>
      'Це остаточно деактивує користувачів і анонімізації своїх персональних даних. Заявка на затвердження подається на огляд.';

  @override
  String memberEmailLabel(Object email) {
    return 'Адреса електронної пошти: $email';
  }

  @override
  String get allUsersSafe => 'Всі користувачі платформи безпечні';

  @override
  String get noCriticalAlerts => 'Не критичні сповіщення';

  @override
  String get noCriticalIssues => 'Не критичні питання вимагають втручання';

  @override
  String get timeNow => 'Зараз';

  @override
  String sinceMinutes(Object count) {
    return 'З $count хв';
  }

  @override
  String sinceHours(Object count) {
    return 'З $count год';
  }

  @override
  String sinceDays(Object count) {
    return 'З $count дн.';
  }

  @override
  String get driversSection => 'Кур\'єри';

  @override
  String get totalDrivers => 'Всього драйверів';

  @override
  String get verifiedStat => 'Перевірено';

  @override
  String get deliveryPerformance => 'Продуктивність доставки';

  @override
  String get driverEarnings => 'Заробіток водія';

  @override
  String get withdrawalsSection => 'Зняття';

  @override
  String pendingWithdrawalsCount(Object count) {
    return '$count вилучення згину';
  }

  @override
  String paidWithdrawalsCount(Object count) {
    return '$count платні відходи';
  }

  @override
  String get revenueSummary => 'Зворотній зв\'язок';

  @override
  String get commissionRules => 'Правила комісій';

  @override
  String get returnsLabel => 'Повернутися';

  @override
  String get commissionRate3 => '3% комісія';

  @override
  String get realizedStat => 'Реалізований';

  @override
  String activeRulesCount(Object count) {
    return 'Активні правила ($count)';
  }

  @override
  String get serviceBookingType => 'Сервіси';

  @override
  String get amount => 'Сума';

  @override
  String get commissionLabel => 'Комісія';

  @override
  String get netLabel => 'Нето';

  @override
  String get totalLiability => 'Загальна відповідальність';

  @override
  String get merchantsByType => 'М\'ясорубки за типом';

  @override
  String get providersByCategory => 'Помічники за категоріями';

  @override
  String get bookingsByCategory => 'Бронювання за категоріями';

  @override
  String get typeLabel => 'Типи';

  @override
  String get statusLabel => 'Статус';

  @override
  String get completedDeliveries => 'Виконані поставки';

  @override
  String get pendingDeliveries => 'Доставки в очікуванні';

  @override
  String get cancelledDeliveries => 'Скасовані поставки';

  @override
  String get deliveryGmv => 'Сливники GMV';

  @override
  String get pendingWithdrawalsAmount => 'Прикінчення суми виведення коштів';

  @override
  String get paidWithdrawalsAmount => 'Сума грошових коштів';

  @override
  String get status => 'Статус';

  @override
  String get region => 'Регіон';

  @override
  String get history => 'Історія';

  @override
  String get lastSeen => 'Останній Побачити';

  @override
  String get reasonRequired => 'Причина *';

  @override
  String get restrict => 'Обмежити';

  @override
  String get restore => 'Відновити';

  @override
  String get submitted => 'Надіслано';

  @override
  String get activeStat => 'Активний';

  @override
  String expiresIn(Object expiry) {
    return 'Закінчується $expiry';
  }

  @override
  String get onlineStat => 'Онлайн';

  @override
  String get pendingStat => 'В очікуванні';

  @override
  String get unverified => 'Неперевершений';

  @override
  String get newest => 'Найновіші';

  @override
  String get oldest => 'Найстаріші';

  @override
  String get applyFilters => 'Застосовувати фільтри';

  @override
  String get failedToLoadMembers => 'Заборонено навантажити членів';

  @override
  String get tryAdjustingSearch => 'Спробуйте налаштувати пошук або фільтри.';

  @override
  String get memberProfile => 'Профіль учасника';

  @override
  String get sanctionTypeLabel => 'Тип санкції';

  @override
  String get durationDays => 'Тривалість (нині)';

  @override
  String get contact => 'Зв\'язатися';

  @override
  String roleValueLabel(Object role) {
    return 'Роль: $role';
  }

  @override
  String get noActiveSanctions => 'Не активні санкції';

  @override
  String get timeline => 'Розклад';

  @override
  String get memberOperationsCenter => 'Центр роботи членів';

  @override
  String get selectMemberHint => 'Оберіть учасників для перегляду деталей';

  @override
  String get allRoles => 'Всі ролі';

  @override
  String get nameLabel => 'Ім\'я';

  @override
  String get retryLabel => 'птиця';

  @override
  String failedToIssueSanction(Object error) {
    return 'Заборонено видати санкцію: $error';
  }

  @override
  String failedToRevoke(Object error) {
    return 'Не вдалося відкликати: $error';
  }

  @override
  String get amountDollars => 'Сума (\$)';

  @override
  String get homeServiceCategoryPlumbing => 'Сантехніка';

  @override
  String get homeServiceCategoryElectrical => 'Електротехніка';

  @override
  String get homeServiceCategoryCarpentry => 'Карпентрі';

  @override
  String get homeServiceCategoryACMaintenance => 'Обслуговування AC';

  @override
  String get homeServiceCategoryPainting => 'Мапа';

  @override
  String get homeServiceCategoryCleaning => 'Чистка';

  @override
  String get homeServiceCategoryPestControl => 'Контроль шкідників';

  @override
  String get homeServiceCategoryApplianceRepair => 'Ремонт техніки';

  @override
  String get homeServiceCategoryOther => 'Інші послуги';

  @override
  String get bookingSentSuccessfully => 'Забронювання відправлено успішно';

  @override
  String get bookingErrorTryAgain => 'Помилка, спробуйте знову';

  @override
  String get chooseServiceProvider => 'Оберіть торговий';

  @override
  String get errorTitle => 'Помилка';

  @override
  String get failedToLoadProviders => 'Заборонені на завантаження продавців';

  @override
  String get noProvidersAvailable => 'Немає продавців доступні';

  @override
  String get noAvailableProviders => 'Немає доступних продавців знайдено';

  @override
  String get dateAndTimeOfBooking => 'Дата та час бронювання';

  @override
  String get problemDescription => 'Опис задачі';

  @override
  String get explainProblemDetail => 'Пояснення проблеми в деталях...';

  @override
  String get additionalNotesOptional => 'Додаткові ноти (необов\'язково)';

  @override
  String get confirmBooking => 'Підтвердити бронювання';

  @override
  String get deleteAccountDirectMessage =>
      'Як власник, цей обліковий запис буде остаточно видалений.';

  @override
  String get deleteNow => 'Видалити зараз';

  @override
  String get memberDeletedSuccessfully => 'Відшкодування облікового запису';

  @override
  String ownerPermanentDeleteConfirm(Object name) {
    return 'Учасника $name буде назавжди видалено з платформи, і він не зможе повернутися. Цю дію не можна скасувати.';
  }

  @override
  String get profileUpdated => 'Профіль оновлений';

  @override
  String get verificationDecisionSuccessful =>
      'Усиновлення рішення, збережених';

  @override
  String get adminProfile => 'Профіль адміністратора';

  @override
  String get adminEarnings => 'Мій Заробіток';

  @override
  String get adminEarningsDesc => 'Зароблено з вашого керованого регіону';

  @override
  String get adminRole => 'Рольові';

  @override
  String get adminPosition => 'Посада';

  @override
  String get adminAssignedRegion => 'Призначена область';

  @override
  String get totalEarnings => 'Загальний Заробіток';

  @override
  String get platformRevenueShare => 'Платформа Revenue Поділитися';

  @override
  String get regionPerformance => 'Регіон Продуктивність';

  @override
  String get assignSubAdmin => 'Призначте суб-Admin';

  @override
  String get revokePermission => 'Скасувати дозвіл';

  @override
  String get grantPermission => 'Грантовий збір';

  @override
  String get permissionNeedsAdminRoleFirst =>
      'Виберіть роль адміністратора першим (стежка 1). Видача не надається автоматично зареєстрованому користувачу.';

  @override
  String get permissionGrantNeedsAdminRoleHint =>
      'Надання нового дозволу необхідної ролі адміністратора першим (стежка 1). Запобігання, які вже надані, можуть бути відкликані.';

  @override
  String get permissionDelegation => 'Знезараження';

  @override
  String get deletionApprovalPending => 'Очікує затвердження видалення';

  @override
  String get approveDeletion => 'Затвердити видалення';

  @override
  String get rejectDeletion => 'Відхилити видалення';

  @override
  String get deletionApproved => 'Затверджено видалення';

  @override
  String get deletionRejected => 'Видалення відхилено';

  @override
  String get pendingDeletions => 'Видалення в очікуванні';

  @override
  String get ownerFullAccess => 'Повний доступ (Owner)';

  @override
  String get governorateAdmin => 'Адміністративний адміністратор';

  @override
  String get centerAdmin => 'Адмін центру';

  @override
  String get villageAdmin => 'Адміністрування села';

  @override
  String get countryAdmin => 'Адміністратор країни';

  @override
  String get regionGovernorate => 'Мухафаза';

  @override
  String get regionCenter => 'Центри';

  @override
  String get regionVillage => 'Село';

  @override
  String get regionEzba => 'Езба';

  @override
  String get regionNagaa => 'Нагая';

  @override
  String get regionCountry => 'Країна';

  @override
  String get assignRegion => 'Область призначення';

  @override
  String get selectGovernorate => 'Вибір губернатора';

  @override
  String get selectCenter => 'Виберіть центр';

  @override
  String get selectVillage => 'Виберіть підвіконня';

  @override
  String get noAdmins => 'Не знайдено адміністраторів';

  @override
  String get noPendingDeletions => 'Ніяких задніх відкладень';

  @override
  String get allCaughtUp => 'Все спійманий!';

  @override
  String get deviceUnlockTitle => 'Розблокувати додаток';

  @override
  String get deviceUnlockSubtitle =>
      'Ввійти з відбитком пальців, пристроєм PIN або обличчям';

  @override
  String get deviceUnlockAction => 'Розблокувати';

  @override
  String get deviceUnlockAnotherAccount =>
      'Використовуйте інший обліковий запис';

  @override
  String get deviceUnlockFailed => 'Не вдалося, спробуйте знову';

  @override
  String get deviceUnlockLockedOut =>
      'Занадто багато спроб пристроїв, використовуйте пароль';

  @override
  String get deviceUnlockNotEnrolled =>
      'Немає біометричних або облікових даних';

  @override
  String get deviceUnlockStale =>
      'Збережені облікові дані недійсні, підписуються на ваш пароль';

  @override
  String get deviceUnlockSignOutFailed =>
      'Чи не вивісити на цьому телефоні. Спробуйте ще раз, або закрийте додаток.';

  @override
  String get adminMgmtList => 'Управління адміністраторами';

  @override
  String get adminMgmtRefresh => 'Оновити';

  @override
  String get adminMgmtCreate => 'Створити адміністратора';

  @override
  String get adminMgmtSearch => 'Пошук адміністраторів ...';

  @override
  String get adminMgmtFilterRole => 'Рольові';

  @override
  String get adminMgmtFilterStatus => 'Статус';

  @override
  String get adminMgmtFilterRegion => 'Регіон';

  @override
  String get adminMgmtAll => 'Всі';

  @override
  String get adminMgmtRoleOwner => 'Власники';

  @override
  String get adminMgmtRoleAdmin => 'Адмін';

  @override
  String get adminMgmtRoleCountryAdmin => 'Країна admin';

  @override
  String get adminMgmtRoleGovernorateAdmin => 'Адміністративний адміністратор';

  @override
  String get adminMgmtRoleCenterAdmin => 'Центр адміністратора';

  @override
  String get adminMgmtRoleVillageAdmin => 'Садиба адмін';

  @override
  String get adminMgmtVerificationGrantOwnerOnly =>
      'Цей адміністратор має грант на перевірку. Тільки власник може понизити або деактивувати його.';

  @override
  String get adminMgmtPermSearch => 'Пошук дозволів...';

  @override
  String get adminOwnerCheckFailed =>
      'Не перевірте, чи є власник. Власник-тільки дозволи не пропонуються до того, як власник перевіряє успіхи; інші дії перевіряють при спробі їх спробувати.';

  @override
  String get adminPromoteRegionRequired =>
      'Виберіть регіон першим — адміністратор без регіону неспроможний.';

  @override
  String get adminPromotePermsLoadFailed =>
      'Не завантажуйте поточні дозволи. Поспішайте знову до економії.';

  @override
  String get adminForbiddenTitle => 'Не допускається';

  @override
  String get adminForbiddenBody =>
      'Ви не маєте дозволу на відкриття цього розділу.';

  @override
  String get adminMgmtListCapHint =>
      'Показати перші 200 адміністраторів. Використовуйте пошук, щоб знайти інші.';

  @override
  String get adminWalletConfirmTitle => 'Підтвердження трансферу';

  @override
  String get adminWalletLookupFirst =>
      'Подивитися власника рахунку першим, потім підтвердити.';

  @override
  String adminWalletConfirmBody(String amount, String holder, String balance) {
    return 'Застосувати $amount до гаманця $holder? Новий баланс становитиме $balance.';
  }

  @override
  String get adminWalletInsufficientBalance =>
      'Цей дебіт більший, ніж поточний баланс, тому він буде відхилений.';

  @override
  String get adminWalletLookupForbidden =>
      'Тільки власник може виглядати власники гаманця.';

  @override
  String get adminWalletAccountNotFound =>
      'Немає облікового запису для цього ID.';

  @override
  String get memberRestoreSuccess => 'Відновлення облікового запису';

  @override
  String get memberRestoreFailed => 'Не вдалося відновити обліковий запис';

  @override
  String get adminMgmtStatusActive => 'Активний';

  @override
  String get adminMgmtStatusInactive => 'Неактивний';

  @override
  String get adminMgmtSortCreated => 'Найновіші';

  @override
  String get adminMgmtSortName => 'Ім\'я';

  @override
  String get adminMgmtSortRole => 'Рольові';

  @override
  String get adminMgmtRegion => 'Регіон';

  @override
  String get adminMgmtUnknown => 'Невідомо';

  @override
  String get adminMgmtPage => 'Новини';

  @override
  String get adminMgmtNoAdmins => 'Не знайдено адміністраторів';

  @override
  String get adminMgmtFailed => 'Операція не вдалося';

  @override
  String get adminMgmtCreateTitle => 'Створити обліковий запис адміністратора';

  @override
  String get adminMgmtFullName => 'Повне ім\'я';

  @override
  String get adminMgmtEmail => 'Електронна пошта';

  @override
  String get adminMgmtFullNameRequired => 'Повне найменування обов\'язкове';

  @override
  String get adminMgmtEmailInvalid => 'Введіть дійсну електронну пошту';

  @override
  String get adminMgmtPassword => 'Логін';

  @override
  String get adminMgmtPasswordHint => 'Принаймні 8 символів';

  @override
  String get adminMgmtSelectSupervisor => 'Вибір супервайзера';

  @override
  String get adminMgmtSelectRegion => 'Виберіть область';

  @override
  String get adminMgmtNone => 'Немає';

  @override
  String get adminMgmtCancel => 'Скасувати';

  @override
  String get adminMgmtCreateSuccess =>
      'Обліковий запис адміністратора створено';

  @override
  String get adminMgmtProfile => 'Профіль адміністратора';

  @override
  String get adminMgmtIdentity => 'Іноземець';

  @override
  String get adminMgmtAccountStatus => 'Статус облікового запису';

  @override
  String get adminMgmtLastActivity => 'Остання активність';

  @override
  String get adminMgmtNotTracked => 'Не відстежити';

  @override
  String get adminMgmtHierarchy => 'Ієрархія';

  @override
  String get adminMgmtSupervisor => 'Нагляд';

  @override
  String get adminMgmtChangeSupervisor => 'Нагляд змін';

  @override
  String get adminMgmtRegionScope => 'Область Сфера';

  @override
  String get adminMgmtScopeSelf => 'Тільки для себе';

  @override
  String get adminMgmtScopeDescendants => 'Само + нащадки';

  @override
  String get adminMgmtAssignRegion => 'Область призначення';

  @override
  String get adminMgmtPermissions => 'Профілактика';

  @override
  String get adminMgmtEffective => 'Ефективні дозволи';

  @override
  String get adminMgmtGranted => 'Витратно надається';

  @override
  String get adminMgmtGrant => 'Гранти';

  @override
  String get adminMgmtRevoke => 'Скасувати доступ';

  @override
  String get adminMgmtAudit => 'Історія аудиторської діяльності';

  @override
  String get adminMgmtNoAudit => 'Немає історії аудиту';

  @override
  String get adminMgmtDeactivate => 'Деактивація';

  @override
  String get adminMgmtReactivate => 'Реактивація';

  @override
  String get adminMgmtConfirm => 'Підтвердити';

  @override
  String get adminMgmtReason => 'Причина';

  @override
  String get adminMgmtReasonHint => 'Забезпечити причину цієї дії';

  @override
  String get adminMgmtId => 'Ім\'я *';

  @override
  String get adminMgmtStatus => 'Статус';

  @override
  String get adminMgmtScope => 'Сфера';

  @override
  String get adminMgmtNotFound => 'Адміністратора не знайдено';

  @override
  String get adminMgmtAssignRole => 'Призначте роль';

  @override
  String get adminMgmtSelectRole => 'Виберіть роль';

  @override
  String get adminMgmtRoleUpdated => 'Оновлена роль';

  @override
  String get adminMgmtGrantedUpdated => 'Ремісії оновлені';

  @override
  String get adminMgmtNoGrants => 'Не явні гранти для відновлення';

  @override
  String get adminMgmtRole => 'Рольові';

  @override
  String get adminMgmtRoleLabel => 'Рольові';

  @override
  String get adminMgmtCreatedAt => 'Створено';

  @override
  String get adminMgmtActions => 'Дії';

  @override
  String get adminMgmtDeactivated => 'Деактивований адміністратор';

  @override
  String get adminMgmtReactivated => 'Реагування адміністратора';

  @override
  String get adminMgmtSupervisorUpdated => 'Оновлено';

  @override
  String get adminMgmtRegionUpdated => 'Регіон оновлений';

  @override
  String get bookingSubmitted => 'Здійснено прийом заявок';

  @override
  String get bookingErrorRetry =>
      'Похибка сталася. Будь ласка, спробуйте ще раз.';

  @override
  String get reservations => 'Бронювання';

  @override
  String get reset => 'Скинути';

  @override
  String get signOut => 'Вийти';

  @override
  String get image => 'ЗАМОВИТИ';

  @override
  String get nameAr => 'Ім\'я (AR)';

  @override
  String get nameEn => 'Ім\'я (EN)';

  @override
  String get sortOrder => 'Сортувати замовлення';

  @override
  String get actions => 'Дії';

  @override
  String get complete => 'Комплекти';

  @override
  String get upload => 'Завантажити';

  @override
  String get uploading => 'Надсилання…';

  @override
  String get descendants => 'Дексенданти';

  @override
  String get self => 'Саморобний';

  @override
  String get userApproved => 'Користувачі, затверджені успішно';

  @override
  String get userRejected => 'Користувач відхилений';

  @override
  String get adminAssigned => 'Присвоєння адміністратора';

  @override
  String get auditResourceServiceCategory => 'Категорія послуг';

  @override
  String get auditCommissionRateUpdated => 'Курс комісії оновлено';

  @override
  String get walletTxCredit => 'Кредит';

  @override
  String get walletTxDebit => 'Дебет';

  @override
  String get roleUpdated => 'Оновлена роль';

  @override
  String get addCategory => 'Додати категорію';

  @override
  String get deleteCategory => 'Категорія вилучення';

  @override
  String deleteCategoryConfirm(Object name) {
    return 'Видалити \"$name\"? Цю дію не можна скасувати.';
  }

  @override
  String get adminCategories => 'Категорії';

  @override
  String get adminCategoriesSubtitle =>
      'Керування категоріями магазинів, зображення та замовлення дисплея';

  @override
  String get adminCategoriesEmpty => 'Немає категорій';

  @override
  String get adminCategoriesEmptyHint => 'Почати свою першу категорію';

  @override
  String get adminHomeServiceCategories => 'Категорії домашніх послуг';

  @override
  String get adminHomeServiceCategoriesEmpty =>
      'Немає категорій домашнього обслуговування';

  @override
  String get adminVerificationsSubtitle =>
      'Огляд і затвердження або відмова від реєстрації продавців і драйверів';

  @override
  String get adminVerificationsEmpty => 'Немає запитань про закінчення';

  @override
  String adminPendingCount(Object count) {
    return '$count кицька';
  }

  @override
  String get editCategory => 'Категорія редагування';

  @override
  String get uploadImage => 'Завантажити зображення';

  @override
  String get removeImage => 'Видалити зображення';

  @override
  String get cancelReservationConfirm =>
      'Ви впевнені, що ви хочете скасувати це бронювання?';

  @override
  String get add => 'Додати';

  @override
  String get documentUploaded => 'Завантажено успішно';

  @override
  String get sequence => 'Порядок';

  @override
  String errorOccurred(Object error) {
    return 'Помилка: $error';
  }

  @override
  String get todayRides => 'На сьогоднішній день Делектори';

  @override
  String get noActiveTrip => 'Немає активної доставки';

  @override
  String get completedTrips => 'Комплекти';

  @override
  String get kpiActiveDeliveries => 'Активні добавки';

  @override
  String get driverDuringTrip => 'Під час доставки';

  @override
  String get beforeTrip => 'До доставки';

  @override
  String get afterTrip => 'Після доставки';

  @override
  String get duringTrip => 'Під час доставки';

  @override
  String get beforeTripInstructions =>
      'Підтвердження адреси пікапу. Перевірити товари замовлення.';

  @override
  String get afterTripInstructions =>
      'Підтвердити подачу. Збір зворотного зв\'язку.';

  @override
  String get duringTripInstructions =>
      'Дотримуйтесь маршруту. Зберігати клієнту оновлений.';

  @override
  String get notifyOnRide => 'Повідомити про доставку';

  @override
  String get notifyOnRideDescription =>
      'Вставте довірені контакти при поставці';

  @override
  String get autoShareTrip => 'Авто-шаре Доставка';

  @override
  String get autoShareTripDescription =>
      'Автоматично ділитися живою доставкою з довіреними контактами';

  @override
  String get availability => 'Доступність';

  @override
  String get customersCanPlaceOrders => 'Клієнти можуть розмістити замовлення';

  @override
  String get temporarilyUnavailable => 'Тимчасово недоступно';

  @override
  String get storeOpenForBusiness => 'Магазин відкритий для бізнесу';

  @override
  String get availabilityHint =>
      'Вимкніть, щоб застосувати тимчасове закриття. Закінчення залишається джерелом правди.';

  @override
  String get weeklySchedule => 'Графік роботи';

  @override
  String get noScheduleSet => 'Графік не встановлено';

  @override
  String get configureWorkingHours =>
      'Налаштуйте робочі години з налаштуваннями торговця.';

  @override
  String get pendingReview => 'Попередній перегляд';

  @override
  String get notSubmitted => 'Не подано ще';

  @override
  String get reapply => 'Реплі';

  @override
  String get choose => 'Обрати';

  @override
  String get notUploaded => 'Не завантажувати';

  @override
  String get documentsSubmittedForReview =>
      'Документи, що подаються на розгляд';

  @override
  String uploadedForReview(Object label) {
    return '$label Завантажено для перегляду';
  }

  @override
  String get replace => 'Замінити';

  @override
  String get license => 'Професійна ліцензія';

  @override
  String get certification => 'Акредитація';

  @override
  String get docPreview => 'Попередній перегляд документів';

  @override
  String docRemoved(Object label) {
    return '$label знезаду';
  }

  @override
  String get financialCenter => 'Фінансовий центр';

  @override
  String get walletBalance => 'Баланс гаманця';

  @override
  String get commission => 'Комісія';

  @override
  String get noTransactionsYet => 'Ніяких операцій.';

  @override
  String get pleaseLogInFinances =>
      'Будь ласка, ввійдіть, щоб переглянути ваші фінанси.';

  @override
  String get topUpAccount => 'Top Up акаунти';

  @override
  String get accountId => 'Ідентифікатор рахунку';

  @override
  String get accountType => 'Тип облікового запису';

  @override
  String get provider => 'Продавець';

  @override
  String get providerAdminLabel => 'Мерчант (послуги)';

  @override
  String get note => 'Примітка';

  @override
  String get directTopupSuccess => 'Абонентський облік успішно';

  @override
  String directTopupFailed(Object reason) {
    return 'Не вдалося: $reason';
  }

  @override
  String get accountIdRequired => 'Ідентифікатор облікового запису необхідний';

  @override
  String get requestTopUp => 'Запит верхнього плану';

  @override
  String get noTopUpRequests => 'Ніяких запитів, що надсилаються.';

  @override
  String topUpRequestCreated(Object code) {
    return 'Запит на поповнення: $code';
  }

  @override
  String get submitRequest => 'Надіслати запит';

  @override
  String get pendingTopups => 'Поповнення в очікуванні';

  @override
  String get graceLabel => 'Пільговий період';

  @override
  String graceUsed(Object limit, Object remaining, Object used) {
    return 'Використано $used / Ліміт $limit (залишилося $remaining)';
  }

  @override
  String get topUpHistory => 'Історія вершини';

  @override
  String get transferReference => 'Довідник про передачу (за бажанням)';

  @override
  String get messageOptional => 'Повідомлення (необов\'язково)';

  @override
  String get paymentBankTransfer => 'Банківський переказ';

  @override
  String get paymentInstapay => 'Інсталяція';

  @override
  String get paymentVodafoneCash => 'Альфа Готівка';

  @override
  String get paymentWallet => 'Гаманець';

  @override
  String get walletPaymentFailed => 'Недостатній баланс гаманця, перш за все';

  @override
  String get paymentCash => 'Готівковий';

  @override
  String get proofOfPayment => 'Виплата';

  @override
  String get tapToAddProof => 'Натисніть, щоб прикріпити доказ передачі';

  @override
  String get changeProof => 'Змінити доказ';

  @override
  String get verification => 'Верифікація';

  @override
  String get identity => 'Іноземець';

  @override
  String get exitAppTitle => 'Додаток для Exit';

  @override
  String get exitAppConfirm => 'Ви впевнені, що ви хочете отримати додаток?';

  @override
  String get exitApp => 'Вийти';

  @override
  String get stayInApp => 'Проживання на майданчику';

  @override
  String get serviceOther => 'Інша';

  @override
  String get noRequestsYet => 'Немає запитів';

  @override
  String get adminStartReview => 'Старт відгуки';

  @override
  String get statusPending => 'В очікуванні';

  @override
  String get statusReviewing => 'Огляди';

  @override
  String get statusApproved => 'Затверджено';

  @override
  String get statusRejected => 'Відхилено';

  @override
  String get statusCompleted => 'Заповнений';

  @override
  String get statusCancelled => 'Скасування';

  @override
  String get pickupAddress => 'Поштова адреса';

  @override
  String get dropoffAddress => 'Адреса скидання';

  @override
  String get myRequests => 'Мої запити';

  @override
  String get noProvidersFound => 'Не знайдено купців';

  @override
  String get noProvidersNearby =>
      'Немає купців біля тебе. Спробуйте більший радіус або перевірте пізніше';

  @override
  String get searchRadius => 'радіус пошуку';

  @override
  String get perHour => '/ час';

  @override
  String get scheduledTime => 'Графік роботи (за бажанням)';

  @override
  String get openInMaps => 'Відкрити карту';

  @override
  String get chooseDateTime => 'Оберіть дату та час';

  @override
  String get editScheduleTime => 'Редагування';

  @override
  String get placeAndMap => 'Місце та карта';

  @override
  String get openInMapsHint =>
      'Переглянути розташування автомобіля водія на карті';

  @override
  String get fillRequiredFields => 'Будь ласка, заповніть всі необхідні поля';

  @override
  String get enterPickupHint => 'напр. 15 Talaat Harb St, Downtown';

  @override
  String get enterDropoffHint => 'напр. Новий Каїр, П\'яте поселення';

  @override
  String get enterPhoneHint => 'напр. 01012345678';

  @override
  String get enterNoteHint => 'Додаткова замітка для водія';

  @override
  String get seatsLabel => 'сидіння';

  @override
  String get rateProvider => 'Оцініть свій купець';

  @override
  String get rateService => 'Оцініть цей сервіс';

  @override
  String get rateUs => 'Оцініть нас';

  @override
  String get moderationSection => 'Модифікація контенту';

  @override
  String get adminReviewsModeration => 'Модерація відгуків';

  @override
  String get merchantReviews => 'Merchant відгуки';

  @override
  String get serviceReviews => 'Відгуки клієнтів';

  @override
  String get deleteReviewAction => 'Видалити відгук';

  @override
  String get confirmDeleteReview =>
      'Видаліть цей відгук і його коментар остаточно?';

  @override
  String get deleteMerchant => 'Деле Мерчант';

  @override
  String get confirmDeleteMerchant =>
      'Видалення торговця постійно видаляє всі свої продукти та відгуки. Продовжити?';

  @override
  String get demoShop => 'Демонстрація';

  @override
  String get markDemoShop => 'Марк як демо-магазин';

  @override
  String get unmarkDemoShop => 'Демонстраційний магазин Unmark';

  @override
  String get purgeDemoShop => 'Видалити демо магазин повністю';

  @override
  String get purgeDemoShopConfirm =>
      'Це назавжди видаляє магазин і ВСЕ, що під ним: товари, замовлення, поїздки, відгуки, виплати та записи журналу. Цю дію не можна скасувати. Введіть назву магазину нижче, щоб підтвердити.';

  @override
  String get purgeDemoShopTypeName => 'Тип назви магазину';

  @override
  String get demoShopPurged => 'Демонстраційний магазин повністю вилучений';

  @override
  String get demoShopPurgeFailed => 'Не можна видалити демо-магазин';

  @override
  String get demoShopMarked => 'Маркований як демо-магазин';

  @override
  String get demoShopUnmarked => 'Зняття демо-марки';

  @override
  String get deleted => 'Видалено успішно';

  @override
  String get deleteFailed => 'Не вдалося видалити, спробуйте знову';

  @override
  String get deleteSoftFailed =>
      'Не важке видалення (перевага минулих замовлень); предмет був прихований замість';

  @override
  String get checkForUpdate => 'Перевірити оновлення';

  @override
  String get checkingForUpdate => 'Перевірити для оновлення…';

  @override
  String get youAreUpToDate => 'Ти на останню версію';

  @override
  String get updateAvailableNow => 'Нова версія доступна';

  @override
  String get serviceCategoryDoctor => 'Доктор Книжка';

  @override
  String get serviceCategoryNurse => 'Нарвегія';

  @override
  String get serviceCategoryTeacher => 'Творкінг';

  @override
  String get serviceCategoryBarber => 'Барбекю';

  @override
  String get serviceCategoryPlumbing => 'Сантехніка';

  @override
  String get serviceCategoryElectrical => 'Електротехніка';

  @override
  String get serviceCategoryCarpentry => 'Карпентрі';

  @override
  String get serviceCategoryPainting => 'Мапа';

  @override
  String get serviceCategoryCleaning => 'Чистка';

  @override
  String get serviceCategoryAcMaintenance => 'Обслуговування AC';

  @override
  String get serviceCategoryPipeChange => 'Зміна труб';

  @override
  String get serviceCategoryPlastering => 'Пластеризація';

  @override
  String get serviceCategoryCarpetCleaning => 'Килим очищення';

  @override
  String get serviceCategoryDishRepair => 'Ремонт сміття';

  @override
  String get serviceCategoryPestControl => 'Контроль шкідників';

  @override
  String get serviceCategoryApplianceRepair => 'Ремонт техніки';

  @override
  String get selectAll => 'Виберіть всі';

  @override
  String selectedCount(int count) {
    return '$count добірка';
  }

  @override
  String get adminManagementMode => 'Режим управління';

  @override
  String get inventory => 'Інвентаризація';

  @override
  String get noInventoryItems => 'Немає інвентарю';

  @override
  String get noInventoryItemsDescription =>
      'Додайте продукти та встановіть їх запас, щоб почати відстеження інвентарю.';

  @override
  String get products => 'Товари';

  @override
  String get lowStock => 'Низький запас';

  @override
  String get stockQuantity => 'Кількість акцій';

  @override
  String get lowStockThreshold => 'Низький запас оповіщення на';

  @override
  String get availableLabel => 'Зручності';

  @override
  String get noMerchantAccount => 'Ні торговий рахунок';

  @override
  String get noMerchantAccountDescription =>
      'Цей обліковий запис не пов\'язаний з торговим магазином.';

  @override
  String get refresh => 'Оновити';

  @override
  String get storefront => 'Вітрина магазину';

  @override
  String get storeIdentity => 'Зручність магазину';

  @override
  String get storeName => 'Ім\'я магазину';

  @override
  String get logoUrl => 'URL логотипа';

  @override
  String get deliveryPolicy => 'Політика доставки';

  @override
  String get storefrontAdminManaged =>
      'Плата за доставку, мінімальне замовлення, термін доставки та категорія магазину встановлюються адміністратором.';

  @override
  String get deliveryTimeMinutes => 'Час доставки (хвилини)';

  @override
  String get openAlerts => 'Відкрити';

  @override
  String get markResolved => 'Розчини';

  @override
  String get dismiss => 'Протидія';

  @override
  String get auditLog => 'Журнал аудиту';

  @override
  String get noAuditEntries => 'Немає записів аудиту';

  @override
  String get noAuditEntriesDescription =>
      'Тут з\'являються адміністративні дії.';

  @override
  String get searchAudit => 'Пошук дій або ресурсів';

  @override
  String get assignToMe => 'Призначте мені';

  @override
  String get complaintAssignedToYou => 'Скарга тепер присвоюється Вам.';

  @override
  String get bookings => 'Бронювання';

  @override
  String get slaCompliance => 'СЛА';

  @override
  String get deliveryRides => 'їзда';

  @override
  String get deliveryDetails => 'Деталі доставки';

  @override
  String get otpPrompt => 'Введіть код підтвердження';

  @override
  String get arriveAtPickup => 'Прибув при пікапі';

  @override
  String get startDelivery => 'Замовити доставку';

  @override
  String get completeDelivery => 'Повна доставка';

  @override
  String get orderNotFound => 'Замовлення не знайдено';

  @override
  String get items => 'Пункт';

  @override
  String get fare => 'Тариф';

  @override
  String expectedMinutes(Object minutes) {
    return '$minutes хв';
  }

  @override
  String expectedKm(Object km) {
    return '$km км';
  }

  @override
  String get selectServiceProvider => 'Оберіть торговий магазин';

  @override
  String get noProvidersDescription => 'Для цієї категорії не знайдено купців.';

  @override
  String get bookingDateTime => 'Дата бронювання та час';

  @override
  String get problemDescriptionHint => 'Опишіть проблему деталь...';

  @override
  String get additionalNotes => 'Додаткові ноти (необов\'язково)';

  @override
  String get submitSettlement => 'Надіслати розрахунок';

  @override
  String get instapay => 'Інсталяція';

  @override
  String get settlementSubmitted => 'Розрахунок надіслано';

  @override
  String get settlements => 'Розрахунки';

  @override
  String get addPlatformReceivingAccount =>
      'Додати обліковий запис платформи Отримання облікового запису';

  @override
  String get receivingAccountAdded => 'При отриманні облікового запису';

  @override
  String get addReceivingWallet => 'Додати Отримання гаманця';

  @override
  String get receivingWalletAdded => 'Отримання гаманця';

  @override
  String get receivingAccounts => 'Отримання облікових записів';

  @override
  String get globalFinancialAudit => 'Глобальний фінансовий аудит';

  @override
  String get byRegion => 'За регіоном';

  @override
  String get recentCollections => 'Останні колекції';

  @override
  String get recentSettlements => 'Останні розрахунки';

  @override
  String get graceLimitUpdated => 'Грайний ліміт оновлений';

  @override
  String get graceManagement => 'Управління грою';

  @override
  String get fetch => 'Фетиш';

  @override
  String get updateGraceLimit => 'Update Grace Ліміт';

  @override
  String get regionalCollections => 'Регіональні колекції';

  @override
  String get settlementApproved => 'Розрахунок затверджено';

  @override
  String get settlementRejected => 'Розрахунок відхилено';

  @override
  String get confirmApprove => 'Затвердити';

  @override
  String get confirmReject => 'Відхилити';

  @override
  String get areYouSure => 'Ви впевнені?';

  @override
  String get topupApproved => 'Затверджено топ-ап';

  @override
  String get topupRejected => 'Топ-ап відхилений';

  @override
  String get rejectReason => 'Причини введення';

  @override
  String get reviewedByAdmin => 'Відгук від адміністратора';

  @override
  String topupConfirmBody(Object amount, Object symbol) {
    return 'Затвердити поповнення на $amount $symbol? Кошти одразу надійдуть на гаманець учасника.';
  }

  @override
  String get approveConfirmBody =>
      'Затвердити цей розрахунок? Суму буде виплачено.';

  @override
  String get rejectConfirmBody =>
      'Відхилити цей розрахунок? Цю дію не можна скасувати з цього екрана.';

  @override
  String get approveDeletionTitle => 'Затвердити видалення облікового запису?';

  @override
  String get approveDeletionBody =>
      'Це назавжди видаляє обліковий запис учасника та його дані. Цю дію не можна скасувати.';

  @override
  String get rejectDeletionTitle => 'Відхилити запит на видалення?';

  @override
  String get permanentActionWarning => 'Ця дія є постійною';

  @override
  String suspendDriverBody(Object name) {
    return 'Призупинити $name? Вони перестануть отримувати пропозиції доставки до повторної активації.';
  }

  @override
  String get operationFailed => 'Операція не вдалося';

  @override
  String get nameInArabic => 'Ім\'я в арабській мові';

  @override
  String get categoryName => 'Назва категорії';

  @override
  String get increase => 'Підвищений';

  @override
  String get decrease => 'Знижувати';

  @override
  String get showPassword => 'Показати пароль';

  @override
  String get moveUp => 'Перемістити';

  @override
  String get openDetails => 'Відкрити деталі';

  @override
  String get errorTimeout =>
      'За запитом було занадто довго. Будь ласка, спробуйте ще раз.';

  @override
  String get errorUnauthenticated =>
      'Ваша сесія завершена. Будь ласка, вкажіть знову.';

  @override
  String get errorForbidden => 'Ви не маєте дозволу на це.';

  @override
  String get unsupportedImageType =>
      'Цей тип файлу не підтримується. Виберіть фотографію';

  @override
  String get imageTooLarge =>
      'Фото дуже великий. Це повинно бути 5 Мб або менше';

  @override
  String get errorNotFound => 'Цей елемент більше не доступний.';

  @override
  String get errorConflict =>
      'При цьому, коли ви працювали. Відновити і спробувати знову.';

  @override
  String get errorServerIssue =>
      'Похибка про сервер. Будь ласка, спробуйте ще раз.';

  @override
  String get adminDashboardOverview => 'Огляд Dashboard';

  @override
  String get adminDashboardOverviewSubtitle => 'Торгові стійки на погляді';

  @override
  String get adminLoadingLiveStats => 'Завантаження живих стат…';

  @override
  String get adminTotalUsers => 'Усього користувачів';

  @override
  String get adminTotalMerchants => 'Всього містян';

  @override
  String get adminTotalOrders => 'Всього замовлень';

  @override
  String get adminActiveDrivers => 'Активні драйвери';

  @override
  String get adminServiceBookings => 'Сервісні книги';

  @override
  String get noSettlementsYet => 'Розрахунків ще немає.';

  @override
  String get submitSettlementHint =>
      'Подайте розрахунок, щоб перемістити зібрані кошти.';

  @override
  String get lookupAccount => 'Перегляд облікового запису';

  @override
  String get noGraceAccount => 'Немає акаунту';

  @override
  String get graceAccountHint =>
      'Введіть дійсний обліковий запис UUID, щоб управляти його граціонерським лімітом.';

  @override
  String get currentGrace => 'Поточна гра';

  @override
  String get platformReceivingAccounts => 'Платформи отримання рахунків';

  @override
  String get methodType => 'Тип методу';

  @override
  String get displayNameLabel => 'Відображуване ім\'я';

  @override
  String get accountNameLabel => 'Назва облікового запису';

  @override
  String get accountNumberLabel => 'Номер рахунку';

  @override
  String get walletNumberLabel => 'Номер гаманця';

  @override
  String get instructionsLabel => 'Інструкції';

  @override
  String get regionIdLabel => 'Код регіону (UUID)';

  @override
  String get addLabel => 'Додати';

  @override
  String get rejectTopUpTitle => 'Відхилити Top-Up';

  @override
  String get rejectTopUpReasonHint => 'Причини (обов\'язково)';

  @override
  String get adminLabel => 'Адмін';

  @override
  String get noTopUpRequestsScope => 'У цій сфері немає вихідних запитів.';

  @override
  String get settlementsGraceLimit => 'Новий пільговий ліміт';

  @override
  String get settlementsGraceLimitHint => '0, 1, 2, 3, 4, 5, 6, 10 ...';

  @override
  String get adminOwnerGlobalAudit => 'Власник Глобального аудиту';

  @override
  String get chatPermissionsShort => 'Доступ до чату';

  @override
  String get registerWithPhoneFast =>
      'Швидка реєстрація за телефоном та WhatsApp';

  @override
  String get verifyViaWhatsApp => 'Перевірити через WhatsApp';

  @override
  String get phoneChangeUnavailable =>
      'Ваш номер телефону пов’язано з підтвердженням WhatsApp, і його не можна змінити тут.';

  @override
  String get phoneNotVerifiedHint =>
      'Заощаджується як контактний номер (не використовується для реєстрації)';

  @override
  String get phoneAlreadyRegistered =>
      'Цей номер телефону вже зареєстровано. Увійдіть або скиньте пароль.';

  @override
  String get phoneIdentityMismatch =>
      'Перевірений номер не відповідає цій реєстрації. Перевірити номер і перевірити його знову.';

  @override
  String get phoneSignupRequired =>
      'Використайте номер телефону та підтвердження WhatsApp або продовжте через Google.';

  @override
  String get whatsappOtpTitle => 'Перевірка облікового запису WhatsApp';

  @override
  String get whatsappOtpSubtitle =>
      'Відкрийте WhatsApp і відправте повідомлення про перевірку з номеру, який ви вводили. Ми підтвердимо її автоматично.';

  @override
  String get sendCodeViaWhatsApp => 'Перевірити Перевірку через WhatsApp';

  @override
  String get openWhatsAppToVerify => 'Відкрийте WhatsApp для активації';

  @override
  String whatsappCodeSentBanner(String code) {
    return 'Перевірити код повідомлення: $code';
  }

  @override
  String get enterOtpCode => 'Введіть 6-цифровий код перевірки';

  @override
  String get verifyAndActivateAccount =>
      'Перевірити & Активувати обліковий запис';

  @override
  String get resendWhatsAppCode => 'Код дії';

  @override
  String get whatsappYourCodeLabel => 'Ваш код перевірки';

  @override
  String get copyOtpCode => 'Копіювати код';

  @override
  String get otpCodeCopied => 'Код скопійований';

  @override
  String get whatsappWaitingAuto =>
      'Зачекайте підтвердження WhatsApp. Цей екран автоматично оновлюється один раз, коли прийде повідомлення.';

  @override
  String otpExpiresIn(String time) {
    return 'Код закінчується в $time';
  }

  @override
  String get otpExpiredTitle => 'Код розірваного';

  @override
  String get otpExpiredBody =>
      'Коди останніх 10 хвилин. Отримати свіжу - вона займає секунди.';

  @override
  String get requestNewOtpCode => 'Отримати новий код';

  @override
  String otpNotConfirmedYet(String phone) {
    return 'Не підтверджено ще. Переконайтеся, що ви відправляєте повідомлення від вашого WhatsApp ($phone), потім дати йому кілька секунд.';
  }

  @override
  String get wrongPhoneNumberHint =>
      'Чистий номер? Закрийте це і поверніть його, щоб змінити його.';

  @override
  String resendOtpAvailableIn(String time) {
    return 'Випробувано в $time';
  }

  @override
  String get retryRequest => 'Спробуйте ще раз';

  @override
  String get iSentItCheckNow => 'Я відправив його - перевірте зараз';

  @override
  String get phoneOrEmailOrUsername => 'Номер телефону або ім\'я користувача';

  @override
  String get phoneOptionalEmailHint =>
      'Електронна пошта (обов\'язково - автоматично сформований з телефону, якщо ліва заготовка)';

  @override
  String get whatsappVerifiedSuccess =>
      'Номер телефону, перевірений через WhatsApp, успішно!';

  @override
  String get invalidOtpCode => 'Недійсний або прострочений код підтвердження.';

  @override
  String get pickLocationOnMap => 'Виберіть Exact Місцезнаходження на мапі';

  @override
  String get exactLocationRequired =>
      'Підберіть своє точне розташування на карті, щоб кур\'єр міг знайти вас.';

  @override
  String get pickOnMap => 'Підберіть на карті';

  @override
  String get smartGpsHighPrecision => 'Ultra-Precise Смарт GPS';

  @override
  String get acquiringHighAccuracyGps =>
      'блокування на високоточні супутникові сигнали …';

  @override
  String gpsLockedWithinMeters(String meters) {
    return 'Високоточний GPS-фіксатор (±$metersм)';
  }

  @override
  String get dragMapToRefineLocation =>
      'Перемістіть карту, щоб розмістити шпильку на вашому точному дверцят';

  @override
  String get confirmSelectedLocation => 'Підтвердження Exact Місцезнаходження';

  @override
  String get selectedAddressLabel => 'Вибране місце';

  @override
  String get useSmartGpsLocation => 'Видалити мій Місцезнаходження Точно';

  @override
  String get requireProviderDocumentsTitle =>
      'Потрібні документи магазину Merchant';

  @override
  String get requireProviderDocumentsSubtitle =>
      'При відключенні, ресторанах і торговцях можуть зареєструватися і працювати відразу, не завантажуючи паперові папери.';

  @override
  String get ownerExclusiveControlBadge =>
      'Власник ексклюзивного адміністратора';

  @override
  String get providerDocumentsDisabledNotice =>
      'Режим швидкого запуску активний: завантаження документів тимчасово скасовано власником платформи.';

  @override
  String get providerDocumentsOptionalBadge =>
      'Додатково під час початкової фази запуску';

  @override
  String get navigateToPickup => 'Навігація до пікапу';

  @override
  String get navigateToCustomer => 'Навігація Замовнику';

  @override
  String get callCustomer => 'Зателефонуйте';

  @override
  String get whatsappCustomer => 'Клієнт WhatsApp';

  @override
  String get callMerchant => 'Зателефонувати в магазин';

  @override
  String get whatsappMerchant => 'Магазин WhatsApp';

  @override
  String get liveDeliveryMapTitle => 'Живий маршрут та Карта клієнтів';

  @override
  String get pickupPointLabel => 'Пікап Точка (Store)';

  @override
  String get dropoffPointLabel => 'Точка скидання (Customer)';

  @override
  String get orderItemsSummary => 'Замовити товари';

  @override
  String get deliveryNotesLabel => 'Нотатки доставки';

  @override
  String estimatedMinutesValue(int minutes) {
    return '$minutes хв';
  }

  @override
  String get confirmCancelDeliveryTitle => 'Скасувати Активну доставку?';

  @override
  String get confirmCancelDeliveryBody =>
      'Ви впевнені, що ви хочете скасувати це відправлення?';

  @override
  String get reportIncidentTitle => 'Повідомити про проблему';

  @override
  String get reportIncidentBody =>
      'Замовлення вже з водієм, тому не можна просто скасувати. Повідомляємо про проблему та підтримку буде покроково.';

  @override
  String get incidentKindBreakdown => 'Розбиття автомобіля';

  @override
  String get incidentKindAccident => 'Аварія';

  @override
  String get incidentKindGoodsDamaged => 'Товари пошкоджені';

  @override
  String get incidentKindCustomerUnreachable => 'Клієнт ненадійний';

  @override
  String get incidentKindOther => 'Щось ще';

  @override
  String get incidentNoteHint => 'Що відбулося? (необов\'язково)';

  @override
  String get incidentReported => 'Звіт надіслано. Підтримуйтеся звідси.';

  @override
  String get sendReport => 'Надіслати звіт';

  @override
  String get radarSearchingForOrders =>
      'Сканування прилеглих зон для вхідних замовлень…';

  @override
  String get onlineReadyForOrders => 'Ви онлайн & Готовий для замовлень';

  @override
  String get offlineTapToGoOnline => 'Ви оффлайн — Ви отримаєте замовлення';

  @override
  String get pickStoreLocationOnMap =>
      'Встановити Місцезнаходження магазину на мапі';

  @override
  String get useCurrentStoreGps => 'Використання поточного GPS для магазину';

  @override
  String get storeCoordinatesSaved => 'Зберігаючі координати карти оновлені';

  @override
  String get copyHoursToAllDays => 'Застосувати до всіх днів';

  @override
  String get uploadProductPhoto => 'Завантажити продукт Фото';

  @override
  String get productImagesTitle => 'Фотографії продукту';

  @override
  String productImagesCount(String count, String max) {
    return '$count з $max';
  }

  @override
  String get productImagesHint =>
      'Довгий тиск і перетягування на повторне замовлення. Перша фото - головна.';

  @override
  String get productImagesLoadFailed =>
      'Ми не можемо завантажувати фотографії цього продукту. Ретриця перед їх редагуванням.';

  @override
  String get productImagesAdd => 'Додати фотографії';

  @override
  String get productImagesMainBadge => 'Головне';

  @override
  String get productImagesRemove => 'Видалити фото';

  @override
  String productImagesLimit(String max) {
    return 'Ви можете додати до $max фото на товар.';
  }

  @override
  String get productImagesFormats =>
      'JPG, PNG або WebP, до 5 Мб кожен. Фотографії автоматично зазначають, що вони швидко навантажуються на старих телефонах.';

  @override
  String productGalleryPhotoLabel(String n, String total) {
    return 'Фотозвіт $n з $total';
  }

  @override
  String get toggleProductAvailability => 'Перемкнути доступність';

  @override
  String get startOrderDelivery => 'Для доставки';

  @override
  String get orderCustomerPhone => 'Клієнтський телефон';

  @override
  String get orderDeliveryAddress => 'Адреса доставки';

  @override
  String get orderSpecialNotes => 'Особлива інструкція';

  @override
  String get autoProvisionedStoreReady => 'Профіль магазину активний і готовий';

  @override
  String get dispatchDeliveryDriver => 'Драйвер для доставки сміття';

  @override
  String get driverDispatchedSuccess => 'Відправка водія, яка вимагається!';

  @override
  String get storeOpenStatus =>
      'Торговельний магазин Open & Receiving Замовлення';

  @override
  String get storeClosedStatus => 'В даний час закритий';

  @override
  String get uploadStoreLogo => 'Логотип ВТС';

  @override
  String get uploadStoreCover => 'Завантажити Cover Photo';

  @override
  String get storeCategoryLabel => 'Магазин / Категорії послуг';

  @override
  String get serviceBookingsTitle => 'Сервісні книги';

  @override
  String get tableReservationsTitle => 'Бронювання столиків';

  @override
  String get markSeated => 'Марк Seated';

  @override
  String get markCompleted => 'Марк Виконаний';

  @override
  String guestsCount(int count) {
    return '$count Проживання';
  }

  @override
  String get primaryBranchBadge => 'Основне';

  @override
  String get branchDeleted => 'Вибране відділення';

  @override
  String get merchantReplyLabel => 'Магазин Відповісти';

  @override
  String get writeReplyHint => 'Напишіть відповідь клієнту…';

  @override
  String get receivingAccountTitle =>
      'Платформа Отримання облікового запису (передача до)';

  @override
  String get copyAccountNumber => 'Копіювати номер рахунку / гаманця';

  @override
  String get viewDocumentTooltip => 'Поштовий індекс';

  @override
  String get switchWorkspace => 'Switch Service / Робочий простір';

  @override
  String get activeWorkspaceLabel => 'Активна бізнес-лінія';

  @override
  String get requestAdditionalService => 'Додати ще один бізнес / сервіс';

  @override
  String get additionalServiceHint =>
      'Застосувати для роботи додаткового сервісу під одним обліковим записом (обов\'язково затвердження Адміністратора).';

  @override
  String get serviceDisplayName => 'Бізнес / Назва послуги';

  @override
  String get serviceRequestSubmitted =>
      'Запит надіслано! Затвердження Адміністрації адміністратора.';

  @override
  String get ownerAllModesUnlocked =>
      'Доступ до власника: всі вертикальні служби розблоковані';

  @override
  String get multiServiceRequestsTitle => 'Multi-Service Expansion Запити';

  @override
  String get noMultiServiceRequests =>
      'Відсутність запитань про багатосервісне обслуговування';

  @override
  String minutesAgoShort(int minutes) {
    return '$minutes хв';
  }

  @override
  String hoursAgoShort(int hours) {
    return '$hours год';
  }

  @override
  String daysAgoShort(int days) {
    return '$days дн.';
  }

  @override
  String get openMenuTooltip => 'Меню';

  @override
  String get notificationsTooltip => 'Повідомлення';

  @override
  String get tapToAnswer => 'Натисніть, щоб відповісти';

  @override
  String get pushChannelName => 'Delwaqty Повідомлення';

  @override
  String get pushChannelDescription =>
      'Замовлення, подорожі, повідомлення та важливі оновлення';

  @override
  String get notifNewSupportMessageTitle => 'Нове повідомлення про підтримку';

  @override
  String get notifNewSupportMessageBody =>
      'У вас є нова відповідь в support чат';

  @override
  String get notifNewCustomerMessageTitle => 'Нове повідомлення клієнтів';

  @override
  String get notifNewCustomerMessageBody => 'Клієнт відповів в чаті підтримки';

  @override
  String get notifSupportEscalatedTitle => 'Підтримка ескалированного чату';

  @override
  String get notifSupportEscalatedBody =>
      'Ваш чат був прорахований на наступний рівень підтримки.';

  @override
  String get notifEmergencySupportTitle => 'Запит на підтримку EMERGENCY';

  @override
  String get notifEmergencySupportBody => 'Обов\'язкова допомога.';

  @override
  String get notifNewComplaintTitle => 'Нова скарга';

  @override
  String get notifNewComplaintBody => 'Нова скарга вимагає перегляду';

  @override
  String get notifComplaintUpdateTitle => 'Скарги оновлення';

  @override
  String get notifComplaintUpdateBody => 'Ваш статус скарги було оновлено';

  @override
  String get notifVerificationApprovedTitle => 'Обліковий запис';

  @override
  String get notifVerificationApprovedBody =>
      'Затверджено перевірку вашого облікового запису.';

  @override
  String get notifVerificationRejectedTitle => 'Оновлення Верифікація';

  @override
  String get notifVerificationRejectedBody =>
      'Ваша перевірка потребує уваги. Будь ласка, перевірте деталі.';

  @override
  String get notifTopupApprovedTitle => 'Топ-ап Затвердження';

  @override
  String get notifTopupApprovedBody =>
      'Затверджено та зараховано запит на поповнення гаманця.';

  @override
  String get notifWalletCreditedTitle => 'Гаманець Кредит';

  @override
  String get notifWalletCreditedBody =>
      'Ваш гаманець було оновлено адміністрацією.';

  @override
  String get notifServiceApprovedTitle => 'Лінія обслуговування Затверджено';

  @override
  String get notifServiceApprovedBody => 'Затверджено додаткову послугу.';

  @override
  String get notifServiceRejectedTitle => 'Оновлення лінії сервісу';

  @override
  String get notifServiceRejectedBody =>
      'Ознайомтеся з запитом на додаткову послугу.';

  @override
  String get clearCartTitle => 'Чистий кошик?';

  @override
  String get clearCartConfirm =>
      'Ви впевнені, що ви хочете видалити всі товари з вашого кошика?';

  @override
  String confirmTopUpMessage(String amount, String currency) {
    return 'Поповнити гаманець на $amount $currency?';
  }

  @override
  String confirmWithdrawAmount(String amount, String currency) {
    return 'Зняти $amount $currency?';
  }

  @override
  String get confirmBookingMessage => 'Підтвердити бронювання цього сервісу?';

  @override
  String get addressRequired => 'Введіть адресу доставки';

  @override
  String get orderCancelled => 'Відміна замовлення';

  @override
  String get rateDriver => 'Оцініть драйвера';

  @override
  String get deliveryDriver => 'Драйвер для доставки';

  @override
  String get serviceProvider => 'Продавець';

  @override
  String get lowPriority => 'Низькі';

  @override
  String get mediumPriority => 'Середній';

  @override
  String get highPriority => 'Висока якість';

  @override
  String get promotion => 'Просування';

  @override
  String get draft => 'Проекти';

  @override
  String get searchHintRestaurants => 'Шукайте ресторани або страви...';

  @override
  String get searchHintMarket => 'Пошук продуктів або товарів…';

  @override
  String get searchHintServices => 'Пошукові послуги або ремонти ...';

  @override
  String get searchHintDelivery => 'Пошук їжі або швидка доставка ...';

  @override
  String get orderNowFast => 'Миттєвий пікап і доставка в будь-яку точку';

  @override
  String get adminBannersTitle => 'Банери та оголошення';

  @override
  String get createBanner => 'Створення банера Ad';

  @override
  String get targetScope => 'Цільова аудиторія';

  @override
  String get allEgypt => 'Всі Єгипет';

  @override
  String get specificGovernorate => 'Спеціалізована';

  @override
  String get bannerTitleAr => 'Назва (Арабська)';

  @override
  String get bannerTitleEn => 'Назва (англійська)';

  @override
  String get bannerSubtitleAr => 'Підзаголовок (арабською)';

  @override
  String get bannerSubtitleEn => 'Субтитри (Ukrainian)';

  @override
  String get selectBannerImage => 'Виберіть банер зображення';

  @override
  String get submitForApproval => 'Надіслати на затвердження';

  @override
  String get publishNow => 'Публікація зараз';

  @override
  String get pauseBanner => 'Пауза';

  @override
  String get resumeBanner => 'Продовжити';

  @override
  String get bannerSubmitted => 'Подано банер для затвердження адміністратора';

  @override
  String get bannerPublished => 'Банер успішно опублікований';

  @override
  String get scheduleBanner => 'Графік роботи (обов\'язково)';

  @override
  String get editBanner => 'Редагування банера';

  @override
  String get deleteBanner => 'Видаляє банер';

  @override
  String get bannerUpdated => 'Banner оновлений успішно';

  @override
  String get bannerDeleted => 'Банкнер успішно видалений';

  @override
  String get manageRegions => 'Регіони та бундари';

  @override
  String get addSubRegion => 'Додати місто / село / Місцевість';

  @override
  String get regionCoordinates => 'Географічні координати міста';

  @override
  String get boundaryRadiusKm => 'Бунарний Радій (км)';

  @override
  String get pickFromMap => 'Підбір на мапі';

  @override
  String get topUpRequestSubmitted =>
      'Подано запит на поповнення рахунку. Ваш гаманець буде зараховано після розгляду.';

  @override
  String get adjustWallet => 'Налаштування гаманця';

  @override
  String adjustWalletSuccess(String balance) {
    return 'Настінний регульований. Новий баланс: $balance';
  }

  @override
  String adjustWalletFailed(String code) {
    return 'Виправлення гаманця не вдалося: $code';
  }

  @override
  String get noteRequired => 'Замітка необхідна для регулювання';

  @override
  String get signedAmountHint =>
      'Використовуйте негативну кількість дебету (наприклад, -750)';

  @override
  String get reviewDriverDocuments => 'Огляд документів драйвера';

  @override
  String get driverDocumentsReviewedIdOnly =>
      'Я оглянув національний ідентифікатор';

  @override
  String get driverDocumentsReviewedAll =>
      'Я переглядав національний ідентифікатор, водійське посвідчення та реєстрацію транспортного засобу';

  @override
  String get driverRequiredDocuments =>
      'Завантажуйте свій національний ідентифікатор перед поданням. Реєстрація на водіння і транспортні засоби є обов\'язковим.';

  @override
  String get driverActiveVehicleRequired =>
      'Додайте активний транспортний засіб перед поданням заявки.';

  @override
  String get identityDocumentSubtitle => 'Національна ідентифікаційна картка';

  @override
  String get documentRequiredLabel => 'Потрібні';

  @override
  String get documentOptionalLabel => 'Додатково';

  @override
  String get documentOptionalHint =>
      'Не потрібно активувати свій обліковий запис';

  @override
  String get documentRequiredHint =>
      'Необхідно активувати свій обліковий запис';

  @override
  String get documentUploadedShort => 'Завантажено';

  @override
  String get documentNotUploadedLabel => 'Не завантажувати';

  @override
  String get documentsCompleteTitle => 'Готові активувати';

  @override
  String get onboardingMissingRequiredDocument =>
      'Необхідний документ все ще відсутній. Завантажуйте його для продовження.';

  @override
  String get onboardingDocumentsRuleUnconfirmed =>
      'Ми не можемо підтвердити необхідні документи. Ми підтвердимо, що ви подаєте.';

  @override
  String get nationalIdRejectedSentence =>
      'Ваш національний ідентифікатор був відхилений. Завантажуйте нову фотографію і переглянемо її знову.';

  @override
  String get documentsCompleteBody =>
      'Ваш національний ідентифікаційний номер обов\'язково. Реєстрація водія та транспортного засобу є необов\'язковою, і тому кожен інший документ на цьому екрані.';

  @override
  String get nationalIdUploadedShort =>
      'Завантажений національний ідентифікатор.';

  @override
  String get onboardingDocumentsLead =>
      'Ваш національний ідентифікатор є єдиним документом, що вимагається.';

  @override
  String get onboardingDocumentsLeadAll =>
      'Потрібні ваше посвідчення особи, водійське посвідчення та реєстрація транспортного засобу.';

  @override
  String get onboardingNoOtherDocuments =>
      'Немає іншого документа буде запитати';

  @override
  String get driverDocumentsMissingForReview =>
      'Цей кур\'єр відсутній обов\'язковий документ.';

  @override
  String get pickupHandoffCode => 'Код відправлення';

  @override
  String get recipientHandoffCode => 'Код відправлення одержувача';

  @override
  String get pickupHandoffHint =>
      'Подаруйте цей код водію тільки під час передачі речей.';

  @override
  String get recipientHandoffHint =>
      'Подаруйте цей код водію тільки після отримання предметів. Для іншого одержувача, поділитися ним, а не водієм.';

  @override
  String get showHandoffCode => 'Показати код товару';

  @override
  String get askRecipientHandoff =>
      'Поставте одержувача для свого коду після подачі речей.';

  @override
  String get askPickupHandoff =>
      'Задайте торговець або відправник для свого коду при зборі предметів.';

  @override
  String get adminUsersPageSubtitle =>
      'Кожен зареєстрований обліковий запис на платформі';

  @override
  String get adminUsersSearchHint =>
      'Пошук по назві, електронній пошті, або телефону...';

  @override
  String get adminUsersListForbidden =>
      'Ви не маєте дозволу на список користувачів.';

  @override
  String get adminUsersInvalidRole => 'Невідомий рольовий фільтр.';

  @override
  String get joinedDate => 'Приєднатися';

  @override
  String get posCashier => 'Каса (POS)';

  @override
  String get posCompleteSale => 'Повний продаж';

  @override
  String get posSaleComplete => 'Розпродаж завершено';

  @override
  String get posSaleTotal => 'За додаткову плату';

  @override
  String get posCustomerNameOptional => 'Назва замовника (за бажанням)';

  @override
  String get posTapToAdd => 'Натисніть продукт, щоб додати його';

  @override
  String get posVodafoneCash => 'Альфа Готівка';

  @override
  String get posSaleFailed => 'Продаж не вдалося';

  @override
  String get posNoProducts => 'Не продаються товари ще';

  @override
  String get each => 'кожний';

  @override
  String get mapUnavailableOnWeb =>
      'Перегляд карти здійснюється в браузері. Шукайте свою адресу вище або використовуйте Видалити мій Місцезнаходження.';

  @override
  String get mapUnavailableOnWebRide =>
      'Перегляд карт не доступний в браузері. Використовуйте кнопки Navigate нижче.';

  @override
  String get webMapSearchHint =>
      'Пошук за адресою або натиснути Видалити мій Місцезнаходження';

  @override
  String get locationConfirmFailed =>
      'Не підтвердіть розташування. Перевірити підключення і спробувати знову.';

  @override
  String get earningsEmptyTitle => 'Немає заробітку';

  @override
  String get earningsEmptyBody =>
      'Зайдіть онлайн і прийміть свою першу доставку, щоб почати заробляти. Ваш баланс, бонуси та виплати будуть показані тут.';

  @override
  String checkoutOutOfStock(String product) {
    return '$product є з запасу';
  }

  @override
  String checkoutProductUnavailable(String product) {
    return '$product більше не доступний';
  }

  @override
  String get checkoutMerchantUnavailable => 'Цей магазин зараз недоступний';

  @override
  String get checkoutEmptyCartError => 'Ваш кошик порожній';

  @override
  String checkoutBelowMinOrder(String amount) {
    return 'Цей магазин вимагає мінімального замовлення $amount';
  }

  @override
  String get checkoutCouponInvalid =>
      'Цей купон не може бути використаний для цього замовлення';

  @override
  String get checkoutWalletNotAvailable =>
      'Плата за Wallet ще не доступна. Будь ласка, оплачуйте готівку на доставку.';

  @override
  String get checkoutCardNotAvailable =>
      'Картковий платіж не доступний. Будь ласка, оплачуйте готівку на доставку.';

  @override
  String get checkoutMissingDeliveryLocation =>
      'Будь ласка, оберіть місце доставки на карті';

  @override
  String get checkoutDeliveryOutOfZone =>
      'Цей магазин не доставляється до цієї адреси. Будь ласка, зателефонуйте за адресою доставки';

  @override
  String get checkoutAccountSuspended =>
      'Ваш обліковий запис не може розміщувати замовлення прямо зараз';

  @override
  String get checkoutRecipientPhoneRequired =>
      'Додайте телефонний номер кур\'єра, після чого спробуйте знову';

  @override
  String get checkoutRecipientNameRequired =>
      'Додайте ім\'я особи, яка отримує замовлення, потім спробуйте знову';

  @override
  String get checkoutItemOutOfStock => 'Цей елемент є з на складі';

  @override
  String checkoutRequiredModifier(Object group) {
    return 'Будь ласка, оберіть варіант для: $group';
  }

  @override
  String checkoutModifierMaxExceeded(Object group) {
    return 'Занадто багато варіантів, обраних для: $group';
  }

  @override
  String get checkoutCommissionRateMissing =>
      'Вартість комісій для цього замовлення ще не встановлена, тому його не можна завершити. Будь ласка, спробуйте ще раз.';

  @override
  String get checkoutIdempotencyMismatch =>
      'Ваше замовлення змінено, коли воно було розміщено. Будь ласка, перевірте свій кошик і спробуйте ще раз.';

  @override
  String acceptRideWithFare(Object fare) {
    return 'Приймальна поїздка · $fare';
  }

  @override
  String get decline => 'Декілька';

  @override
  String get offerTimedOut => 'Запитайте час. Запропонувати іншим водієм.';

  @override
  String get wentOfflineLocation =>
      'Місцезнаходження оновлень припинили, тому ви були вимкнені. Зайдіть онлайн знову, коли ви повернетесь.';

  @override
  String get deliveryCompletedSuccess => 'Доставка завершено.';

  @override
  String deliveryCompletedEarnings(Object amount) {
    return 'Доставку завершено. Ви заробили $amount.';
  }

  @override
  String get pickupLabel => 'Пилки';

  @override
  String get dropoffLabel => 'Місце доставки';

  @override
  String get secondsUnit => 'с';

  @override
  String get offerAddressAfterAccept =>
      'Адреса, що відображається після прийняття';

  @override
  String kmAway(Object km) {
    return '$km км';
  }

  @override
  String minutesAway(Object minutes) {
    return '$minutes хв';
  }

  @override
  String sinceMinutesAgo(Object minutes) {
    return '$minutes хв тому';
  }

  @override
  String sinceHoursAgo(Object hours) {
    return '$hours год тому';
  }

  @override
  String get posCharge => 'Стягнути';

  @override
  String get authBrandingMerchant => 'Запуск магазину з одного місця';

  @override
  String get authBrandingDriver => 'Заробляйте щодня, заробляйте щоденно';

  @override
  String get authBrandingAdmin => 'Delwaqty Панель управління';

  @override
  String stepXOfY(Object current, Object total) {
    return 'Кроки $current з $total';
  }

  @override
  String get errorRetryCta => 'Спробуйте ще раз';

  @override
  String get noDriversYetAutoRetry =>
      'Немає драйверів безкоштовно. Ми зберігаємо переробку автоматично; відправляємо на переробку зараз.';

  @override
  String get posModifierRequired => 'Потрібні';

  @override
  String get posModifierConfirm => 'Додати у кошик';

  @override
  String get posErrModifierRequired =>
      'Необхідний варіант відсутній для одного з елементів';

  @override
  String get posErrModifierMax =>
      'Занадто багато варіантів, вибраних для одного з елементів';

  @override
  String get posErrModifierInvalid => 'Один з обраних опцій не діє';

  @override
  String get posErrStock => 'Не достатній запас для одного з елементів';

  @override
  String get posErrRecordsIncomplete =>
      'Пакетні записи для цього продукту не відповідають його запасу. Перерахувати товар і зафіксувати кількість, щоб ви могли продати його.';

  @override
  String get posErrUnavailable => 'Один з елементів більше не доступний';

  @override
  String get posErrInvalidQty => 'Неточна кількість для одного з елементів';

  @override
  String get posErrMerchantSuspended =>
      'Цей магазин призупинений — продаж припиняється. Зв\'язатися з нами';

  @override
  String get posErrMerchantAccountSuspended =>
      'Припинено обліковий запис власника магазину — продаж. Зв\'язатися з нами';

  @override
  String get posErrLicenseRequired =>
      'Закупівля готівки відсутній або вибухнув — відреставруйте його, щоб зберегти продаж.';

  @override
  String get posCashReceived => 'Отримано кріпильні прилади (копія)';

  @override
  String get posChangeDue => 'Зміна';

  @override
  String get posTenderedShort => 'Сума, отримана менше, ніж сума';

  @override
  String get posErrTenderedShort => 'Сума, отримана менше, ніж сума продажу';

  @override
  String get posTransferRef => 'Довідкова інформація';

  @override
  String get posErrTransferRef =>
      'Введіть посилання передачі (6 до 64 символів) так, що переказ може бути позначений';

  @override
  String get posScanBarcode => 'Скасування штрих-коду';

  @override
  String get posSearchHint => 'Ім\'я користувача або штрих-код';

  @override
  String get posScanAdded => 'Додати у кошик';

  @override
  String get posQuickAddTitle => 'Новий продукт для цього штрих-коду';

  @override
  String get posQuickAddCreate => 'Створити та додати';

  @override
  String get barcodeFieldLabel => 'Баркод';

  @override
  String get barcodeFieldHint => 'Код товару';

  @override
  String get barcodeUniqueHint => 'Один штрих-код за товар в цьому магазині';

  @override
  String get merchantPriceHelper =>
      'Це ціна, яку клієнт оплачує. Плата за платформу відхилена від неї після замовлення, тому ви отримаєте ціну мінусом комісії.';

  @override
  String merchantPriceHelperLive(String rate, String net) {
    return 'Це ціна, яку платить клієнт. Комісія $rate% утримується після доставки: за ціни 100 ви отримаєте $net.';
  }

  @override
  String get merchantOrderGoods => 'Товари';

  @override
  String merchantOrderCommission(String rate) {
    return 'Комісія ($rate%)';
  }

  @override
  String get merchantOrderNet => 'Ви отримуєте';

  @override
  String get merchantDeliveryFeeHelper =>
      'Плата за доставку додається в рахунок замовника.';

  @override
  String get deliveryFeeFixedPlatformHelper =>
      'Вартість доставки для цього магазину. Змінити його в налаштуваннях ціноутворення.';

  @override
  String get adminPricingModeTitle => 'Режим оплати доставки';

  @override
  String adminPricingModeCurrent(String mode) {
    return 'Поточний режим: $mode';
  }

  @override
  String get adminPricingModeManual => 'Посібник';

  @override
  String get adminPricingModeAuto => 'Автоматична (віддалена відстань)';

  @override
  String get adminPricingModeManualHint =>
      'Плата надходить з правил нижче, або плата за замовчуванням, коли не відповідає правилам.';

  @override
  String get adminPricingModeAutoHint =>
      'Плата розрахована з дорожньої дистанції з автоматичною швидкістю нижче.';

  @override
  String get adminPricingDefaultPrice =>
      'Вартість доставки за замовчуванням (EGP)';

  @override
  String get adminPricingConfirmModeTitle => 'Зміна режиму оплати доставки?';

  @override
  String get adminPricingConfirmModeManual =>
      'Нові замовлення будуть використовувати ручні правила та плату за замовчуванням.';

  @override
  String get adminPricingConfirmModeAuto =>
      'Нові замовлення будуть оцінені від дорожньої дистанції.';

  @override
  String get adminPricingActiveSection => 'Активний зараз';

  @override
  String get adminPricingRulesTitle => 'Правила ручного ціноутворення';

  @override
  String get adminPricingPrecedence =>
      'Пріоритет: конкретний магазин > місце/вітання/центр > губернатор > плата за замовчуванням. Мінімальна плата завжди 15 EGP.';

  @override
  String get adminPricingScopeShop => 'Спеціалізований магазин';

  @override
  String get adminPricingScopeRegion => 'Регіон';

  @override
  String get adminPricingSearchShopHint => 'Пошук магазинів за назвою';

  @override
  String get adminPricingSearchRegionHint => 'Пошук регіонів за назвою';

  @override
  String get adminPricingSearchEmpty => 'Немає результатів';

  @override
  String get adminPricingRuleAmount => 'Плата за доставку (EGP)';

  @override
  String get adminPricingAddRule => 'Додати правило';

  @override
  String get adminPricingNoRules =>
      'Ніяких ручних правил Плата за замовчуванням діє до кожного замовлення.';

  @override
  String get adminPricingRuleInactive => 'Неактивний';

  @override
  String adminPricingAmountEgp(String amount) {
    return '$amount ЕГП';
  }

  @override
  String get adminPricingDeleteRuleTitle => 'Видаліть це правило?';

  @override
  String adminPricingDeleteRuleBody(String name) {
    return 'Замовлення $name Повернеться до наступного правила в пріоритеті, або плата за замовчуванням.';
  }

  @override
  String get adminPricingRuleSaved => 'Збережений';

  @override
  String get adminPricingRuleDeleted => 'Рука видалена';

  @override
  String get adminPricingSelectTarget => 'Оберіть магазин або область перший';

  @override
  String get adminPricingAmountInvalid => 'Введіть комісію від 15 до 500 EGP';

  @override
  String get adminPricingAutoTitle => 'Автоматичне ціноутворення';

  @override
  String get adminPricingAutoFormula =>
      'Fee = макс.(15, базова плата + за км х дальність в км)';

  @override
  String get adminPricingExampleDistance => 'Приклад дистанції (км)';

  @override
  String adminPricingPreviewFare(String km, String fare) {
    return 'Зарплата $km км: $fare ЕГП';
  }

  @override
  String get adminPricingAutoInvalid =>
      'Введіть дійсні номери. Базова плата до 500, за км до 50.';

  @override
  String deliveryFeeFrom(String amount) {
    return 'Віджети $amount';
  }

  @override
  String get deliveryFeeCalculating => 'Розрахунок вартості доставки…';

  @override
  String get deliveryFeeUnavailable => 'Чи не розрахувати вартість доставки';

  @override
  String get deliveryFeePickLocation =>
      'Підберіть місце доставки, щоб побачити плату';

  @override
  String get deliveryFeeUpdatedReviewTotal =>
      'Плата за доставку змінилася. Будь ласка, перегляньте новий загальний, потім помістіть своє замовлення.';

  @override
  String get merchantMinOrderHelper =>
      'Найнижча вартість замовлення магазину приймається.';

  @override
  String get merchantDeliveryTimeHelper =>
      'Виявлений час доставки за хвилину, показаний замовнику.';

  @override
  String get merchantDeliveryPolicyNote =>
      'Ці значення встановлюються Delwaqty команда. Зв\'язатися з нами';

  @override
  String get barcodeScanToFill => 'Сканування для заповнення';

  @override
  String get barcodeDuplicateError =>
      'Ще один продукт в цьому магазині вже використовує цей штрих-код';

  @override
  String get scannerTitle => 'Скасування штрих-коду';

  @override
  String get scannerTorch => 'Ліхтарик';

  @override
  String get scannerEnterManually => 'Тип штрих-коду вручну';

  @override
  String get scannerManualHint => 'Номер штрих-коду';

  @override
  String get scannerAimHint => 'Точка камери на штрих-коді продукту';

  @override
  String get scannerPermissionNeeded =>
      'Доступ до камери необхідний для сканування штрих-кодів. Ви можете використовувати штрих-код вручну.';

  @override
  String get scannerGrantPermission => 'Дозволити камери';

  @override
  String get scannerOpenSettings => 'Відкриті налаштування';

  @override
  String get productModifierRequiredError =>
      'Будь ласка, оберіть необхідні параметри';

  @override
  String get modifiersManage => 'Модифікатори';

  @override
  String get modifierAddGroup => 'Додати групу';

  @override
  String get modifierAddOption => 'Додати опцію';

  @override
  String get modifierGroupTitle => 'Група змінного струму';

  @override
  String get modifierOptionTitle => 'Варіант модифікатора';

  @override
  String get modifierNameEn => 'Ім\'я (англійська)';

  @override
  String get modifierNameAr => 'Ім\'я (Arabic)';

  @override
  String get modifierPriceAdjustment => 'Регулювання цін';

  @override
  String get modifierMaxSelections => 'Макс. вибірки (0 = необмежений)';

  @override
  String get modifierMaxInvalid => 'Введіть ціле число, 0 або більше';

  @override
  String get modifierEmptyGroups => 'Немає груп модифікаторів ще';

  @override
  String get accountSuspendedBody =>
      'Ваш доступ до адміністратора було припинено. Зв\'язатися з власником платформи, якщо ви вважаєте, що це помилка.';

  @override
  String get appInvitationsTitle => 'Заявки на завантаження додатків';

  @override
  String get appInvitationsSubtitle =>
      'Ваша заявлена роль має власний додаток. Завантажте його тут і зареєструйте в одному обліковому записі.';

  @override
  String get appInvitationsEmpty =>
      'Для цього облікового запису немає активних запрошень. Затверджені ролі з\'являються тут після активації.';

  @override
  String get appInvitationsLoadFailed =>
      'Не перевірте запрошення. Спробуйте ще раз.';

  @override
  String get appInvitationUnavailable =>
      'Це запрошення більше не активне. Контакт-підтримка, якщо потрібна допомога.';

  @override
  String get appInvitationProvider => 'Продавець Delwaqty';

  @override
  String get appInvitationDriver => 'Delwaqty Поповнення';

  @override
  String get appInvitationAdmin => 'Адмін Delwaqty';

  @override
  String get appInvitationApproved => 'Затверджений і активний';

  @override
  String get appInvitationDownload => 'Завантажити додаток';

  @override
  String get appInvitationDownloading => 'Завантажити надійно ...';

  @override
  String get appInvitationInstallReady =>
      'Перевірене завантаження готове. Дотримуйтесь інструкцій з монтажу.';

  @override
  String get appInvitationInstall => 'Встановити';

  @override
  String get appInvitationOpen => 'Відкрити';

  @override
  String get appInvitationUpdate => 'Оновити';

  @override
  String get appInvitationUpToDate => 'Встановити і до дати';

  @override
  String get appInvitationDownloadFailed =>
      'Не вдалося запустити. Перевірити підключення та встановлення дозволу, потім птиця.';

  @override
  String get appInvitationsFooter =>
      'Завантаження програми не дає ролі. Доступ до затвердження поточного рахунку. Дозвіл на встановлення Android може бути обов\'язковим.';

  @override
  String get adminProviderPricing => 'Торговельні марки';

  @override
  String get adminProviderPricingDesc =>
      'Встановити час і фіксовані тарифи для побутових продавців і категорій за замовчуванням';

  @override
  String get providerPricingTabProviders => 'Продавці';

  @override
  String get providerPricingTabCategories => 'Категорія За замовчуванням';

  @override
  String get providerPricingSearchHint => 'Пошук по назві або місту';

  @override
  String get providerPricingAllCategories => 'Всі категорії';

  @override
  String get providerPricingHourly => 'Почасова ставка';

  @override
  String get providerPricingFixedMin => 'Фіксована ціна від';

  @override
  String get providerPricingFixedMax => 'Фіксована ціна';

  @override
  String get providerPricingNote => 'Примітка (необов\'язково)';

  @override
  String get providerPricingCustom => 'Користувацькі';

  @override
  String get providerPricingCategoryDefault => 'Категорія За замовчуванням';

  @override
  String get providerPricingPlatformDefault => 'Платформа за замовчуванням';

  @override
  String get providerPricingNoFixed => 'Немає фіксованої ціни';

  @override
  String get providerPricingEditTitle => 'Редагування цін';

  @override
  String get providerPricingSaved => 'Оновлення цін';

  @override
  String get providerPricingFailed => 'Чи не оновлюється цінова політика';

  @override
  String get providerPricingEmpty => 'Немає продавців у вашому об\'ємі';

  @override
  String get providerPricingReadOnlyHint =>
      'Категорія За замовчуванням можна змінити тільки власником або адміністратором країни';

  @override
  String get providerPricingLeaveEmpty =>
      'Залиште порожній для використання за замовчуванням';

  @override
  String get providerMyPricing => 'Моє ціноутворення';

  @override
  String get providerMyPricingAdminNote =>
      'Ціни вказані адміністрацією. Контакт-підтримка для запиту зміни.';

  @override
  String get providerMyPricingEmpty => 'Немає профілів послуг, але';

  @override
  String get closesNextDay => 'Закрити наступний день';

  @override
  String get open24Hours => 'Відкрито 24 години';

  @override
  String get cashToCollectTitle => 'Готівка для збору';

  @override
  String cashToCollectBody(String amount) {
    return 'Продовжити. Збірник $amount від замовника, потім підтвердити.';
  }

  @override
  String get collectCashCta => 'Збор готівки';

  @override
  String get cashCollectedTitle => 'Збор готівки';

  @override
  String cashCollectedBody(String amount) {
    return 'Отримано $amount. Це відображається у вашому розрахунку.';
  }

  @override
  String get rateDriverAfterCollection =>
      'Ви можете оцінити водій після збору готівки.';

  @override
  String get cashCollectionStateError =>
      'Чи не завантажувати стан збору. Перевірити з\'єднання і птицю.';

  @override
  String get driverReviewHint => 'Напишіть відгук кур\'єра (необов\'язково)';

  @override
  String get providerPricingInvalidInput =>
      'Введіть дійсний номер в межах дозволеного діапазону';

  @override
  String providerPricingShowingOf(int shown, int total) {
    return 'Навігація $shown з $total';
  }

  @override
  String get providerPricingLoadMore => 'Завантажити ще';

  @override
  String get otaTitle => 'Доступне оновлення';

  @override
  String get otaIntro => 'Нові поліпшення готові встановити.';

  @override
  String get otaIntroHint =>
      'Оновлення буде завантажено і встановлене без перевстановлення програми.';

  @override
  String get otaDownloading => 'Завантаження…';

  @override
  String get otaReadyTitle => 'Оновлення готове до установки';

  @override
  String get otaReadyBody =>
      'Оновлення було завантажено. Натисніть кнопку Встановити, щоб закінчити.';

  @override
  String get otaPermissionBody =>
      'Дозвольте Delwaqty встановлювати оновлення на екрані налаштувань, потім поверніться. Встановлення продовжиться саме, а завантажений файл збережеться.';

  @override
  String get otaDownloadFailed =>
      'Чи не можна завантажити оновлення. Перевірити підключення і спробувати знову.';

  @override
  String get otaInstallFailed =>
      'Не запустіть установку. Натисніть кнопку Встановити, щоб спробувати знову.';

  @override
  String get otaChecksumFailed =>
      'Завантажене оновлення не може бути перевірено. Tap Update тепер, щоб завантажити його знову.';

  @override
  String get otaLater => 'Пізніше';

  @override
  String get otaUpdateNow => 'Оновити зараз';

  @override
  String get otaInstall => 'Встановити';

  @override
  String get otaRetry => 'Спробуйте ще раз';

  @override
  String get minVersionTitle => 'Будь ласка, поновіть додаток';

  @override
  String get minVersionBody =>
      'Ця версія є занадто старою, щоб тримати роботу. Оновити зараз, щоб продовжити.';

  @override
  String get minVersionNoBuild =>
      'Нова версія ще не готова. Намагайтеся знову в момент.';

  @override
  String get whatsappLaunchUnavailable =>
      'Не вдалося відкрити для себе. Скопіюйте код і відправте його вручну.';

  @override
  String get whatsappOtpRateLimited =>
      'Занадто багато запитів. Будь ласка, спробуйте ще раз.';

  @override
  String get whatsappNotConfigured =>
      'Перевірка WhatsApp ще не доступний. Ви ще можете зареєструватися в Google.';

  @override
  String get approved => 'Затверджено';

  @override
  String get settled => 'Розраховано';

  @override
  String get collected => 'Збірний';

  @override
  String get outstanding => 'Непогашено';

  @override
  String get underReview => 'На розгляді';

  @override
  String get failed => 'Не вдалося';

  @override
  String get reconciliation => 'Зволоження';

  @override
  String get totalCollected => 'Зібрано';

  @override
  String get approvedSettlements => 'Затверджені розрахунки';

  @override
  String get closingOutstanding => 'Закриття Outstanding';

  @override
  String get collectionLedger => 'Колекція Ledger';

  @override
  String get noCollections => 'Немає колекцій';

  @override
  String get noCollectionsYet => 'Ні надійшло топ-ап у цій області ще.';

  @override
  String get platformCollectionsAllRegions =>
      'Платформові колекції (всі регіони)';

  @override
  String get platformSettlementsAllRegions =>
      'Розрахунки платформи (всі регіони)';

  @override
  String get graceLimitLabel => 'Ліміт';

  @override
  String get graceUsedLabel => 'Використовуються';

  @override
  String get graceRemainingLabel => 'Залишилося';

  @override
  String revokeSanctionConfirm(Object role, Object type) {
    return 'Скасувати $type для $role?';
  }

  @override
  String get adminRegionScopeTitle => 'Область Сфера';

  @override
  String get adminRegionSelectUser =>
      'Виберіть користувача адміністратора для управління сферою';

  @override
  String get adminRegionScopeSubtitle =>
      'Призначте регіональний доступ користувачам адміністративного рівня на будь-якому рівні (мухафаза, марказ, район, село, ...). Адмін без призначень є глобальним.';

  @override
  String get adminManagement => 'Управління адміністраторами';

  @override
  String get customerTourStep1Title => 'Вивчіть все навколо вас';

  @override
  String get customerTourStep1Body =>
      'Ресторани, ринки, побутові послуги і багато іншого, всі з основних екранів перед вами.';

  @override
  String get customerTourStep3Title => 'Відстежуйте своє замовлення';

  @override
  String get customerTourStep3Body =>
      'Дотримуйтесь вашого замовлення на карті і отримуйте сповіщення на кожному кроці, поки він не досягне вашої двері.';

  @override
  String get customerTourStep4Title => 'Ваш гаманець та винагороди';

  @override
  String get customerTourStep4Body =>
      'Зберігайте око на балансі гаманця і збираємо винагороду з кожним замовленням.';

  @override
  String get customerTourStep5Title => 'Меню і повідомлення';

  @override
  String get customerTourStep5Body =>
      'З бічного меню ви досягнете ваших замовлень, профілю та скарг, і дзвінок зберігає вас до дати.';

  @override
  String get merchantGuideStep1Title => 'Відкрийте свої товари';

  @override
  String get merchantGuideStep1Body =>
      'З вашої панелі інструментів відкрийте екран продуктів, щоб побачити і управляти все, що ви продаєте.';

  @override
  String get merchantGuideStep2Title => 'Натисніть кнопку додати';

  @override
  String get merchantGuideStep2Body =>
      'Натисніть кнопку +, щоб почати додавання нового продукту до вашого каталогу.';

  @override
  String get merchantGuideStep3Title => 'Реальне фото і чітке ім\'я';

  @override
  String get merchantGuideStep3Body =>
      'Додайте справжню фото, чітке ім\'я та короткий опис, щоб клієнти купували швидше.';

  @override
  String get merchantGuideStep4Title => 'Ціна і склад';

  @override
  String get merchantGuideStep4Body =>
      'Встановити правильну ціну і зберегти кількість до дати, тому клієнти завжди дивляться те, що є доступним.';

  @override
  String get merchantGuideStep5Title => 'Заощаджувати і почати продаж';

  @override
  String get merchantGuideStep5Body =>
      'Після того, як ви зберігаєте, продукт знаходиться в каталозі, і клієнти див. його, коли він доступний - ви можете редагувати або призупинити його в будь-який час.';

  @override
  String get merchantGuideOpenTooltip => 'Як додати товари';

  @override
  String get cashierLicenseTitle => 'Ліцензії Cashier';

  @override
  String get cashierLicenseStartTrial =>
      'Почати 30-денну безкоштовну пробну версію';

  @override
  String get cashierLicenseIssuePaid => 'Видання платної ліцензії';

  @override
  String get cashierLicenseYourKey => 'Ліцензійний ключ';

  @override
  String get cashierLicenseKeyHint =>
      'Введіть цей код в Delwaqty Готівковий додаток. Зберігати його в приватному порядку.';

  @override
  String get cashierLicenseCopy => 'Копіювати код';

  @override
  String get cashierLicenseCopied => 'Код скопійований';

  @override
  String get cashierLicenseNone => 'Немає ліцензії';

  @override
  String get cashierLicenseDaysOptional => 'Днів (необов\'язково)';

  @override
  String get cashierLicenseTrialUsed =>
      'Для цього магазину вже використовується безкоштовна пробна версія.';

  @override
  String get cashierLicenseAdminOnly =>
      'Платні ліцензії видаються тільки власником платформи.';

  @override
  String get cashierLicenseNotAllowed =>
      'Ви не маєте права на отримання ліцензії на цей магазин.';

  @override
  String get cashierLicenseIssueFailed =>
      'Чи не видається ліцензія. Спробуйте ще раз.';

  @override
  String get cashierLicenseInvalidDays => 'Днів повинен бути між 1 і 400.';

  @override
  String get cashierLicenseNeverExpires => 'Ніколи не закінчується';

  @override
  String cashierLicenseExpiresOn(String date) {
    return 'Закінчується $date';
  }

  @override
  String get cashierLicensePrices => 'Ціни на ліцензію Cashier';

  @override
  String cashierLicensePlanWithPrice(String plan, int price) {
    return '$planДовідник $price ЕГП';
  }

  @override
  String cashierLicensePlanPriceSoon(String plan) {
    return '$plan: ціна, що йде найближчим часом';
  }

  @override
  String get cashierLicensePlanTrial => 'Безкоштовна пробка';

  @override
  String get cashierLicensePlanMonthly => 'Щомісячний';

  @override
  String get cashierLicensePlanBimonthly => 'Два місяці';

  @override
  String get cashierLicensePricesUnavailable => 'Не завантажуйте ціни';

  @override
  String get cashierLicensePlanQuarterly => 'Квартально';

  @override
  String get cashierLicensePlanSemiannual => 'Шість місяців';

  @override
  String get cashierLicensePlanAnnual => 'Річна';

  @override
  String get cashierLicensePlanLifetime => 'Час життя';

  @override
  String get cashierLicenseOpen => 'Ліцензії Cashier';

  @override
  String get cashierLicenseIssue => 'Видавництво';

  @override
  String get cashierLicenseStatusIssued => 'Видалено, не активовано';

  @override
  String get cashierLicenseStatusActive => 'Активний';

  @override
  String get cashierLicenseStatusExpired => 'Очікується';

  @override
  String get cashierLicenseStatusSuspended => 'Призупинено';

  @override
  String get cancelOrderConfirmBody =>
      'Скасувати це замовлення? Якщо ви вже оплачені, сума повертається.';

  @override
  String get cancelOrderLimitNote =>
      'Ви можете скасувати 2 замовлення на місяць. Третя ануляція в тому ж місяці призупиняє свій обліковий запис протягом декількох днів. Якщо це відбувається, зверніться до служби підтримки в додатку, щоб пояснити повторне скасування.';

  @override
  String get cancelOrderKeep => 'Залишити замовлення';

  @override
  String get cancelOrderDone => 'Відміна замовлення';

  @override
  String get cancelOrderOutForDelivery =>
      'Замовлення вже не може бути скасовано.';

  @override
  String get cancelOrderNotAllowed => 'Цей порядок не може бути скасований.';

  @override
  String get cancelOrderFailed => 'Не скасуйте замовлення. Спробуйте ще раз.';

  @override
  String get refundRequestTitle => 'Запит на повернення коштів';

  @override
  String get refundReasonMissingItem => 'Відсутні товари';

  @override
  String get refundReasonWrongItem => 'Wrong товар';

  @override
  String get refundReasonQuality => 'Проблема якості';

  @override
  String get refundReasonLate => 'Прибув занадто пізно';

  @override
  String get refundReasonDamaged => 'Пошкодження';

  @override
  String get refundReasonOther => 'Інша';

  @override
  String get refundDetailsHint => 'Повідомляємо, що це відбулося (за бажанням)';

  @override
  String get refundSubmit => 'Надіслати запит';

  @override
  String get refundRequestSent => 'Подати заявку на повернення коштів';

  @override
  String get refundStatusPending => 'Запит на повернення коштів за відгуками';

  @override
  String get refundStatusApproved => 'Повернення коштів до вашого гаманця:';

  @override
  String get refundStatusRejected => 'Запит на повернення відхилено';

  @override
  String get refundErrorAlready =>
      'Для цього замовлення вже існує запит на повернення коштів.';

  @override
  String get refundErrorWindow =>
      'Пройшов вікно повернення 14-денного повернення коштів.';

  @override
  String get refundErrorNotEligible =>
      'Це замовлення не має права на повернення коштів.';

  @override
  String get refundErrorGeneric =>
      'Не вдалося надіслати запит на повернення. Спробуйте ще раз.';

  @override
  String get returnRequestTitle => 'Замовити зворотній дзвінок';

  @override
  String get returnPolicyWarning =>
      'Готівка повертається тільки шляхом повернення замовлення. Товари повинні бути в хорошому стані і не повинні бути харчовими або напоями. Вартість доставки: оригінальна доставка та доставка.';

  @override
  String returnCashBackHint(String goods, String delivery) {
    return 'Ціна товару: $goods ЕГП. Оригінальна доставка$delivery EGP не повертається; доставка повертається з повернення коштів.';
  }

  @override
  String get returnFoodNotAllowed => 'Їжа і напої не можуть бути повернені.';

  @override
  String get returnUseReturn =>
      'Повернення готівки здійснюється тільки по поверненню.';

  @override
  String get returnRequestSent => 'Повернення запиту відправлено';

  @override
  String get returnStatusPending => 'Повернути запит за відгуками';

  @override
  String get returnStatusApproved =>
      'Повернутися до затвердженого — повернення готівки:';

  @override
  String get returnAwaitingHandover =>
      'Готівка буде передана Вам, коли зібрано повернення.';

  @override
  String get returnHanded => 'Готівкові кошти, що повернулися назад.';

  @override
  String get adminReturnKind => 'Повернутися (зловити)';

  @override
  String get adminRefundKind => 'Повернення коштів (гаманець)';

  @override
  String get adminReturnCondition => 'Товари в хорошому стані';

  @override
  String get adminReturnConditionRequired =>
      'Підтвердити товари в хорошому стані';

  @override
  String get adminReturnFeeHint => 'Плата за доставку (EGP)';

  @override
  String get adminReturnFeeRequired => 'Введіть зворотний збір';

  @override
  String get adminReturnApproveBody =>
      'Готівковий зворотний зв\'язок з замовником (товарів з поверненням замовлення):';

  @override
  String get adminReturnConfirmHanded => 'Підтвердити готівку вручну';

  @override
  String get adminReturnHanded => 'Готівковий покупець записаний';

  @override
  String get adminRefundRequests => 'Запити на повернення коштів';

  @override
  String get adminRefundNone => 'Відсутність запитань про повернення коштів';

  @override
  String get adminRefundApproveBody => 'Кредитна сума на гаманець замовника:';

  @override
  String get adminRefundRejectHint => 'Причини, що відображаються замовнику';

  @override
  String get adminRefundNoteRequired => 'Причина необхідно відхилити';

  @override
  String get adminRefundApproved =>
      'Повернення коштів, затверджених та зарахованих';

  @override
  String get adminRefundRejected => 'Запит на повернення відхилено';

  @override
  String get merchantPayouts => 'Платежі та під керівництвом';

  @override
  String get payoutRequest => 'Заява про виплату';

  @override
  String get payoutRequested => 'Оплатити замовлення відправлено';

  @override
  String get payoutRequestsTitle => 'Запити на виплату';

  @override
  String get payoutLedgerTitle => 'Принци';

  @override
  String get payoutLedgerEmpty => 'Немає записів під проводом';

  @override
  String get payoutStatusApproved => 'Затверджено';

  @override
  String get payoutErrorBalance => 'Сума більше, ніж наявний баланс.';

  @override
  String get payoutErrorPending => 'Ви вже маєте запит про виплату коштів.';

  @override
  String get payoutErrorAmount => 'Введіть дійсну суму (до 2 десятків).';

  @override
  String get payoutErrorGeneric =>
      'Не вдалося завершити виплату дії. Спробуйте ще раз.';

  @override
  String get payoutErrorForbidden => 'Ви не маєте дозволу на це.';

  @override
  String get adminPayoutRequests => 'Запити на виплату';

  @override
  String get adminPayoutNone => 'Відсутність запитань про виплату коштів';

  @override
  String get adminPayoutApproveBody =>
      'Затвердити і дебетати купця під керівництвом:';

  @override
  String get adminPayoutApproved => 'Затвердження виплат';

  @override
  String get adminPayoutRejected => 'Відхилено виплату';

  @override
  String get payoutErrorMerchantUnsupported =>
      'Платежі не підтримуються, але для рахунків більше одного магазину, або без магазину.';

  @override
  String get adminPayoutManualNote =>
      'Затвердження тільки записів дебету в торговому приводі. Поточний переказ (InstaPay, Vodafone Cash або готівку) здійснюється вручну співробітниками.';

  @override
  String get adminWithdrawalApproveBody =>
      'Затвердження цього виведення. Сума вже була проведена з балансу водія, коли було створено запит.';

  @override
  String get adminWithdrawalApproved => 'Зняття, затверджений';

  @override
  String get adminWithdrawalRejected =>
      'Зняття відхилення — отримана сума повертається водієм';

  @override
  String get adminWithdrawalMarkedPaid => 'Витрата, позначена як оплачена';

  @override
  String get adminWithdrawalMarkPaid => 'Позначити оплаченим';

  @override
  String get adminWithdrawalMarkPaidBody =>
      'Зареєструйтесь, що банківський переказ було відправлено?';

  @override
  String get adminWithdrawalManualNote =>
      'Затвердження тільки авторизації переказу. Сума вже була проведена з балансу водія за запитом; розмітка оплачується тільки записи, які було відправлено банківський переказ.';

  @override
  String get adminWithdrawalRejectHint => 'Причина показана водієм';

  @override
  String get adminWithdrawalNone => 'Відсутність запитань про виведення коштів';

  @override
  String get adminPayoutReverse => 'Зворотна виплата';

  @override
  String get adminPayoutReverseHint => 'Причина показана до купця';

  @override
  String get adminPayoutReversed => 'Вимкніть зворотний зв\'язок';

  @override
  String get adminPayoutMarkedPaid => 'Оплатити, позначений як оплачено';

  @override
  String get adminPayoutMarkPaid => 'Позначити оплаченим';

  @override
  String get adminPayoutMarkPaidBody =>
      'Зареєструйтесь, що банківський переказ було відправлено?';

  @override
  String get payoutStatusReversed => 'Реверситет';

  @override
  String get cartConflictTitle => 'Вироби з іншого магазину';

  @override
  String cartConflictMessage(String merchantName) {
    return 'У вашому кошику є товари від $merchantName. Додавання цього товару очистить їх і створить новий кошик із цього магазину.';
  }

  @override
  String get cartConflictStartNew => 'Почати новий кошик';

  @override
  String get cartConflictMultiTitle => 'Додати з іншого магазину?';

  @override
  String cartConflictMultiMessage(String merchantName) {
    return 'У вашому кошику є товари від $merchantName. Ви також можете додати з цього магазину — лише 5 EGP додаткової доставки за додатковий магазин.';
  }

  @override
  String get cartConflictMultiAdd => 'Додати з іншого магазину (+5 EGP)';

  @override
  String get cartMultiStoreFeeNote =>
      '+5 EGP доставка для кожного додаткового магазину';

  @override
  String get cartOtherStoresLabel => 'Ваш кошик має предмети з інших магазинів';

  @override
  String checkoutOrdersPartialFailure(int count) {
    return 'Замовлення з $count магазини пішли через, але решта вдарив проблему. Поміщені ми на замовлення.';
  }

  @override
  String get checkoutOrdersAlreadyPlaced =>
      'Ці накази були вже розміщені. Ви знайдете їх у моїх замовленнях.';

  @override
  String get fulfillmentTypeLabel => 'Тип фульпаменту';

  @override
  String get fulfillmentTypeDelivery => 'Доставка';

  @override
  String get fulfillmentTypeShipping => 'Достава';

  @override
  String get fulfillmentTypeHelper =>
      'Магазин, який направляє суднам, ніколи не ділиться з іншими магазинами.';

  @override
  String get appSection => 'Застосунок';

  @override
  String get chooseAppLanguage => 'Виберіть мову програми';

  @override
  String get languageChangeAnytime =>
      'Ви можете змінити мову програми в будь-який час.';

  @override
  String get contactUs => 'Зв\'язатися з нами';

  @override
  String get adminDeliveryPricing => 'Ціна доставки';

  @override
  String get adminDeliveryPricingNote =>
      'Зміни застосовуються тільки для нових запитів на доставку. Задоволення вже зажадала тримати свою ціну.';

  @override
  String get adminPricingBaseFee => 'Базова плата';

  @override
  String get adminPricingPerKm => 'Пер км';

  @override
  String get adminPricingPerKg => 'За кг';

  @override
  String get adminPricingMinFee => 'Мінімальна комісія';

  @override
  String get adminPricingPriorityX => 'Пріоритетний мультиплікатор';

  @override
  String get adminPricingExpressX => 'Експрес мультиплікатор';

  @override
  String get adminPricingActive => 'Активний';

  @override
  String get adminPricingInvalid =>
      'Введіть дійсні номери. Fees: основа і мінімум до 500, на км і за кг до 50. Множники між 1 і 3.';

  @override
  String get adminPricingNotSaved =>
      'Не збережено. Ви не маєте дозволу на зміну цін на доставку.';

  @override
  String get adminPricingDisableWarning =>
      'Увімкніть це вимкнено блоки нових запитів цього типу сервісу, поки він знову вимкнено.';

  @override
  String adminPricingConfirmSample(String fare) {
    return 'Зразковий тариф на 5 км, 1 кг, стандарт: $fare';
  }

  @override
  String get adminPricingConfirmOff =>
      'Ця послуга буде відключена. Нові запити будуть заблоковані.';

  @override
  String get permShopTypesManage => 'Типи магазинів';

  @override
  String get adminPricingSaved => 'Збережені ціни';

  @override
  String get adminPricingReadOnly =>
      'Тільки адміністратори на рівні країни і власник може редагувати ціни. Ви можете переглянути їх тут.';

  @override
  String adminPricingConfirmTitle(String service) {
    return 'Зберегти ціни для $service?';
  }

  @override
  String get adminPricingConfirmNewOnly => 'Додаток до нових запитів тільки.';

  @override
  String get loginSecurityTitle => 'Логін та безпека';

  @override
  String get showSavedPassword => 'Показати мій збережений пароль';

  @override
  String get savedPasswordTitle => 'Збережений пароль';

  @override
  String get noSavedPassword =>
      'Немає пароля, що зберігається на цьому пристрої. Увімкніть логін відбитків пальців, щоб зберегти його тут.';

  @override
  String get deviceLockReason =>
      'Підтвердіть це ви з відбитком пальців або блокуванням телефону';

  @override
  String get deviceLockFailed =>
      'Чи не підтверджуйте свою ідентичність. Не було змінено.';

  @override
  String get setLoginPassword => 'Налаштування або зміна пароля входу';

  @override
  String get setLoginPasswordHint =>
      'Використовуйте цей пароль з вашим ім\'ям електронної пошти або імені користувача, щоб зареєструватися.';

  @override
  String get loginPasswordSaved =>
      'Збережено пароль. Ви можете зареєструватися в ній зараз.';

  @override
  String get changeEmail => 'Зміна електронної пошти';

  @override
  String get changeEmailHint =>
      'Ми надішлемо посилання на підтвердження нової адреси. Ваша електронна пошта тільки зміни після того, як ви відкриваєте її.';

  @override
  String get newEmailLabel => 'Нова пошта';

  @override
  String get emailChangeSent =>
      'Перевірити новий лист і відкрити посилання, щоб підтвердити зміну.';

  @override
  String get adminWorkRequests => 'Запити на роботу';

  @override
  String get workRequestsEmpty => 'Немає запитань про закінчення роботи';

  @override
  String get workRequestsEmptyApproved => 'Не затверджені заявки';

  @override
  String get workRequestsEmptyRejected => 'Немає відхилених додатків';

  @override
  String get workRequestsEmptyAll => 'Немає додатків, але';

  @override
  String get workRequestsOwnerOnly =>
      'Тільки власник може переглянути робочі запити';

  @override
  String get workRequestDetails => 'Деталі заявки';

  @override
  String get workRequestViewDetails => 'Докладніше';

  @override
  String get workRequestSubmittedAt => 'Надіслано';

  @override
  String get workRequestsTitleShort => 'Заяви';

  @override
  String get workRequestFilterType => 'Типи';

  @override
  String get workRequestRejectTitle => 'Застосувати додаток';

  @override
  String get workRequestReasonRequired => 'Причини введення необхідно';

  @override
  String get workRequestNoDocuments => 'Немає документів, що додаються';

  @override
  String get workRequestTypeAreaAdmin => 'Площа адміністратора';

  @override
  String get workRequestFieldFullName => 'Повне ім\'я';

  @override
  String get workRequestFieldService => 'Сервіси';

  @override
  String get workRequestFieldWhy => 'Чому хоче працювати з нами';

  @override
  String get workRequestDocuments => 'Документи';

  @override
  String get adminUrgentInbox => 'Потрібна увага зараз';

  @override
  String get workRequestTypeMerchant => 'Продавець';

  @override
  String get workRequestTypeProvider => 'Мерчант (послуги)';

  @override
  String get workRequestTypeDriver => 'Директор з доставки';

  @override
  String get workRequestIdCard => 'Національне посвідчення особи';

  @override
  String get workRequestViewIdCard => 'Перегляд національної ID фото';

  @override
  String get workRequestNoIdCard => 'Немає ID фото (не потрібно для продавців)';

  @override
  String get workRequestOptionalDocs => 'Додаткові документи відправлені';

  @override
  String get workRequestDrivingLicense => 'Водіння ліцензія';

  @override
  String get workRequestTradeLicense => 'Торгова ліцензія';

  @override
  String get workRequestCommercialRegister => 'Комерційний реєстр';

  @override
  String get workRequestConfirmApprove =>
      'Затвердження цього запиту? Учасник отримує цей тип облікового запису та запрошується для завантаження відповідної програми.';

  @override
  String get authOr => 'або';

  @override
  String get authContinueWithGoogle => 'Продовжити роботу з Google';

  @override
  String get authContinueWithFacebook => 'Продовжити з Facebook';

  @override
  String get authLoginIdentifierHint =>
      'Мобільний, ім\'я користувача або електронна пошта';

  @override
  String get forgotPasswordIntro =>
      'Не хвилюйтеся! Введіть вашу електронну пошту і ми надішлемо вам посилання на скидання.';

  @override
  String get forgotPasswordSendLink => 'Відправити посилання';

  @override
  String get forgotPasswordSent =>
      'Якщо цей лист зареєстрований з нами, посилання на скидання буде досягнуто протягом декількох хвилин. Перевірити папку спаму теж.';

  @override
  String get forgotPasswordEmailInvalid =>
      'Введіть адресу електронної пошти вашого облікового запису.';

  @override
  String get biometricSignInFirst =>
      'Спочатку один раз увійдіть за паролем. Після цього працюватиме вхід за відбитком пальця.';

  @override
  String forgotPasswordResendIn(int seconds) {
    return 'Отримувати $secondsй';
  }

  @override
  String get authFullNameHint => 'Повне ім\'я';

  @override
  String get authMobileHint => 'Мобільний номер';

  @override
  String get authAgreeTo => 'Я погоджуюсь з';

  @override
  String get authTermsLink => 'Умови та положення';

  @override
  String get authTermsRequired => 'Ви повинні прийняти умови для продовження.';

  @override
  String get authHaveAccount => 'У вас є обліковий запис?';

  @override
  String get authSessionExpired =>
      'Закінчується Ваше сеанс. Будь ласка, вкажіть знову.';

  @override
  String get authInvalidCredentials => 'Деталі входу в систему або пароль.';

  @override
  String get authTooManyAttempts =>
      'Занадто багато спроб. Будь ласка, спробуйте трохи пізніше.';

  @override
  String get authSignupFailed =>
      'Ми не можемо створити свій обліковий запис прямо зараз. Будь ласка, спробуйте ще раз.';

  @override
  String get authApplicantHint =>
      'Про нас Створіть обліковий запис користувача першим, потім натисніть кнопку \"Робота з нами\" у профілі, щоб застосувати.';

  @override
  String get resetPasswordTitle => 'Встановити новий пароль';

  @override
  String get resetPasswordIntro =>
      'Виберіть новий пароль для вашого облікового запису.';

  @override
  String get resetPasswordSave => 'Зберегти пароль';

  @override
  String get resetPasswordDone => 'Пароль змінено. Увійдіть із новим паролем.';

  @override
  String get resetPasswordFailed =>
      'Не можна змінити пароль. У зв\'язку може бути визначено посилання. Запитати новий.';

  @override
  String get workSvcMotorcycle => 'Мотоцикли';

  @override
  String get workSvcTukTuk => 'Тук-тюк';

  @override
  String get workSvcTricycle => 'Трицикли';

  @override
  String get workSvcCar => 'Кар\'єра';

  @override
  String get workSvcRestaurant => 'Ресторан';

  @override
  String get workSvcCafe => 'Кафе';

  @override
  String get workSvcBakery => 'Хлібобулочний';

  @override
  String get workSvcSweets => 'Солодощі';

  @override
  String get workSvcGrocery => 'Продукти';

  @override
  String get workSvcSupermarket => 'Супермаркет';

  @override
  String get workSvcFashion => 'Мода';

  @override
  String get workSvcElectronics => 'Електроніка';

  @override
  String get workSvcGeneral => 'Універсальний магазин';

  @override
  String get workSvcPlumbing => 'Сантехніка';

  @override
  String get workSvcElectrical => 'Електротехніка';

  @override
  String get workSvcCleaning => 'Чистка';

  @override
  String get workSvcHandyman => 'Рушники';

  @override
  String get workSvcCarpentry => 'Карпентрі';

  @override
  String get workSvcAcMaintenance => 'Обслуговування AC';

  @override
  String get workSvcPainting => 'Мапа';

  @override
  String get workSvcPestControl => 'Контроль шкідників';

  @override
  String get workSvcApplianceRepair => 'Ремонт побутової техніки';

  @override
  String get workSvcDoctor => 'Лікар';

  @override
  String get workSvcClinic => 'клініка';

  @override
  String get workSvcHomeServices => 'Послуги';

  @override
  String get workSvcAdvertising => 'Реклама та просування';

  @override
  String get workSvcOther => 'Інша';

  @override
  String get workWithUsTitle => 'Робота з нами';

  @override
  String get workWithUsSubtitle =>
      'Виберіть тип облікового запису та надіслати запит';

  @override
  String get workWithUsChooseService => 'Оберіть послугу';

  @override
  String get workWithUsChooseVehicle => 'Оберіть транспортний засіб';

  @override
  String get workWithUsBusinessName => 'Назва бізнесу';

  @override
  String get workWithUsFullName => 'Повне ім\'я';

  @override
  String get workWithUsIdPhoto => 'Фото документа';

  @override
  String get workWithUsRequired => 'Потрібні';

  @override
  String get workWithUsOptional => 'Додатково';

  @override
  String get workWithUsDrivingLicense => 'Ліцензування автомобіля';

  @override
  String get workWithUsTradeLicense => 'Торгова ліцензія / податкова карта';

  @override
  String get workWithUsCommercialRegister => 'Комерційний реєстр';

  @override
  String get workWithUsOptionalNote =>
      'Додаткові документи не потрібні зараз і можуть бути додані пізніше.';

  @override
  String get workWithUsSubmit => 'Надіслати запит';

  @override
  String get workWithUsReviewNote =>
      'Ваш запит буде розглянуто адміністрацією перед активацією.';

  @override
  String get workWithUsAttached => 'Прикріпити';

  @override
  String get workWithUsPendingTitle => 'Ваш запит під час розгляду';

  @override
  String get workWithUsPendingBody =>
      'Повідомляємо Вас найближчим часом, коли адміністрація вирішить.';

  @override
  String get workWithUsCancel => 'Скасування запиту';

  @override
  String get workWithUsCancelled => 'Запит скасовано.';

  @override
  String get workWithUsRejectedTitle => 'Ваш останній запит не був схвалений';

  @override
  String get workWithUsSent =>
      'Запит надіслано. Повідомляємо Вас після рецензування.';

  @override
  String get workWithUsIdRequired => 'Необхідна фото ідентифікатора.';

  @override
  String get workWithUsNameRequired => 'Введіть ім\'я підприємства.';

  @override
  String get workWithUsFullNameRequired => 'Введіть Ваше ім\'я.';

  @override
  String get workWithUsServiceRequired => 'Виберіть опцію першим.';

  @override
  String get workWithUsErrPending => 'Ви вже маєте запит на перегляд.';

  @override
  String get workWithUsErrRate =>
      'Занадто багато запитів сьогодні. Зайдіть ще завтра.';

  @override
  String get workWithUsErrUpload => 'Не завантажуйте файл. Спробуйте ще раз.';

  @override
  String get workWithUsErrNotEligible =>
      'Тільки активні рахунки клієнтів можуть надсилати цей запит.';

  @override
  String get workWithUsAreaAdminRole =>
      'Адміністратор району: ви відповідаєте за цілий район - відвідуєте магазини, реєструєте їх, показуєте їм застосунок і повідомляєте про проблеми у вашому районі. Заявка надходить до офісу, і з вами зв\'язуються напряму.';

  @override
  String get workWithUsAreaAdminRegion =>
      'Район, за який ви будете відповідати';

  @override
  String get workWithUsAreaAdminWhy => 'Чому ви хочете працювати з нами?';

  @override
  String get workWithUsAreaAdminWhyRequired =>
      'Напишіть, чому ви подаєте заявку.';

  @override
  String get workWithUsAreaAdminTermsAccept => 'Я приймаю умови ролі';

  @override
  String get workWithUsAreaAdminTermsRequired => 'Спочатку прийміть умови.';

  @override
  String get workWithUsAreaAdminTermsClosed =>
      'Прийом заявок на роль адміністратора району зараз закритий. Спробуйте пізніше.';

  @override
  String get workWithUsAreaAdminRegionRequired => 'Спочатку виберіть район.';

  @override
  String get workWithUsAreaAdminAlready => 'Ви вже адміністратор району.';

  @override
  String workWithUsRejectedReason(String reason) {
    return 'Причини: $reason';
  }

  @override
  String get workApprovedTitle => 'Привітання! Затверджено Ваш запит';

  @override
  String get workApprovedBody =>
      'Ваш обліковий запис є активним. Завантажте відповідну програму і зареєструйте з тими ж деталями.';

  @override
  String get workApprovedDownload => 'Завантажити додаток';

  @override
  String get workApprovedLater => 'Пізніше';

  @override
  String get authSignupClosedTitle => 'Відкрито нові підписи';

  @override
  String get authSignupClosedBody =>
      'Ми готові вітати нових членів. Якщо ви вже маєте обліковий запис, вкажіть нижче.';

  @override
  String get authSignupClosedGoogle =>
      'Ви також можете продовжити з Google з екрана входу.';

  @override
  String get authSignupBusy =>
      'Багато людей підписуються прямо зараз. Будь ласка, спробуйте ще кілька хвилин.';

  @override
  String get authSignupWait =>
      'Будь ласка, почекайте хвилину, після чого спробуйте знову.';

  @override
  String get linkExpiredTitle => 'Ця посилання не може бути використана';

  @override
  String get linkExpiredBody =>
      'У зв\'язку з тим, що вже використовувався посилання. Якщо ваш обліковий запис ще не активний, зареєструйтесь, і ми запропонуємо вам надсилати нове повідомлення про активацію. Для скидання пароля запитайте нове посилання скидання.';

  @override
  String get verifiedBadgeTitle => 'Верифікований значок';

  @override
  String get verifiedBadgeGranted => 'Обліковий запис перевірено';

  @override
  String get verifiedBadgeNotGranted => 'Обліковий запис не перевірено';

  @override
  String get verifiedBadgeGrant => 'Гранти перевірені значки';

  @override
  String get verifiedBadgeRevoke => 'Видалити перевірений значок';

  @override
  String get verifiedBadgeDone => 'Перевірений значок оновлений';

  @override
  String get verifiedBadgeDocsMissing => 'Обов\'язкові документи не заповнені';

  @override
  String get verifiedBadgeReviewIncomplete =>
      'Огляд облікового запису не завершено';

  @override
  String get verifiedBadgeNoPermission => 'Ви не маєте дозволу на перевірку';

  @override
  String get verifiedBadgeOwnerOnly =>
      'Тільки власник, або уповноважений адміністратор, може надати перевірку';

  @override
  String get verifiedBadgeDocIdCard => 'Національна ідентифікаційна картка';

  @override
  String get verifiedBadgeDocDrivingLicense => 'Водіння ліцензія';

  @override
  String get verifiedBadgeDocTradeLicense => 'Торгова ліцензія';

  @override
  String get verifiedBadgeDocCommercialRegister => 'Комерційний реєстр';

  @override
  String verifiedBadgeMissingDocs(String docs) {
    return 'Відсутні документи: $docs';
  }

  @override
  String get workApprovedRibbon => 'Привітання!';

  @override
  String get workApprovedLine => 'Затверджено Ваш запит.';

  @override
  String workApprovedAs(String role) {
    return 'Тепер ви можете працювати з нами як $role.';
  }

  @override
  String get workRoleDriver => 'кур\'єр з доставкою';

  @override
  String get workRoleMerchant => 'торговий центр';

  @override
  String get workRoleProvider => 'торговий центр';

  @override
  String get workApprovedDownloadDriver => 'Завантажити додаток кур\'єра';

  @override
  String get workApprovedDownloadMerchant =>
      'Завантажити додаток торгової марки';

  @override
  String get workApprovedDownloadProvider =>
      'Завантажити додаток торгової марки';

  @override
  String get saveAccountPromptTitle =>
      'Заощаджуйте цей обліковий запис на цьому пристрої?';

  @override
  String get saveAccountPromptMessage =>
      'Збереження також просить за допомогою відбитків пальців або блокування пристрою кожного разу, коли ви відкриєте додаток. Далі ви можете зареєструватися у збережених облікових записах кнопки. Ваш пароль залишається зашифрований на цьому пристрої тільки.';

  @override
  String get saveAccountNoThanks => 'Без подяки';

  @override
  String get verifiedCelebrationLine => 'Ваш обліковий запис перевірено.';

  @override
  String verifiedCelebrationAs(String role) {
    return 'Ваш обліковий запис тепер підтверджено як $role.';
  }

  @override
  String get verifiedCelebrationBodyGeneric =>
      'Ваш обліковий запис тепер перевірено.';

  @override
  String get verifiedCelebrationGreat => 'Великий';

  @override
  String get activatedCelebrationLine => 'Ваш обліковий запис є активним.';

  @override
  String get activatedCelebrationBody =>
      'Ваша електронна пошта підтверджена. Привітання DelwaqtyУВАГА!';

  @override
  String get activatedCelebrationContinue => 'Продовжити';

  @override
  String get biometricNeedsPassword =>
      'Логін відбитків пальців вимагає пароля. Ваш обліковий запис, підписаний в Google або Facebook, але не має: використовувати Забутий пароль на екрані входу, щоб встановити один, потім повернутися назад.';

  @override
  String get biometricNeedsIdentifier =>
      'Додати ім\'я користувача або номер телефону до свого профілю спочатку, після чого ввімкніть логін відбитків пальців.';

  @override
  String get adminHeroGmv => 'Всього продажів (GMV)';

  @override
  String get adminHeroAccrued => 'Надійшла (не зароблена)';

  @override
  String get adminAllActions => 'Всі дії';

  @override
  String get adminHeroDelivered => 'доставка замовлень';

  @override
  String get adminHeroAllTime => 'Весь час';

  @override
  String get opProofVisible => 'Прикріпіть зображення, яке ви побачите.';

  @override
  String get opOwnerOnly => 'Тільки власник торговця може керувати виплатами.';

  @override
  String get adminNotifUnreadTab => 'Непрочитане';

  @override
  String adminNotifUnreadCount(int count) {
    return '$count Переглянути';
  }

  @override
  String get adminNotifAllRead => 'Все спійманий';

  @override
  String get adminNavFinance => 'Фінанси';

  @override
  String get adminNavMembers => 'Члени';

  @override
  String get adminNavMore => 'Більше';

  @override
  String get savedAccountsTitle => 'Ощадні рахунки';

  @override
  String get savedAccountNeedsPassword => 'Увійти за допомогою пароля';

  @override
  String get saveAccountOffNotice =>
      'Збереження відбитків пальців на цьому телефоні. Поверніть його назад від перемикача на реєстраційну форму.';

  @override
  String get chooseSavedAccount => 'Оберіть обліковий запис';

  @override
  String get saveAccountPromptMessageV2 =>
      'Ваш логін зашифрований на цьому телефоні і відкрився з відбитком пальців. Коли ви ввійдете, цей обліковий запис залишається підписаним на цьому телефоні, поки ви не будете його видалити.';

  @override
  String get saveAccountSwitchLabel =>
      'Заощаджуйте цей обліковий запис (знайомитися з підписом)';

  @override
  String get savedAccountStaysSignedIn =>
      'Цей обліковий запис залишається підписаним на цьому телефоні. Видаліть його з збережених облікових записів, щоб виписати його.';

  @override
  String get accountRemovedPendingRevoke =>
      'Вилучено з цього телефону. Ви будете підписані на сервері, коли ви замовляєте онлайн.';

  @override
  String get fingerprintSavedAccountsOff =>
      'Збережені рахунки необхідно встановити відбитки пальців на цьому телефоні.';

  @override
  String get setPasswordPromptTitle => 'Встановити пароль';

  @override
  String get setPasswordPromptMessage =>
      'Ви увійшли через Google. Додайте пароль, щоб також входити за іменем користувача або номером телефону.';

  @override
  String get setPasswordLater => 'Пізніше';

  @override
  String get setPasswordNow => 'Налаштування пароля';

  @override
  String get signOutAllDevices => 'Ознайомитися з усіма пристроями';

  @override
  String get signOutAllDevicesConfirm =>
      'Визначте свій обліковий запис у будь-який час, включаючи цей телефон. Продовжити?';

  @override
  String get passwordSetOthersSignedOut =>
      'Комплект пароля. Зареєстровано інші пристрої.';

  @override
  String get welcomeBackLabel => 'Доброго дня,';

  @override
  String get signInWithFingerprint => 'Записатися на відбитки пальців';

  @override
  String get usePasswordInstead => 'Використовуйте пароль замість';

  @override
  String get switchAccount => 'Вимкнути рахунок';

  @override
  String get addAnotherAccount => 'Додати інший обліковий запис';

  @override
  String get removeFromThisPhone =>
      'Видалити цей обліковий запис з цього телефону';

  @override
  String get turnOnFingerprintTitle => 'Увімкніть логін відбитків пальців?';

  @override
  String get turnOnFingerprintYes => 'Так, ввімкніть';

  @override
  String get turnOnFingerprintNotNow => 'Не зараз';

  @override
  String removeSessionConfirm(String name) {
    return 'Видалити $name із цього телефону? Буде виконано вихід на цьому телефоні та на всіх інших ваших пристроях, а вхід за відбитком пальця для нього буде вимкнено.';
  }

  @override
  String get accountRemovedNotRevoked =>
      'Видаліть з цього телефону, але не можна підписатися на сервері. Для завершення сеансів на інших пристроях, вивіски та використання Вимкніть всі пристрої.';

  @override
  String get fingerprintLoginToggleTitle => 'Логін відбитків пальців';

  @override
  String get fingerprintLoginToggleSubtitle =>
      'Увійдіть до цього облікового запису на цьому телефоні за відбитком пальця.';

  @override
  String get fingerprintLoginTurnedOff =>
      'Логін відбитків пальців вимкнено. Цей телефон залишається підписаним до того, як ви ввімкнете.';

  @override
  String get adminFinanceTools => 'Фінансові інструменти';

  @override
  String get financeMerchantCommission => 'Торгова комісія';

  @override
  String get commissionSpecificAccount => 'Спеціальний рахунок';

  @override
  String get markDelivering => 'Марка, що постачається';

  @override
  String adminOrdersToday(int count) {
    return 'Замовлення сьогодні: $count';
  }

  @override
  String get adminOrderStatusUpdated => 'Статус замовлення оновлено';

  @override
  String get adminOrderMsgUnauthenticated => 'Будь ласка, вкажіть знову.';

  @override
  String get adminOrderMsgNotFound => 'Не знайдено замовлення.';

  @override
  String get adminOrderMsgForbidden =>
      'Ви не маєте дозволу на зміну цього замовлення.';

  @override
  String get adminOrderMsgInvalidStatus => 'Цей статус не є дійсним.';

  @override
  String get adminOrderMsgTerminal => 'Для цього замовлення вже закрито.';

  @override
  String get adminOrderMsgCompletionFlow =>
      'Доставка здійснюється за допомогою купця або водія, не звідси.';

  @override
  String get adminOrderMsgInvalidTransition =>
      'Цей порядок не може переходити до цього стану.';

  @override
  String get adminOrderMsgDriverRequired => 'Призначте водія першим.';

  @override
  String get adminOrderMsgAssignedFlow =>
      'Цей порядок здійснюється через його пов\'язану доставку.';

  @override
  String get adminDeliveryCancelTitle => 'Скасувати доставку';

  @override
  String get adminOrderMsgReasonRequired => 'Введіть причину першим.';

  @override
  String get adminDeliveryMsgLinkedToOrder =>
      'Ця доставка належить до замовлення. Змінити його з замовлення.';

  @override
  String get adminDeliveryMsgNotDelivery => 'Це не доставка.';

  @override
  String get adminDeliveryMsgProofRequired =>
      'Доставка вимагає підтвердження фото або зібраної готівки першим.';

  @override
  String get adminDeliveryMsgPaymentSettled =>
      'Ця доставка вже оплачена. Скасуйте його з замовлення, щоб він був повернений.';

  @override
  String get adminDeliveryMsgInCustody =>
      'Товари з водієм. Це інцидент, не анулювати.';

  @override
  String get adminOrderMsgNotCancellable =>
      'Цей порядок не може бути скасований.';

  @override
  String get adminOrderMsgOutForDelivery =>
      'Замовити доставку і не можна скасувати.';

  @override
  String get adminOrderCancelConfirmTitle => 'Скасувати це замовлення?';

  @override
  String get adminOrderCancelConfirmBody =>
      'Якщо клієнт уже оплатив, сума повертається в його гаманець. Товар повертається на склад. Цю дію не можна скасувати.';

  @override
  String get adminOrderKeepOrder => 'Залишити замовлення';

  @override
  String adminActiveOrdersBadge(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count активних замовлень',
      many: '$count активних замовлень',
      few: '$count активні замовлення',
      one: '$count активне замовлення',
      zero: 'Немає активних замовлень',
    );
    return '$_temp0';
  }

  @override
  String adminPendingMerchantsBadge(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count продавців на перевірці',
      many: '$count продавців на перевірці',
      few: '$count продавці на перевірці',
      one: '$count продавець на перевірці',
      zero: 'Немає продавців на перевірці',
    );
    return '$_temp0';
  }

  @override
  String get homeSearchPill => 'Пошук';

  @override
  String get homeSearchHint => 'Пошук продуктів, ринків ...';

  @override
  String get homeSearchRecentTitle => 'Недавній пошук';

  @override
  String get homeSearchRecentClear => 'Прозорий';

  @override
  String get homeSearchSuggestTitle => 'Сугести';

  @override
  String get homeSearchSectionCategories => 'Категорії';

  @override
  String get homeSearchSectionMerchants => 'Магазини та послуги';

  @override
  String get homeSearchRemoveRecent => 'Видалити з історії';

  @override
  String get homeLocationCollapse => 'Місцеположення';

  @override
  String get homeLocationShow => 'Показати своє місце';

  @override
  String get homeSuggestRestaurants => 'Ресторани біля тебе';

  @override
  String get homeSuggestSupermarkets => 'Супермаркети';

  @override
  String get homeSuggestFruitVeg => 'Фрукти та вегетаріанство';

  @override
  String homeAreYouIn(String village) {
    return 'Ви в $village?';
  }

  @override
  String get homeAreaSaved => 'Зберігаємо вашу область';

  @override
  String get homeChange => 'Змінити';

  @override
  String get homeChooseAnotherArea => 'Виберіть іншу площу';

  @override
  String get homeDismiss => 'Протидія';

  @override
  String get homeCloseSearch => 'Закрити пошук';

  @override
  String get homeYourLocation => 'Ваше місце';

  @override
  String get homeSearchSeeAll => 'Переглянути всі результати';

  @override
  String get orderChatWithStore => 'Чат з магазином';

  @override
  String get orderChatWithDriver => 'Чат з водієм';

  @override
  String get orderChatClosedMerchant =>
      'Магазин закрив цей чат. Ви все ще можете прочитати його.';

  @override
  String get orderChatClosedDriver =>
      'Водій закрив цей чат. Ви все ще можете прочитати його.';

  @override
  String get orderChatClosedAdmin =>
      'Закрили цей чат. Ви все ще можете прочитати його.';

  @override
  String get orderChatClosedRated =>
      'Чат закрито: замовлення доставлено й оцінено.';

  @override
  String get orderChatClosedAuto => 'Закрийте автоматично після одного дня.';

  @override
  String get orderChatClosedCancelled =>
      'Закрило чат, тому що замовлення було скасовано.';

  @override
  String get orderChatRate => 'Оцініть цей чат';

  @override
  String get orderChatRatedThanks => 'Дякую за ваш рейтинг.';

  @override
  String get orderChatComplain => 'Повідомити про проблему';

  @override
  String get orderChatComplainSent =>
      'Ваше повідомлення було надіслано команді.';

  @override
  String get orderChatCategoryConduct => 'Непристойна поведінка в чаті';

  @override
  String get orderChatCategoryNotAsExpected => 'Замовлення не в очікуванні';

  @override
  String get orderChatErrNotActive =>
      'Відкриваємо один раз магазин, що підтверджує Ваше замовлення.';

  @override
  String get orderChatErrClosed => 'Цей чат закритий.';

  @override
  String get orderChatErrForbidden => 'Ви не можете використовувати цей чат.';

  @override
  String get orderChatErrNoDriver => 'Ні водій присвоюється такому замовленню.';

  @override
  String get orderChatErrAlreadyClosed => 'Цей чат вже закритий.';

  @override
  String get orderChatErrAlreadyComplained => 'Ви вже повідомляли цей чат.';

  @override
  String get orderChatErrInvalidCategory =>
      'Будь ласка, оберіть дійсний тип звіту.';

  @override
  String get orderChatErrInvalidRating => 'Будь ласка, оберіть 1 до 5 зірок.';

  @override
  String get orderChatErrNotRateable =>
      'Ви можете оцінити чат після того, як замовлення доставлено.';

  @override
  String get orderChatCloseConfirm =>
      'Закрийте цей чат? Не можна надсилати нові повідомлення, але все ще можна прочитати його.';

  @override
  String get checkoutPinHint =>
      'Пиріг доставки залишається в пункті карти. Використовуйте кнопку на карті, щоб перемістити її.';

  @override
  String get quickRateTitle => 'Яким був Ваш останній порядок?';

  @override
  String get quickRateLater => 'Не зараз';

  @override
  String quickRateStarLabel(int n) {
    return '$n 5 зірок';
  }

  @override
  String get orderChatClose => 'Закрити чат';

  @override
  String get orderChatWithCustomer => 'Чат з замовником';

  @override
  String get earningsToday => 'Сьогодні';

  @override
  String get dailyTargetSet => 'Встановити ціль';

  @override
  String get dailyTargetEditButton => 'Редагувати цілі';

  @override
  String get dailyTargetEdit => 'Щоденне призначення';

  @override
  String get dailyTargetReached => 'Досягнення цілі. Чудова робота!';

  @override
  String dailyTargetProgress(String earned, String target) {
    return '$earned з $target';
  }

  @override
  String get problemRadarTitle => 'Проблемний радіолокатор';

  @override
  String get problemRadarOwnerOnly => 'Цей екран для власника тільки.';

  @override
  String get problemRadarAllClear => 'Всі прозорі';

  @override
  String get problemRadarOverallGreen => 'Все виглядає дрібно';

  @override
  String get problemRadarOverallAmber => 'Потрібна увага';

  @override
  String get problemRadarOverallRed => 'Хтось зламаний';

  @override
  String get problemRadarLevelGreen => 'OK';

  @override
  String get problemRadarLevelAmber => 'Спостереження';

  @override
  String get problemRadarLevelRed => 'Проблема';

  @override
  String get problemRadarWindow15 => '15 хв';

  @override
  String get problemRadarWindow60 => '1 час';

  @override
  String get problemRadarWindow1440 => '1 час';

  @override
  String get problemRadarFilterAll => 'Всі';

  @override
  String get problemRadarClassCode => 'Коди';

  @override
  String get problemRadarClassOps => 'Операції';

  @override
  String get problemRadarClassUx => 'Дизайн';

  @override
  String problemRadarWhere(String where) {
    return 'Де: $where';
  }

  @override
  String get problemRadarSuggested => 'ЗАГАЛЬНА ДІЯ';

  @override
  String problemRadarTrend(String delta) {
    return '$delta проти попереднього періоду';
  }

  @override
  String get problemRadarDetailsTitle => 'Детальніше';

  @override
  String problemRadarAgeMinutes(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n хвилин',
      many: '$n хвилин',
      few: '$n хвилини',
      one: '$n хвилина',
    );
    return '$_temp0';
  }

  @override
  String problemRadarAgeHours(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n годин',
      many: '$n годин',
      few: '$n години',
      one: '$n година',
    );
    return '$_temp0';
  }

  @override
  String problemRadarAgeDays(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n днів',
      many: '$n днів',
      few: '$n дні',
      one: '$n день',
    );
    return '$_temp0';
  }

  @override
  String get problemRadarStatusPending => 'В очікуванні';

  @override
  String get problemRadarStatusConfirmed => 'Підтверджений';

  @override
  String get problemRadarStatusPreparing => 'Підготовка';

  @override
  String get problemRadarStatusReady => 'Готово';

  @override
  String get problemRadarStatusDelivering => 'На шляху';

  @override
  String get problemRadarStatusDelivered => 'Доставлено';

  @override
  String get problemRadarStatusFailed => 'Не вдалося';

  @override
  String get problemRadarStatusSent => 'Сент';

  @override
  String get problemRadarStatusLocked => 'Замкнені';

  @override
  String get problemRadarStatusExpired => 'Очікується';

  @override
  String get problemRadarStatusWithinAllowance => 'У межах ліміту';

  @override
  String get problemRadarStatusOverAllowance => 'Надходженням';

  @override
  String get problemRadarWhereMerchantConfirm =>
      'Замовлення: очікування торговця для підтвердження';

  @override
  String get problemRadarWhereDispatch => 'Дискапт: знайти драйвера';

  @override
  String get problemRadarWhereRedispatch => 'Дискапт: відправка знову';

  @override
  String get problemRadarWherePreparing => 'Замовлення: підготовка';

  @override
  String get problemRadarWhereInTransit => 'Доставка: на шляху';

  @override
  String get problemRadarWhereCashCollection => 'Доставка: збір готівки';

  @override
  String get problemRadarWhereTopupReview => 'Wallet: огляд вершини';

  @override
  String get problemRadarWhereDriverDelay => 'Доставка: затримка водія';

  @override
  String get problemRadarWherePush => 'Повідомлення: поштовх';

  @override
  String get problemRadarWherePayment => 'Виїзд: оплата';

  @override
  String get problemRadarWhereVerifyOtp => 'Ввійти: перевірка коду';

  @override
  String get problemRadarWhereOtpSent => 'Вхід: код відправлено';

  @override
  String get problemRadarNoRows => 'Ніщо не показувати цей сигнал.';

  @override
  String problemRadarRef(String ref) {
    return '#$ref';
  }

  @override
  String get problemRadarRules => 'Правила та пороги';

  @override
  String get problemRadarThresholdAmber => 'Amber з';

  @override
  String get problemRadarThresholdRed => 'Червоний з';

  @override
  String get problemRadarRuleEnabled => 'Показати цей сигнал';

  @override
  String get problemRadarClassLabel => 'Класика';

  @override
  String get problemRadarActionEn => 'Запропоновані дії (англійська)';

  @override
  String get problemRadarActionAr => 'Надувна дія (арабська)';

  @override
  String get problemRadarSaved => 'Збережено';

  @override
  String get problemRadarInvalidThreshold =>
      'Червоний повинен бути принаймні бурштиновим значенням.';

  @override
  String get problemRadarSignalOrderPendingUnconfirmed =>
      'Замовлення чекаю на торговий';

  @override
  String get problemRadarSignalOrderReadyNoDriver =>
      'Готові замовлення без водія';

  @override
  String get problemRadarSignalOrderDispatchFailed => 'Не вдалося';

  @override
  String get problemRadarSignalOrderPrepLate =>
      'Підготовка до відповідальності';

  @override
  String get problemRadarSignalOrderDeliveryLate => 'Гарячі поставки';

  @override
  String get problemRadarSignalMerchantUnanswered => 'Не відповідаючи';

  @override
  String get problemRadarSignalCashNotCollected => 'Готівка не збирається';

  @override
  String get problemRadarSignalTopupPendingLong => 'Топ-ups чекає огляд';

  @override
  String get problemRadarSignalDriverDelays => 'Звіти про затримку водіїв';

  @override
  String get problemRadarSignalPushFailed => 'Відхилені повідомлення';

  @override
  String get problemRadarSignalPaymentFailed => 'Невдалі платежі';

  @override
  String get problemRadarSignalOtpLockouts =>
      'Заблоковано тарифний план OTP Bank';

  @override
  String get problemRadarSignalOtpExpiredUnverified => 'Коди невикористані';

  @override
  String get orderAgain => 'Замовити ще раз';

  @override
  String get orderAgainClosed =>
      'Цей магазин закривається прямо зараз. Спробуйте ще раз, коли він відкриває.';

  @override
  String get orderAgainNoneAvailable => 'Ці елементи не доступні прямо зараз.';

  @override
  String orderAgainSomeUnavailable(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count товарів не додано: вони недоступні або потребують вибору на своїх сторінках.',
      many:
          '$count товарів не додано: вони недоступні або потребують вибору на своїх сторінках.',
      few:
          '$count товари не додано: вони недоступні або потребують вибору на своїх сторінках.',
      one:
          '$count товар не додано: він недоступний або потребує вибору на своїй сторінці.',
    );
    return '$_temp0';
  }

  @override
  String get directTitle => 'Пряма передача';

  @override
  String get directMethods => 'Методи оплати клієнтів';

  @override
  String get directEnable => 'Приймання прямих переказів';

  @override
  String get directExplain =>
      'Клієнти оплачують свій магазин безпосередньо. Ви оплачуєте платформу повну вартість доставки, оплачується щомісяця після підтвердження власника. Ці дані не залишають байдужими.';

  @override
  String get directAdd => 'Додати спосіб оплати';

  @override
  String get directPayee => 'Отримання номеру або адреси InstaPay';

  @override
  String get directLabel => 'Етикетка (за бажанням)';

  @override
  String get directWallet => 'Мобільний гаманець';

  @override
  String get directInsta => 'Інсталяція';

  @override
  String get directEmpty => 'Немає способів оплати';

  @override
  String get directEmptyHelp =>
      'Додайте до 3 способів, після чого ввімкніть прямі перекази, коли платформа робить їх доступними.';

  @override
  String get directError =>
      'Ця дія не може бути завершена. Відновити і спробувати знову.';

  @override
  String get directNotLive =>
      'Прямі перекази не доступні. Збережені способи оплати.';

  @override
  String get directNeedMethod => 'Додати метод оплати першим.';

  @override
  String get directInvalid =>
      'Перевірте дані. Для адреси отримувача використовуйте 3–80 латинських літер, цифр, пробілів або @ . _ + -.';

  @override
  String get directLimit => 'Ви можете зберегти до 3 способів оплати.';

  @override
  String get directRate => 'Занадто багато змін. Спробуйте ще раз.';

  @override
  String get directDuplicate => 'Цей спосіб оплати вже збережено.';

  @override
  String get directSaved => 'Збережено';

  @override
  String get directRemove => 'Видалити спосіб оплати?';

  @override
  String get directRemoveHelp =>
      'Виконуючи замовлення, виконайте свої оригінальні деталі отримання.';

  @override
  String get directDues => 'Збори за доставку до сплати';

  @override
  String get directDuesHelp =>
      'Повна комісія з доставки для виконаних оперативно-транспортних замовлень. Розмітка платежу не оплачує її до моменту підтвердження власника. Останні 200 записів.';

  @override
  String get directDuesEmpty => 'Зборів за доставку до сплати ще немає';

  @override
  String get directDueOpen => 'Оплата за рахунок';

  @override
  String get directDueMarked => 'Очікується підтвердження власника';

  @override
  String get directDueSettled => 'Розраховано';

  @override
  String get directDueWaived => 'Вуаєрист';

  @override
  String get directDisputed => 'Огляд власника';

  @override
  String get directDueDate => 'За датою';

  @override
  String get directMarkDue => 'Я оплачу платформу';

  @override
  String get directMarkDueConfirm =>
      'Підтвердіть тільки після того, як ви сплачуєте платформу. Власник перевірить передачу.';

  @override
  String get directAwaitQuote => 'Очікується на оплату доставки';

  @override
  String get directAwaitDriver => 'Очікується водієм, щоб прийняти';

  @override
  String get directAcceptTotal => 'Плата за приймання і сума';

  @override
  String get directPay => 'Трансфер в магазин';

  @override
  String get directMarkPaid => 'Я перерахував повну суму';

  @override
  String get directMarkPaidHelp =>
      'Підтверджувати, що після здійснення переказу вдасться у додатку оплати. Це не робить переказу для вас.';

  @override
  String get directPaidMarked =>
      'Повідомленя про передачу. Очікується магазину, щоб підтвердити отримання.';

  @override
  String get directConfirmed => 'Магазин підтверджено квитанцією';

  @override
  String get directClosed => 'Закрити без підтвердженого платежу';

  @override
  String get directCancelledPaid =>
      'Замовлення скасовано. Якщо ви передаєте будь-яку суму, зв\'яжіться з магазином для прямого повернення коштів.';

  @override
  String get directFee => 'Вартість доставки';

  @override
  String get directPropose => 'Плата за доставку';

  @override
  String get directReceived => 'Я отримав повну суму';

  @override
  String get directNotReceived => 'Оплата не отримано';

  @override
  String get directNotReceivedHelp =>
      'Відкриваємо спору для власника. Не застосуйте штраф.';

  @override
  String get directQuoteExpiry => 'Пропозиція закінчується';

  @override
  String get directConfirmDeadline => 'Термін підтвердження';

  @override
  String get directExpired =>
      'Пропозиція завершена або змінена. Рефреш до продовження.';

  @override
  String get directDecline => 'Оформити пропозицію';

  @override
  String get directAcceptFee => 'Плата за доставку';

  @override
  String get directInactive =>
      'Немає потоку прямих переказів для цього замовлення';

  @override
  String get directUnknown =>
      'Статус оплати недоступний. Оновіть, перш ніж діяти.';

  @override
  String get directNoOffers => 'Відсутність прямих трансферних замовлень';

  @override
  String get directDriverQueue => 'Плата за доставку магазинів';

  @override
  String get directReceivedHelp =>
      'Підтвердіть тільки після повного переказу, з\'являється в особистому кабінеті. Повідомляємо про те, що клієнт не є доказом отримання.';

  @override
  String get directAcceptHelp =>
      'Замки, що відображаються, і сумарно. Передача тільки після прийняття.';

  @override
  String get directDriverHelp =>
      'Прийняття фіксує цей збір доставки. Покупець зобов\'язує платформу повну комісію доставки на замовлення прямого перевантаження.';

  @override
  String get directFeeInvalid =>
      'Введіть негативну суму до 2 десятків. Сервер перевіряє ліміти власника.';

  @override
  String get directWaiting => 'Очікується на наступний крок';

  @override
  String get directCancelled =>
      'Безпосередня передача, тому що замовлення було скасовано.';

  @override
  String get directFeeBounds =>
      'Плата за доставку здійснюється за межі власника. Запитайте підтримку дозволеного діапазону.';

  @override
  String get directNoDriver =>
      'Водій повинен бути призначений перед отриманням винагороди.';

  @override
  String get directLimitsMissing =>
      'Власник не встановлює ліміти оплати доставки.';

  @override
  String directExpiresIn(String time) {
    return 'Закінчується в $time хв';
  }

  @override
  String directDeadlineIn(String time) {
    return 'Підтвердження квитанції в межах $time пн';
  }

  @override
  String get directTimeExpired => 'Очікується. Refresh для останнього стану.';

  @override
  String get directDriverOffer => 'Магазин пропонує цю послугу доставки';

  @override
  String get directDuesShort => 'Збори до сплати';

  @override
  String get directCustomerExplain =>
      'Ви оплачуєте магазин безпосередньо після прийняття оплати доставки та загальної суми. Немає грошей автоматично передається.';

  @override
  String get directOffersShort => 'Доставка пропозицій';

  @override
  String get podTitle => 'Доставка доказом';

  @override
  String get podNoCode => 'Не можна використовувати код доставки?';

  @override
  String get podPhoto => 'Зробіть доставку фото';

  @override
  String get podPhotoHint =>
      'Фотографія посилки в пункті доставки. Уникайте осіб, ідентифікацій та приватних документів.';

  @override
  String get podReason => 'Чому не було використаного коду?';

  @override
  String get podAbsent => 'Відсутність клієнтів';

  @override
  String get podCodeFailed => 'Код не працює';

  @override
  String get podOther => 'Інші причини';

  @override
  String get podReasonText => 'Коротке пояснення';

  @override
  String get podFlag =>
      'Це завершення буде позначено для перегляду. Збір готівки залишається окремим кроком.';

  @override
  String get podSubmit => 'Повне фото';

  @override
  String get podRetryPhoto => 'Закупівля фото';

  @override
  String get podReady => 'Фото готовності';

  @override
  String get podError =>
      'Не зберігайте докази доставки. Ваша доставка не була підтверджена. Спробуйте ще раз.';

  @override
  String get podInvalidPhoto =>
      'Використовуйте зображення JPEG, PNG або WebP під 10 Мб.';

  @override
  String get podReasonRequired =>
      'Виберіть причину, або напишіть 3–300 символів.';

  @override
  String get podCode => 'У комплекті з перевіреним кодом';

  @override
  String get podFallback => 'Передача фото без коду. Потрібні відгуки.';

  @override
  String get podUnknown => 'Немає перевірених доказів, записаних';

  @override
  String get podViewPhoto => 'Перегляд доставки фото';

  @override
  String get podReadError => 'Дозволити доставку не можна. птиця.';

  @override
  String get podPhotoError =>
      'Чи не варто навантажувати фото. Закрийте і відкрийте його знову.';

  @override
  String get podCustomerDone => 'Підтвердження фото';

  @override
  String get podCameraDenied =>
      'Дозволити доступ камери в налаштуваннях вашого пристрою, потім спробуйте знову.';

  @override
  String get podWrongState =>
      'Ця доставка більше не триває. Зайдіть і освіжайте.';

  @override
  String get podNotAssigned =>
      'Ця доставка не призначена для вас. Зайдіть і освіжайте.';

  @override
  String get podDisabledHint =>
      'Візьміть фото і оберіть причину, щоб увімкнути завершення.';

  @override
  String get adminOwnerOnly =>
      'Тільки власник облікового запису може це зробити зараз.';

  @override
  String get walletTitle => 'Комісія';

  @override
  String get walletOwed => 'Ви замовляєте платформу';

  @override
  String get walletAvailable => 'Доступно';

  @override
  String get walletAvailableUnknown => 'Не доступний ще';

  @override
  String get walletDues => 'Ви ов';

  @override
  String walletDuesLine(String amount) {
    return 'Ви ов $amount';
  }

  @override
  String get walletDuesUnknown => 'Не заключно';

  @override
  String get walletCompensations => 'Компенсація';

  @override
  String get walletPrepaidCredit => 'Кредитний кредит';

  @override
  String get walletCredit => 'Ваш кредит';

  @override
  String get walletSettled => 'Боргів немає';

  @override
  String get walletStateGrace =>
      'Сплачуйте за пільговий період, щоб тримати замовлення.';

  @override
  String get walletStateWarning =>
      'Ваш магазин буде найближчим часом, якщо ви готуєте.';

  @override
  String get walletStateLocked =>
      'Ваш магазин закритий для нових замовлень, поки ви не зберетесь. Накази вже в процесі роботи все ще закінчуються.';

  @override
  String walletGraceEnds(String date) {
    return 'Оплатити перед $date';
  }

  @override
  String walletDebtCap(String amount) {
    return 'Закрийте автоматично $amount вуаєрист';
  }

  @override
  String get walletTopupAction => 'Я надіслав у верхній частині';

  @override
  String get walletTopupHelp =>
      'Відправте суму на платформу, потім покажіть нам суму та посилання на вашу передачу. Платформа перевіряє її та зараховує ваш рахунок.';

  @override
  String get walletTopupHelpNoDestination =>
      'Вже відправлено топ-ап? Повідомте нам про кількість і вашу передачу посилання тут. Платформа перевіряє її та зараховує ваш рахунок. Відправте нові вершини тільки після показу реквізитів платежу.';

  @override
  String get walletTopupAmount => 'Сума';

  @override
  String get walletTopupRef => 'Довідкова інформація';

  @override
  String get walletTopupSent =>
      'Відправлення замовлення відправлено. Після розгляду буде зараховано.';

  @override
  String get walletTopupPending => 'Очікується на огляд';

  @override
  String get walletTopupApproved => 'Кредит';

  @override
  String get walletTopupRejected => 'Відхилено';

  @override
  String get commissionTopupsTitle => 'Поповнення комісії';

  @override
  String get commissionTopupsEmpty => 'Без комісійних топ-ups тут';

  @override
  String get commissionTopupApproveTitle => 'Затвердження топ-ап';

  @override
  String get commissionTopupRejectTitle => 'Зменшення топ-ап';

  @override
  String commissionTopupRequestedLine(Object amount, Object symbol) {
    return 'Заява: $amount $symbol';
  }

  @override
  String get commissionTopupCreditedAmount => 'Кредитна сума';

  @override
  String get commissionTopupReason => 'Причина';

  @override
  String get commissionTopupReasonHint =>
      'Потрібні при зарахуванні менше або відхиленні';

  @override
  String get commissionTopupReasonRequired =>
      'Додати причину при зарахуванні менше або відхиленні';

  @override
  String commissionTopupReasonLine(Object reason) {
    return 'Примітка: $reason';
  }

  @override
  String get commissionTopupReplyAttach =>
      'Прикріпіть відповідь скріншот (необов\'язково)';

  @override
  String get commissionTopupReplyChange => 'Зміна відповіді Знімок';

  @override
  String commissionTopupCreditedOf(
    Object credited,
    Object requested,
    Object symbol,
  ) {
    return 'Кредит $credited з $requested $symbol';
  }

  @override
  String commissionTopupPriorClaims(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Той самий номер уже використовувався в $count раніше перевірених запитах',
      many:
          'Той самий номер уже використовувався в $count раніше перевірених запитах',
      few:
          'Той самий номер уже використовувався в $count раніше перевірених запитах',
      one:
          'Той самий номер уже використовувався в $count раніше перевіреному запиті',
    );
    return '$_temp0';
  }

  @override
  String get commissionTopupProofView => 'Перегляд доказів';

  @override
  String get commissionTopupProofTitle => 'Проф.';

  @override
  String get commissionTopupCreditScale =>
      'Використовуйте в більшості 2 десятків.';

  @override
  String get commissionTopupCreditTooHigh =>
      'Кредит не може бути більше, ніж за заявленою сумою.';

  @override
  String get commissionTopupErrInvalidAmount =>
      'Вказана сума не діє. Перевірити його і спробувати знову.';

  @override
  String get commissionTopupErrReasonRequired => 'Додати причину першим.';

  @override
  String get commissionTopupErrInvalidProof =>
      'Знімок екрана відповідь не може бути перевірений. Прикріпіть його знову.';

  @override
  String get commissionTopupErrForbidden =>
      'Ви не можете переглянути цей запит.';

  @override
  String get commissionTopupReplyView => 'Переглянути відповідь';

  @override
  String get commissionTopupSaved => 'Огляд збережений';

  @override
  String get commissionTopupConfirmTitle => 'Підтвердити відгук';

  @override
  String commissionTopupConfirmShop(Object name) {
    return 'Магазини: $name';
  }

  @override
  String commissionTopupConfirmRef(Object reference) {
    return 'Довідник: $reference';
  }

  @override
  String commissionTopupConfirmRequested(Object requested, Object symbol) {
    return 'Заява: $requested $symbol';
  }

  @override
  String commissionTopupConfirmCredit(Object credited, Object symbol) {
    return 'Кредит в магазин: $credited $symbol';
  }

  @override
  String commissionTopupConfirmCreditLower(Object credited, Object symbol) {
    return 'Кредит в магазин: $credited $symbol (без запиту)';
  }

  @override
  String get commissionTopupConfirmRejectNote => 'Відхилення від цієї вершини';

  @override
  String get commissionTopupProofFailed =>
      'Не вдалося відкрити докази. Спробуйте ще раз.';

  @override
  String commissionTopupFailed(Object code) {
    return 'Перевірка не вдалася ($code)';
  }

  @override
  String get walletTopupsTitle => 'Топ-ап запитів';

  @override
  String walletTopupCreditedOf(Object credited, Object requested) {
    return 'Кредит $credited за запитом $requested';
  }

  @override
  String walletTopupReason(Object reason) {
    return 'Примітка: $reason';
  }

  @override
  String get walletTopupViewReply => 'Переглянути відповідь';

  @override
  String get walletTopupReplyUnavailable => 'Не вдалося відкрити відповідь';

  @override
  String get walletLedgerTitle => 'Історія рахунків';

  @override
  String get walletLedgerEmpty => 'Немає записів';

  @override
  String get walletKindTopup => 'Топ-ап';

  @override
  String get walletKindCommission => 'Замовити комісію';

  @override
  String get walletKindDelivery => 'Комісія з доставки';

  @override
  String get walletKindReversal => 'Комісія повернула';

  @override
  String get walletKindAdjust => 'Регулювання';

  @override
  String get walletLocked =>
      'Ваш магазин заблоковано, тому що комісійний рахунок передається.';

  @override
  String get walletDebt =>
      'Очистити обліковий запис комісії перед тим, як змінити це.';

  @override
  String get handoffConfirm => 'Я надаю плату за доставку';

  @override
  String get handoffConfirmDriver => 'Я отримав плату за доставку';

  @override
  String get handoffConfirmBody =>
      'Підтвердіть тільки, коли гроші змінилися руки.';

  @override
  String get handoffComplain => 'Повідомити про проблему';

  @override
  String get handoffReasonHint => 'Що пішов неправильно?';

  @override
  String get handoffDone => 'Збережено';

  @override
  String get handoffComplaintSent => 'Звіт, надісланий на платформу.';

  @override
  String get handoffUnderReview => 'Звіт надіслано. Платформа переглядає її.';

  @override
  String get handoffWaitingOther =>
      'Ви підтверджуєте. Зачекайте другу сторону, щоб підтвердити.';

  @override
  String get handoffAwaitDriver =>
      'Очікується за Вас: підтвердження того, як продавець оплачував Вам плату за доставку.';

  @override
  String get handoffAwaitMerchant =>
      'Очікується за Вас: підтвердження того, як ви оплачуєте водію, плата за доставку.';

  @override
  String get handoffLoadFailed =>
      'Не дозволяйте підтвердження оплати доставки.';

  @override
  String get handoffErrNotFound => 'Цей запис винагороди не знайдено.';

  @override
  String get handoffErrState =>
      'Цей запис винагороди вже змінився. Переглянути останнє повідомлення';

  @override
  String get handoffReasonShort => 'Принаймні 3 символи.';

  @override
  String handoffShopLabel(String shop) {
    return 'Магазини: $shop';
  }

  @override
  String get handoffScopeUnknown =>
      'Оновлено підтвердження оплати доставки. Порада в даний момент.';

  @override
  String get walletAmountInvalid =>
      'Введіть суму понад нуль, наприклад 200 або 150.50.';

  @override
  String get walletErrPending =>
      'У вас вже є кілька запитів, які очікують. Оцініть відгук першим.';

  @override
  String get walletErrProof => 'Прикріплений доказ не діє.';

  @override
  String get walletErrNoMerchant =>
      'Не знайдено магазину для цього облікового запису.';

  @override
  String get walletAccountInstapay => 'Інсталяція';

  @override
  String get walletAccountVodafone => 'Альфа Готівка';

  @override
  String get walletAccountsUnavailable =>
      'Платіжні реквізити недоступні. Потягніть, щоб оновити.';

  @override
  String get walletErrKeyStore =>
      'Не вдалося зберегти цей запит безпечно на цьому пристрої, тому нічого не було відправлено. Безкоштовне зберігання і спробуйте ще раз.';

  @override
  String get walletPayeeCopy => 'Контакти';

  @override
  String get walletPayeeCopied => 'Сперма';

  @override
  String get walletGraceNeutral =>
      'Сплачуйте суму, яку ви замовляєте, щоб зберегти свій магазин відкритим.';

  @override
  String get merchantRemoved => 'Зняття дробу';

  @override
  String get complaintDelete => 'Видаляє скаргу';

  @override
  String get complaintDeleteConfirmTitle => 'Видаліть цю скаргу?';

  @override
  String get complaintDeleteConfirmBody =>
      'Скарга та її повідомлення будуть видалені для хорошого. Заповнений чат або санкція залишається, але більше не пов\'язаний з ним.';

  @override
  String get complaintDeleted => 'Скарга видалена';

  @override
  String get complaintDeleteFailed =>
      'Не можна видалити скаргу. Будь ласка, спробуйте ще раз.';

  @override
  String get complaintStatusSaved => 'Статус оновлений';

  @override
  String get complaintNoteAdded => 'Примітка додано';

  @override
  String get complaintDeleteNoPermission =>
      'Ви не маєте дозволу на видалення цієї скарги.';

  @override
  String get complaintDecisionLabel => 'Рішення для замовника';

  @override
  String get complaintDecisionHint =>
      'Клієнт бачить цей текст. Внутрішня адмін примітки залишаються приватними.';

  @override
  String get complaintResolutionNote => 'Редакція';

  @override
  String get complaintUnderReview => 'На розгляді';

  @override
  String get myRolesTitle => 'Ваші акаунти';

  @override
  String get myRolesExplain =>
      'Ви можете використовувати Delwaqty в більш ніж один спосіб з тим самим логіном. Щоб перейти, відкрийте інші Delwaqty Застосунок і вивіска в одному обліковому записі.';

  @override
  String get myRolesSignInWith => 'Підписатися на:';

  @override
  String get myRolesMainAccount => 'Це ваш головний обліковий запис';

  @override
  String myRolesOpenApp(String app) {
    return 'Відкрити застосунок $app';
  }

  @override
  String get myRolesAppCustomer => 'Delwaqty';

  @override
  String get myRolesAppDriver => 'Delwaqty Поповнення';

  @override
  String get myRolesAppProvider => 'Продавець Delwaqty';

  @override
  String myRolesOpenAppStore(String app) {
    return 'Відкриваємо $app додаток. У Вашому магазині є панель інструментів.';
  }

  @override
  String get permMemberView => 'Дивитися учасників';

  @override
  String get permMemberViewTimeline => 'Переглянути історію учасника';

  @override
  String get permMemberViewComplaints => 'Дивитися скарги учасника';

  @override
  String get permMemberViewDocuments => 'Переглянути документи учасника';

  @override
  String get permMemberViewLocation => 'Побачити розташування учасника';

  @override
  String get permMemberViewChatHistory => 'Прочитати чати учасника';

  @override
  String get permMemberWarn => 'Війни членів';

  @override
  String get permMemberRestrict => 'Обмеження членів';

  @override
  String get permMemberSuspend => 'Суспенд членів';

  @override
  String get permMemberModerate => 'Запити учасників';

  @override
  String get permMemberBan => 'Банкомати';

  @override
  String get permMemberDelete => 'Вилучення членів';

  @override
  String get permOrderView => 'Дивитися замовлення';

  @override
  String get permOrderManage => 'Управління замовленнями';

  @override
  String get permOrderDispatch => 'Відправити замовлення на драйвери';

  @override
  String get permOrderCancel => 'Скасування замовлень';

  @override
  String get permMerchantView => 'Дивитися торговці';

  @override
  String get permMerchantEdit => 'Редагування продавців';

  @override
  String get permMerchantApprove => 'Затвердження продавців';

  @override
  String get permMerchantSuspend => 'Підвісні торговці';

  @override
  String get permPharmacyLicenseApprove => 'Затвердити аптечні ліцензії';

  @override
  String get permDriverView => 'Дивитися драйвери';

  @override
  String get permDriverApprove => 'Затвердження драйверів';

  @override
  String get permDriverVerify => 'Перевірити драйвери';

  @override
  String get permDriverSuspend => 'Призупинити кур\'єрів';

  @override
  String get permOfferCreate => 'Створення пропозицій';

  @override
  String get permOfferReview => 'Огляд пропозицій';

  @override
  String get permOfferApprove => 'Затвердження пропозицій';

  @override
  String get permOfferPublish => 'Публікаційні пропозиції';

  @override
  String get permFinancialView => 'Переглядайте екрани грошових коштів';

  @override
  String get permFinancialSettlementApprove => 'Затверджувати розрахунки';

  @override
  String get permFinancialTopupApprove => 'Затвердження топ-ап';

  @override
  String get permFinancialWalletManage => 'Управління гаманцями';

  @override
  String get permFinancialCollect => 'Збір готівки';

  @override
  String get permPlatformRevenue => 'Дивитися дохід платформи';

  @override
  String get permEscalationView => 'Дивитися ескаловані випадки';

  @override
  String get permEscalationResolve => 'Розчинені ескаловані випадки';

  @override
  String get permEmergencyView => 'Дивитися надзвичайні ситуації';

  @override
  String get permEmergencyAudio => 'Слухати екстрений аудіо';

  @override
  String get permAdminCreate => 'Створення адміністраторів';

  @override
  String get permAdminAssign => 'Призначення адміністраторів';

  @override
  String get permAdminRoleAssign => 'Зміна ролі адміністратора';

  @override
  String get permAdminRegionAssign => 'Встановити адмін райони';

  @override
  String get permAdminSupervisorAssign =>
      'Встановити, хто звітує адміністратора';

  @override
  String get permAdminSuspend => 'Підвіска адміністраторів';

  @override
  String get permAnalyticsView => 'Переглянути звіти';

  @override
  String get permAuditLogView => 'Дивитися журнал заходів';

  @override
  String get permSettingsView => 'Переглянути налаштування';

  @override
  String get permSettingsEdit => 'Змінення параметрів';

  @override
  String get permVerificationGrant => 'Подаруйте перевірений значок';

  @override
  String get permGroupMembers => 'Члени';

  @override
  String get permGroupOrders => 'Замовлення';

  @override
  String get permGroupMerchants => 'Продавці';

  @override
  String get permGroupDrivers => 'Кур\'єри';

  @override
  String get permGroupOffers => 'Пропозиції';

  @override
  String get permGroupFinance => 'Гроші';

  @override
  String get permGroupSupport => 'Підтримка та надзвичайні ситуації';

  @override
  String get permGroupAdmins => 'Адміністратори';

  @override
  String get permGroupPlatform => 'Звіти та налаштування';

  @override
  String permGroupCount(int granted, int total) {
    return '$granted з $total Про нас';
  }

  @override
  String get permOwnerOnlyHint =>
      'Деякі дозволи (гроші, заборони, видалення, управління адміністратором та інші) можуть бути змінені лише власником рахунку.';

  @override
  String get permNeedAreaFirst =>
      'Виберіть цю область адміністратора спочатку, потім спробуйте знову.';

  @override
  String get permNothingToRevoke =>
      'Ви не можете видалити це дозвіл. Власник встановлює його, або це поза Вашою зоною.';

  @override
  String get permNotHeld => 'Ви можете тільки надати вам дозвіл.';

  @override
  String get permAreaOutOfScope => 'Ця зона є поза Вашою зоною.';

  @override
  String get permNotYourAdmin => 'Цей адміністратор не піде вам.';

  @override
  String permPartialFail(int count, String names) {
    return 'Роль збережено, але $count змін дозволів не застосовано: $names.';
  }

  @override
  String permGroupCountLocked(int granted, int total, int locked) {
    return '$granted з $total на · $locked власник тільки';
  }

  @override
  String get permStateOn => 'Увімкнено';

  @override
  String get permStateOff => 'Вимкнено';

  @override
  String get permStateOwnerOnly => 'Тільки власник';

  @override
  String get permLockedReason =>
      'Тільки власник облікового запису може змінити цей дозвіл.';

  @override
  String get permSearchEmpty => 'Немає дозволу на пошук.';

  @override
  String get permConfirmTitle => 'Подаруйте це дозвіл?';

  @override
  String permConfirmBody(String name) {
    return '«$name» надає доступ до грошей або до керування іншими адміністраторами. Ви впевнені?';
  }

  @override
  String get permConfirmYes => 'Так, дати';

  @override
  String permGroupAllLocked(int locked) {
    return '$locked власник тільки';
  }

  @override
  String get permDifferentScope =>
      'Цей дозвіл вже існує для цього адміністратора в різних областях. Зніміть його спочатку.';

  @override
  String get permStateOnOwnerOnly => 'Увімкнено · тільки власник';

  @override
  String get idVerificationTitle => 'Перевірка посвідчення особи';

  @override
  String get idVerificationNone => 'Не подано';

  @override
  String get idVerificationNoneSubtitle =>
      'Візьміть фото вашого ідентифікатора і відправте його';

  @override
  String get idVerificationPending => 'На розгляді';

  @override
  String get idVerificationPendingSubtitle => 'Ми переглядаємо Ваш запит';

  @override
  String get idVerificationVerified => 'Перевірено';

  @override
  String get idVerificationVerifiedSubtitle => 'Ваш обліковий запис перевірено';

  @override
  String get idVerificationRejected => 'Відхилено';

  @override
  String idVerificationRejectedReason(String reason) {
    return 'Відхилено: $reason';
  }

  @override
  String get idVerificationSheetIntro =>
      'Візьміть фото вашого національного ідентифікатора і ваш обліковий запис буде перевірено';

  @override
  String get idVerificationPickPhoto => 'Фотозвіт ID';

  @override
  String get idVerificationRetakePhoto => 'Знімання фото';

  @override
  String get idVerificationPrivacy =>
      'Тільки команда адміністратора може бачити фото';

  @override
  String get idVerificationSubmit => 'Надіслати запит';

  @override
  String get idVerificationSuccessTitle => 'Запит отримано';

  @override
  String get idVerificationSuccessBody =>
      'Ми розглянемо фото та отримаємось найближчим часом';

  @override
  String get idVerificationAlreadyPending => 'Ви вже маєте запит на перегляд';

  @override
  String get idVerificationAlreadyVerified =>
      'Ваш обліковий запис вже перевірено';

  @override
  String get idVerificationSubmitFailed =>
      'Запит не проходив. Спробуйте ще раз';

  @override
  String get idVerificationUnsupportedType =>
      'Цей тип файлу не підтримується. Виберіть фотографію';

  @override
  String get idVerificationTooLarge =>
      'Файл занадто великий. Це повинно бути 10 Мб або менше';

  @override
  String get workRequestsTabApplications => 'Заяви';

  @override
  String get workRequestsTabIdVerifications => 'Перевірка посвідчення особи';

  @override
  String get idVerificationsEmpty => 'Немає запитань про перевірку';

  @override
  String get idVerificationRejectReasonHint => 'Напишіть причину відмови тут';

  @override
  String get idVerificationReasonShownToCustomer =>
      'Клієнт побачить цю причину';

  @override
  String get driverNotOperational =>
      'Ваш обліковий запис не може зробити відправлення прямо зараз. Зв\'язатися з нами';

  @override
  String get rolesMatrixTitle => 'Ролі та дозволи';

  @override
  String get rolesMatrixIntro =>
      'Власник має всі дозволи. Інші адміністратори задаються на власний рівень всередині власної області та філії, а також будь-яким власником або їхнім супервайзером. Типи за замовчуванням залежать від рівня: сільський адміністратор отримує замовлення в с., центр або губернатор адмін встановлений, тому за замовчуванням стовпець є одним для власного рівня. Власник denial видаляє дозвіл, навіть якщо за замовчуванням дасть його, а грант не очищає відмову. Сервер застосовує все це; ця сторінка тільки показує її.';

  @override
  String get rolesMatrixColPermission => 'Дозвіл';

  @override
  String get rolesMatrixColOwner => 'Власники';

  @override
  String get rolesMatrixColAdmin => 'За замовчуванням для вашого рівня';

  @override
  String get rolesMatrixColGrant => 'Хто може надати йому';

  @override
  String get rolesMatrixColYouHold => 'Ви тримаєте';

  @override
  String get rolesMatrixYouHoldYes => 'ТОЙ';

  @override
  String get rolesMatrixYouHoldNo => 'Без категорії';

  @override
  String get rolesMatrixYouHoldFailed =>
      'Ваші власні дозволи не можуть прочитати, тому стовпчик показує, що ви тримаєте приховано.';

  @override
  String get permissionReachMemberChanged =>
      'При цьому не було змінено, тому нічого не було змінено. Відкрийте його ще раз для того, хто ви означали.';

  @override
  String get permissionReachReplaceEverywhere =>
      'Цей дозвіл на даний момент діє всюди. Додавання регіону замінює, що: адміністратор зберігає його в цій області тільки, але не всюди.';

  @override
  String get permissionReachReplaceFailedRestored =>
      'Нагорода не вдалося, тому весь грант був повернений. Ніщо не змінилося.';

  @override
  String get permissionReachReplaceFailedLost =>
      'Нагорода не може бути поверненим. Цей адміністратор втратив дозвіл; дати його знову.';

  @override
  String get permissionReachChanged =>
      'Ці гранти змінилися під час підтвердження, тому нічого не було видалено. Перевірити список і підтвердити знову.';

  @override
  String get rolesMatrixYes => 'ТОЙ';

  @override
  String get rolesMatrixIfGranted => 'Тільки якщо надано';

  @override
  String get rolesMatrixOwnerOnly => 'Власник тільки';

  @override
  String get rolesMatrixOwnerOrSupervisor => 'Власник або керівник';

  @override
  String get rolesMatrixLoadFailed =>
      'Не завантажуйте таблицю дозволів. Спробуйте ще раз.';

  @override
  String get extraRolesTitle => 'Додаткові ролі додатків';

  @override
  String get extraRoleMerchant => 'Продавець';

  @override
  String get extraRoleDriver => 'Водій';

  @override
  String get extraRoleDelivery => 'Директор з доставки';

  @override
  String get extraRoleProvider => 'Мерчант (послуги)';

  @override
  String get extraRoleRemoveTitle => 'Зняти цю роль?';

  @override
  String get extraRoleRemoveBody =>
      'До цього додатку більше не вдасться переключатися.';

  @override
  String get extraRoleAdded => 'Додана роль';

  @override
  String get extraRoleRemoved => 'Зняти роль';

  @override
  String get extraRoleRemoveConfirm => 'Видалити';

  @override
  String get permAdminCreateNotGranted =>
      'Вам необхідно надати вам дозвіл на створення адміністраторів першим.';

  @override
  String get capEditorOpen => 'Ролі та можливості';

  @override
  String get capEditorTitle => 'Ролі та можливості';

  @override
  String get capEditorRolesTitle => 'Ролики';

  @override
  String get capEditorCapsTitle => 'Обов\'язки';

  @override
  String get capEditorDefaultNote =>
      'Можливості, які приходять з роллю адміністратора за замовчуванням, відображаються як на і не можуть бути вимкнені тут.';

  @override
  String get capEditorNotAdmin =>
      'Цей учасник ще не є адміністратором. Зробіть їх першим адміністратором, потім надайте можливості.';

  @override
  String get capEditorNoAccess =>
      'Ви не можете переглянути можливості цього члена.';

  @override
  String get capEditorLoadFailedTitle => 'Чи не можна навантажувати можливості';

  @override
  String get capEditorLoadFailedBody =>
      'Перевірити підключення і спробувати знову.';

  @override
  String capEditorScopeArea(String area) {
    return 'Зміни застосовуються до: $area';
  }

  @override
  String get capEditorScopeAll => 'Зміни наносити всюди';

  @override
  String capEditorSave(int count) {
    return 'Зберегти зміни ($count)';
  }

  @override
  String get capEditorSaveNone => 'Немає змін';

  @override
  String get capEditorDiscard => 'Скасувати зміни';

  @override
  String get capEditorSaved => 'Доступність оновленої';

  @override
  String capEditorPartial(int failed, int total) {
    return '$failed з $total відхилено зміни. Решта були збережені.';
  }

  @override
  String capEditorPending(int count) {
    return '$count непристойна';
  }

  @override
  String get capEditorLeaveTitle => 'Залишайтеся без збереження?';

  @override
  String get capEditorLeaveBody => 'Ваші незбережені зміни будуть втрачені.';

  @override
  String get capEditorLeaveYes => 'Залишити';

  @override
  String get capEditorStateDefault => 'За замовчуванням';

  @override
  String get storeShareTitle => 'Поділитися магазином';

  @override
  String get storeShareScan =>
      'Сканування коду для відкриття магазину в Delwaqty';

  @override
  String get storeShareCopyLink => 'Копіювати посилання';

  @override
  String get storeShareCopied => 'Зв\'язатися з нами';

  @override
  String get acceptDeliveries => 'Поставки Accept';

  @override
  String get acceptingDeliveries => 'Ви приймаєте нові поставки';

  @override
  String get notAcceptingDeliveries => 'Ви не приймаєте нові поставки';

  @override
  String get driverApplicationTitle => 'Додаток драйвера';

  @override
  String get plateOnRegistration => 'Тарілка на реєстрацію';

  @override
  String get plateOnProfile => 'Тарілка на профіль';

  @override
  String get plateMismatch =>
      'Тарілка на профілі не відповідає реєстраційній фото';

  @override
  String get duplicateIdentityBanner => 'Можливий дублікати кур\'єра';

  @override
  String get duplicatePhoneMatches =>
      'Ще один кур\'єр має той самий номер телефону';

  @override
  String get duplicateNationalIdMatches =>
      'Ще один кур\'єр має той самий національний ID';

  @override
  String get identityReviewTitle => 'Огляд ідентичності';

  @override
  String get nationalIdHint => '14 цифр, виданих з фото';

  @override
  String get nationalIdInvalid => 'Національний ID повинен бути 14 цифр';

  @override
  String get nationalIdRequired =>
      'Запис на національний ідентифікаційний номер перед затвердженням';

  @override
  String get identityDocumentMissing => 'Ні документ про ідентичність у файлі';

  @override
  String get duplicateNationalId =>
      'Цей національний ID вже належить іншому кур\'єру';

  @override
  String get duplicateIdentity =>
      'Ще один кур\'єр вже має цей телефон або національний ідентифікатор';

  @override
  String get identityOnFile => 'Документ про ідентичність';

  @override
  String get identityGraceUntil => 'Ідентифікація витонченості до';

  @override
  String get identitySuspended =>
      'Нові пропозиції припиняють до схвалення ідентичності';

  @override
  String get backgroundCheckTitle => 'Перевірка фону';

  @override
  String get backgroundCheckNotChecked => 'Не перевірте';

  @override
  String get backgroundCheckInProgress => 'Ведуться';

  @override
  String get backgroundCheckClean => 'Перевірити - ясно';

  @override
  String get backgroundCheckNotClean => 'Перевірити - не ясно';

  @override
  String get backgroundCheckRecord => 'Запис фону перевірки';

  @override
  String get backgroundCheckStatus => 'Написати відгук';

  @override
  String get backgroundCheckNote => 'Примітка';

  @override
  String get backgroundNoteMissing => 'Замітка необхідна для перевірки фону';

  @override
  String get rejectReasonMissing => 'Причина необхідно відхилити';

  @override
  String get insuranceExpires => 'Закінчується';

  @override
  String get insuranceExpired => 'Страхові витрати';

  @override
  String get readyToApproveHint =>
      'Заява про відсутність необхідних документів';

  @override
  String get activeVehicleRequired => 'Необхідний активний транспортний засіб';

  @override
  String get driverNotFound => 'Не знайдено кур\'єра';

  @override
  String get noPermission => 'Ви не маєте дозволу на це';

  @override
  String get backgroundStatusInvalid =>
      'Підберіть дійсний результат перевірки фону';

  @override
  String get notRecorded => 'Не записано';

  @override
  String get rereviewRequired => 'Потрібні рецензії';

  @override
  String get expiryRequired =>
      'Встановити документ, що перебуває перед затвердженням';

  @override
  String get plateShared => 'Ця тарілка також на іншому автомобілі кур\'єра';

  @override
  String get documentExpiryMissing => 'Немає розбіжного набору';

  @override
  String get offersOnHold =>
      'Додайте номер телефону або поновіть документ, щоб знову увімкнути пропозиції';

  @override
  String get addPhoneNumber => 'Додати номер телефону';

  @override
  String get renewDocument => 'Поновити документ';

  @override
  String get setExpiryDate => 'Встановити ексіри';

  @override
  String get missingDocuments => 'Відсутні документи';

  @override
  String homeMoreCategories(int count) {
    return '+$count';
  }

  @override
  String get customerRefusedAction => 'Клієнт відмовив від доставки';

  @override
  String get customerRefusedTitle => 'Клієнт відмовив від доставки';

  @override
  String get customerRefusedBody =>
      'Замовник не займе замовлення. Плата за доставку залишається з ними, решта повертається, і платформа сплачує Вам плату за доставку.';

  @override
  String get customerRefusedNoteHint =>
      'Примітка (необов\'язково, до 300 символів)';

  @override
  String get customerRefusedRecorded =>
      'Записатися. Плата за доставку за вас і платформа сплачує її.';

  @override
  String get customerRefusedAlready =>
      'Ця відмова була вже повідомлена. Ніщо ще було зроблено.';

  @override
  String get customerRefusedFeeHeld =>
      'Повідомлений. Вартість доставки проводиться з урахуванням рішення, тому для Вас ще не рахується.';

  @override
  String get customerRefusedDeliveryProven =>
      'Клієнт відсканував код доставки, тому кількість замовлень як доставлено. Не можна повідомляти про відмову.';

  @override
  String get customerRefusedFailed =>
      'Не можна записувати відмову. Спробуйте ще раз.';

  @override
  String get insInsuranceIsStoppedRightNow =>
      'Страхування припиняється прямо зараз.';

  @override
  String get insTheAmountIsNotValid => 'Сума не діє.';

  @override
  String get insAddTheTransferScreenshotFirst =>
      'Додати передачу Знімок екрана першим.';

  @override
  String get insTheTransferImageWasNot =>
      'Передача образу не прийнято. Завантажуйте його знову.';

  @override
  String get insTheAmountIsBelowThe => 'Сума нижче мінімального страхування.';

  @override
  String get insYouHaveTooManyTop =>
      'У вас є дуже багато запитів, які починаються під рецензією. Зачекайте, поки вони закінчуються.';

  @override
  String get insThereIsNoFreeBalance => 'Не існує вільного балансу.';

  @override
  String get insYouAlreadyHaveASettlement =>
      'У вас уже є запит на розрахунок на розгляді.';

  @override
  String get insEnterTheAccountNumberThe =>
      'Введіть номер рахунку, на який мають надійти кошти.';

  @override
  String get insTheTimeYouPickedHas => 'Час, який ви забрали вже пропущений.';

  @override
  String get insTheHalfHourForEditing =>
      'За півгодини для редагування надходить.';

  @override
  String get insThisOrderHasNoCaptain => 'Таке замовлення ще не має кур\'єра.';

  @override
  String get insThisOrderIsInsideA =>
      'Це замовлення всередині партії. Прийміть його з пакетного екрану.';

  @override
  String get insNotAMerchant => 'Цей обліковий запис не є торговцем.';

  @override
  String get insNotACaptain => 'Цей рахунок не є кур\'єром.';

  @override
  String get insTheOrderChangedRefreshThe =>
      'Змінено замовлення. Відновити екран.';

  @override
  String get insSomethingWentWrongTryAgain =>
      'Хтось пішов неправильно. Спробуйте ще раз.';

  @override
  String get insCaptain => 'Кур\'єр';

  @override
  String get insMerchant => 'Продавець';

  @override
  String get insCancel => 'Скасувати';

  @override
  String get insConfirm => 'Підтвердити';

  @override
  String get insInsuranceManagement => 'Управління страхуванням';

  @override
  String get insTryAgain => 'Спробуйте ще раз';

  @override
  String get insInsuranceIsOn => 'Страхування на страхування';

  @override
  String get insStoppedBalancesStillOut =>
      'Страхування зупинено (баланси досі можна вивести через розрахунок)';

  @override
  String insCaptainsMoneyEgpMerchantsMoney(String p1, String p2) {
    return 'Кошти кур\'єрів: $p1 EGP · Кошти Мерчанів: $p2 ЕГП';
  }

  @override
  String get insTopUpRequests => 'Топ-ап запитів';

  @override
  String get insOnlyTheOwnerCanApprove =>
      'Тільки власник може затвердити топ-ап.';

  @override
  String insPartyLine(String p1, String p2, String p3) {
    return '$p1 — $p2 · $p3 EGP';
  }

  @override
  String insReferenceNumber(String p1) {
    return 'Номер довідки: $p1';
  }

  @override
  String get insTopUpApproved => 'Затверджено топ-ап.';

  @override
  String get insRejectTopUp => 'Зменшення топ-ап';

  @override
  String get insReason => 'Причина';

  @override
  String get insTopUpRejected => 'Поповнення відхилено.';

  @override
  String get insSettlementRequests => 'Запити на розрахунок';

  @override
  String insAccountRequestedTime(String p1, String p2) {
    return 'Обліковий запис: $p1\nЗа запитом: $p2';
  }

  @override
  String get insApproveSettlement => 'Затвердити розрахунок';

  @override
  String get insTransferTimeForExampleToday =>
      'Час трансферу (наприклад: сьогодні після денний молитви)';

  @override
  String get insSettlementApproved => 'Розрахунок затверджено.';

  @override
  String get insPostponeSettlement => 'Відкласти розрахунок';

  @override
  String get insReasonForPostponing => 'Причини післяповіді';

  @override
  String get insSettlementPostponed => 'Розрахунок відкладено.';

  @override
  String get insTransfersWaiting => 'Очікується трансфер';

  @override
  String insAccountPromisedTime(String p1, String p2) {
    return 'Обліковий запис: $p1\nЗмішаний час: $p2';
  }

  @override
  String get insTransferRecorded => 'Трансфер записано.';

  @override
  String get insRejectTransfer => 'Передача вводу';

  @override
  String get insTransferRejected => 'Відхилено передачу.';

  @override
  String get insOrdersWithoutFullCover14 =>
      'Замовлення без повного покриття (14 днів)';

  @override
  String insOrdersShortByEgp(String p1, String p2) {
    return '$p1 замовлення · коротко $p2 ЕГП';
  }

  @override
  String get insCaptainInsurance => 'Капітанне страхування';

  @override
  String get insShopInsurance => 'Страхування магазинів';

  @override
  String get insInsurance => 'Страхування';

  @override
  String insBalanceEgp(String p1) {
    return 'Баланс $p1 ЕГП';
  }

  @override
  String insStoppedYourBalanceIsEgp(String p1) {
    return 'Стоппед. Ваш баланс $p1 EGP і ви можете видалити його';
  }

  @override
  String insMoneyEgp(String p1) {
    return '$p1 ЕГП';
  }

  @override
  String get insTopUp => 'Топ-ап';

  @override
  String get insWithdrawal => 'Зняття коштів';

  @override
  String get insHeldForAnOrder => 'Зварювальник для замовлення';

  @override
  String get insHoldReleased => 'Випущено';

  @override
  String get insGuaranteePaidToTheMerchant => 'Гарантії, сплачені торговцям';

  @override
  String get insRefundToACustomer => 'Повернення до клієнта';

  @override
  String get insSettlement => 'Розрахунок';

  @override
  String get insUnderReview => 'На розгляді';

  @override
  String get insApproved => 'Затверджено';

  @override
  String get insRejected => 'Відхилено';

  @override
  String get insTransferred => 'Передача';

  @override
  String get insPostponed => 'Відповідність';

  @override
  String get insEnterAValidAmount => 'Введіть дійсну суму.';

  @override
  String get insAttachTheTransferImageFirst =>
      'Прикріпіть зображення передачі першим.';

  @override
  String get insTheTopUpRequestWas =>
      'За запитом у верхній частині було відправлено. Після перегляду балансу йде вгору.';

  @override
  String get insSettlementRequestTitle => 'Запит на розрахунок';

  @override
  String insAmountLine(String p1) {
    return 'Кількість: $p1';
  }

  @override
  String get insAccountNumberForTheTransfer => 'Номер рахунку для переказу';

  @override
  String get insNow => 'Зараз';

  @override
  String get insTomorrow => 'Завтра';

  @override
  String get insAnotherDay => 'Ще один день';

  @override
  String get insContinue => 'Продовжити';

  @override
  String get insConfirmTheNumber => 'Підтвердити номер';

  @override
  String insTheMoneyWillBeSent(String p1) {
    return 'Кошти будуть відправлені точно на цей номер:\n$p1\nЧи правильно це?';
  }

  @override
  String get insFinalConfirmation => 'Остаточне підтвердження';

  @override
  String insYouAreAskingToSettle(String p1) {
    return 'Ви просите розрахунок $p1. Після переказу у вас є пільговий період для повторного поповнення, інакше обліковий запис зупиниться.';
  }

  @override
  String get insTheSettlementRequestWasSent =>
      'Запит на розрахунок надіслано. Номер можна змінити протягом пів години.';

  @override
  String get insNo => 'Без категорії';

  @override
  String get insYes => 'ТОЙ';

  @override
  String get insEditAccountNumber => 'Редагувати номер облікового запису';

  @override
  String get insSave => 'Зберегти';

  @override
  String get insTheNumberWasUpdated => 'Оновлено номер.';

  @override
  String get insThisServiceIsNotAvailable =>
      'Цей сервіс не доступний прямо зараз.';

  @override
  String get insStoppedBanner =>
      'Страхування зараз зупинено. Ваші гроші в безпеці, і ви можете запросити розрахунок, щоб вивести їх. Поповнення та нового покриття немає, доки воно знову не запрацює.';

  @override
  String get insInsuranceBalance => 'Страхування коштів';

  @override
  String insHeldForActiveOrders(String p1) {
    return 'Зварювання для активних замовлень: $p1';
  }

  @override
  String insFreeForNewOrders(String p1) {
    return 'Безкоштовно для нових замовлень: $p1';
  }

  @override
  String insMinimum(String p1) {
    return 'Мінімальне: $p1';
  }

  @override
  String get insBelowMinimumCaptain =>
      'Ваш баланс нижче мінімального. Попереднє замовлення готівки.';

  @override
  String get insBelowMinimumMerchant =>
      'Ваш баланс нижче мінімального. Зберігайте страхові роботи.';

  @override
  String get insAfterTheLastSettlementThe =>
      'Після останнього розрахунку пільговий період поповнення минув. Поповніть до мінімуму.';

  @override
  String get insTopUpInsurance => 'Попереднє страхування';

  @override
  String get insInstapay => 'Інсталяція';

  @override
  String get insVodafoneCash => 'Альфа Готівка';

  @override
  String get insSendTheAmountToOne =>
      'Відправте суму до одного з цих облікових записів і завантажте знімок переказу. Залишок настає після того, як власник відгукує його.';

  @override
  String get insAmountEgp => 'Сума (EGP)';

  @override
  String get insReferenceNumberOptional => 'Номер довідки (за бажанням)';

  @override
  String get insAddTheTransferScreenshot => 'Додати скріншот для перенесення';

  @override
  String insScreenshotAdded(String p1) {
    return 'Додано скріншот: $p1';
  }

  @override
  String get insSendTheTopUpRequest => 'Надіслати запит на поповнення';

  @override
  String get insWithdrawBalance => 'Зняття балансу';

  @override
  String get insYouCanRequestASettlement =>
      'Ви можете запросити розрахунок вільного балансу. Власник розглядає його і встановлює час переказу.';

  @override
  String get insRequestASettlement => 'Запросити розрахунок';

  @override
  String insSettlementRequestAmount(String p1) {
    return 'Запит на розрахунок $p1';
  }

  @override
  String get insEditTheNumber => 'Редагувати номер';

  @override
  String get insTransfers => 'Трансфери';

  @override
  String get insOrdersDeliveredToYouWithout =>
      'Замовлення, доставлені Вам без повного покриття';

  @override
  String insShortBy(String p1) {
    return 'Короткий опис $p1';
  }

  @override
  String insFromGoodsValue(String p1, String p2) {
    return 'Від $p1 · $p2';
  }

  @override
  String get insActivity => 'Діяльність';

  @override
  String get insNoActivityYet => 'Немає активності ще.';

  @override
  String get insAcceptedTheShortfallIsOn =>
      'Прийняти. На вас чекає короткий водоспад, якщо кур\'єр доставляє менше.';

  @override
  String get insCaptainCoverIncomplete =>
      'Страхування кур\'єра не охоплює весь порядок';

  @override
  String insCoverLine(String p1, String p2, String p3) {
    return 'Чохли $p1 з $p2 ЕГП. Короткий опис $p3 ЕГП.';
  }

  @override
  String get insYouAcceptedThisDifference => 'Ви прийняли цю різницю.';

  @override
  String get insAcceptAndCarryTheDifference => 'Прийміть і перенесіть різницю';

  @override
  String pswitchTurnOnQuestion(String p1) {
    return 'Увімкнути $p1?';
  }

  @override
  String pswitchStopQuestion(String p1) {
    return 'Зупинити $p1?';
  }

  @override
  String get pswitchReasonRequired => 'Причини (обов\'язково)';

  @override
  String get pswitchTurnOnAction => 'Увімкніть';

  @override
  String get pswitchStopAction => 'Зупинити';

  @override
  String pswitchCaptainsHoldEgp(String p1, String p2) {
    return '$p1 Проводять кур\'єри $p2 ЕГП';
  }

  @override
  String pswitchMerchantsHoldEgp(String p1, String p2) {
    return '$p1 торгові марки $p2 ЕГП';
  }

  @override
  String get pswitchPeopleStillHoldMoneyInside =>
      'Люди все ще тримають гроші в цьому сервісі';

  @override
  String pswitchIfYouStopItTheir(String p1) {
    return '$p1\n\nЯкщо ви зупините його: їхній гаманець зникне з їхнього застосунку, поповнення та нового покриття не буде. Їхні гроші не чіпатимуть, і кожен із них досі може відкрити свій гаманець, запросити розрахунок і вивести баланс.\n\nПродовжити зупинку?';
  }

  @override
  String get pswitchNoKeepItRunning => 'Ні, нехай він працює';

  @override
  String pswitchStopNamed(String p1) {
    return 'Зупинити $p1';
  }

  @override
  String pswitchTurnedOnDone(String p1) {
    return '$p1 ввімкнено';
  }

  @override
  String pswitchStoppedDone(String p1) {
    return '$p1 Припинити';
  }

  @override
  String get pswitchNothingChangedTryAgain =>
      'Ніщо не змінилося. Спробуйте ще раз.';

  @override
  String pswitchLastChange(String p1, String p2) {
    return 'Останні зміни: $p1й $p2';
  }

  @override
  String get pswitchPlatformSwitches => 'Платформні вимикачі';

  @override
  String get pswitchRefresh => 'Оновити';

  @override
  String get pswitchCouldNotLoadTheSwitches => 'Не завантажуйте перемикачі';

  @override
  String get pswitchOn => 'Увімкнено';

  @override
  String get pswitchStopped => 'Зупинено';

  @override
  String pswitchWhenOn(String p1) {
    return 'Коли: $p1';
  }

  @override
  String pswitchWhenStopped(String p1) {
    return 'Припинено: $p1';
  }

  @override
  String pswitchMoneyHeldRightNowEgp(String p1, String p2) {
    return 'Гроші, що проводяться прямо зараз: $p1 ЕГП в $p2 рахунки';
  }

  @override
  String get denialCardTitle => 'Відхилені дозволи';

  @override
  String get denialCardEmpty => 'Немає дозволу на це адміністратора.';

  @override
  String get denialDeny => 'Відмовити дозвіл';

  @override
  String get denialDenyTitle => 'Відмовити дозвіл';

  @override
  String get denialDenied => 'Відхилення відхилено.';

  @override
  String get denialLift => 'Ліфт';

  @override
  String get denialLiftTitle => 'Підйом денного';

  @override
  String denialLiftBody(String permission) {
    return 'Деніал деніалу $permission для цього адміністратора буде підніматися. Продовжити?';
  }

  @override
  String get denialLifted => 'Денний ліфтинг.';

  @override
  String get denialReasonLabel => 'Причина';

  @override
  String get denialReasonHelper =>
      'Написати нам про те, що рішення можна дізнатися пізніше';

  @override
  String get denialPermissionLabel => 'Дозвіл';

  @override
  String get denialReplaced =>
      'Для тих же дозволів існує нова редакція. Перегляньте його і знову піднімайте.';

  @override
  String get denialNotIdentified =>
      'Ви не визначилися ліфтинг. Відкрийте екран знову.';

  @override
  String get denialOwnerCannotBeDenied =>
      'Заява не може бути відхилена власнику.';

  @override
  String get denialUnknownPermission => 'Що дозвіл не існує.';

  @override
  String get appointmentCardTitle => 'Право на призначення';

  @override
  String get appointmentCardEmpty =>
      'Цей адміністратор не має права на призначення.';

  @override
  String get appointmentGrant => 'Надати право';

  @override
  String get appointmentGrantTitle => 'Надати право призначення';

  @override
  String get appointmentGranted => 'Право надані.';

  @override
  String get appointmentRevokePathMissing =>
      'Цей сервер не може записатися прямо назад, тому, що він буде незворотним. Оновити сервер першим.';

  @override
  String get appointmentRevoke => 'Скасувати доступ';

  @override
  String get appointmentRevokeTitle => 'Відкликати запис на прийом';

  @override
  String appointmentRevokeBody(String permission, String region) {
    return 'Право на $permission для $region буде відкликати з цього адміністратора. Продовжити?';
  }

  @override
  String get appointmentRevoked => 'Право відкликається.';

  @override
  String get appointmentAllRegions => 'Кожен регіон';

  @override
  String get appointmentUnknownRegion => 'Невідомий регіон';

  @override
  String get appointmentGrantChanged =>
      'Для того, щоб отримати доступ до неї. Список було освіжено; перевірте його до повторного виклику.';

  @override
  String get ownerCheckFailed => 'Не перевірте, чи є це власник рахунку.';

  @override
  String get appointmentChooseRegion => 'Виберіть регіон';

  @override
  String get appointmentRightLabel => 'Правила';

  @override
  String get appointmentNoSuchRight => 'Той правий вже пішов.';

  @override
  String get posCustomersTitle => 'Клієнти та борги';

  @override
  String get posCustomersEmpty => 'Ніяких клієнтів. Додайте перший нижче.';

  @override
  String get posCustomersSearchHint => 'Пошук по назві або телефону';

  @override
  String get posCustomerNew => 'Новий клієнт';

  @override
  String get posCustomerSaved => 'При збереженні клієнтів';

  @override
  String get posCustomerOwes => 'Овес';

  @override
  String get posCustomerTotalOutstanding => 'Всього видатних';

  @override
  String get posDebtLedgerTitle => 'Діяльність облікового запису';

  @override
  String get posDebtEmpty => 'Немає активності на цьому рахунку ще';

  @override
  String get posDebtCharge => 'Про кредит';

  @override
  String get posDebtPayment => 'Оплата';

  @override
  String get posDebtReversal => 'Реверсаль';

  @override
  String get posCustomerErrorGeneric =>
      'Не завантажуйте клієнтів. Спробуйте ще раз.';

  @override
  String get posCustomerErrorSave =>
      'Не вдалося зберегти клієнт. Спробуйте ще раз.';

  @override
  String get posCustomerErrorNoShop =>
      'Магазин не входить до свого облікового запису.';

  @override
  String get posCustomerErrorForbidden =>
      'Клієнти та борги є власником магазину.';

  @override
  String payoutErrorOverRequestLimit(String amount) {
    return 'Запит на виплату може бути щонайбільше $amount.';
  }

  @override
  String payoutErrorOverDailyLimit(String limit, String remaining) {
    return 'Сьогоднішні виплати перевищать $limit. Сьогодні у вас залишилося $remaining.';
  }

  @override
  String adminPayoutCapsLine(String perRequest, String perDay) {
    return 'Ліміт: $perRequest за запит, $perDay в день.';
  }

  @override
  String get supplyReceiptsTotalLabel => 'Сума отримана';

  @override
  String get supplyReceiptsTotalNote =>
      'Визначені з квитанцій в часі зчитування — не зберігають баланс';

  @override
  String get supplyReceiptsRangeToday => 'Сьогодні';

  @override
  String get supplyReceiptsRangeMonth => 'В цьому місяці';

  @override
  String get supplyReceiptsRangeAll => 'Всі';

  @override
  String get supplyReceiptsFresh => 'До дати';

  @override
  String get supplyReceiptsStale => 'З дати';

  @override
  String supplyReceiptsLastSync(String when) {
    return 'Остання синхронізація: $when';
  }

  @override
  String get supplyReceiptsSection => 'Реквізити';

  @override
  String supplyReceiptsCount(int count) {
    return '$count квитанції';
  }

  @override
  String get supplyReceiptsEmptyTitle => 'Ні надходження в цей період';

  @override
  String get supplyReceiptsEmptyBody =>
      'Немає грошей, що надійшло в цей період. Це не означає, що не було ніяких продажів — тільки те, що тут ще не записано.';

  @override
  String supplyReceiptsOrderRef(String ref) {
    return 'Замовити #$ref';
  }

  @override
  String supplyReceiptsInvoiceRef(String ref) {
    return 'Войце #$ref';
  }

  @override
  String get supplyReceiptsNoReference => 'Немає посилання';

  @override
  String supplyReceiptsReference(String ref) {
    return 'Довідник: $ref';
  }

  @override
  String get supplyReceiptsWithCaptain => 'Натюрморт з кур\'єром';

  @override
  String get supplyReceiptsCaptainTotal => 'Натюрморт з кур\'єром';

  @override
  String get supplyReceiptsWithCaptainNote =>
      'Вартість доставки ще не оплачена кур\'єром. Підтвердіть, що ви платите їх.';

  @override
  String get supplyReceiptsDriverHeading => 'Плата за доставку ще через вас';

  @override
  String get supplyReceiptsDriverNote =>
      'Вартість доставки, яку ви раніше не були оплачені магазином. Підтвердіть, що ви отримуєте їх.';

  @override
  String get supplyReceiptsMethodVodafoneCash => 'Альфа Готівка';

  @override
  String get supplyReceiptsTotalMixed =>
      'Цей період займає більше однієї валюти, тому не існує єдиного в цілому.';

  @override
  String get supplyReceiptsRangeFailed =>
      'Чи не прочитати цей період надходження. Це не так само, як ніхто не приїжджає.';

  @override
  String get supplyReceiptsRefreshFailed =>
      'Останнє оновлення не вдалося. Що ви бачите, це останнє успішне читання.';

  @override
  String get supplyReceiptsPayerCounter => 'Касира';

  @override
  String supplyReceiptsCaptainName(String name) {
    return 'Кур\'єр $name';
  }

  @override
  String get adminPayoutCapsUnknown =>
      'Обмеження виплати не можна читати, тому обмеження на це затвердження невідомо.';

  @override
  String get reversalReasonRequired => 'Реверсальна причина (обов\'язково)';

  @override
  String get reversalReasonHint =>
      'Що змінилося з відмови? Це записано в аудиті.';

  @override
  String get remittanceExtNoPendingRequest =>
      'Для цього зобов’язання не передбачений запит про розширення. Переглянути останнє повідомлення';

  @override
  String get remittanceExtOverdueRefusal =>
      'Термін вже пропущений, тому розширення неможливе. Покупка готівки в магазин якомога швидше.';

  @override
  String get remittanceExtAlreadyRequestedToday =>
      'Ви вже замовляєте продовження сьогодні. Один запит на день.';

  @override
  String get remittanceExtNotFound =>
      'Це зобов\'язання не знайдено або не є вашими. Переглянути останнє повідомлення';

  @override
  String get remittanceExtInvalidState =>
      'Цей обов\'язок закрито або вже змінено. Переглянути останнє повідомлення';

  @override
  String get remittanceExtNotMerchant =>
      'Тільки обліковий запис власника магазину може надати розширення.';

  @override
  String get remittanceExtNotDriver =>
      'Тільки капітанський рахунок може запитати розширення.';

  @override
  String get remittanceExtUnauthenticated =>
      'Зареєструйтеся знову і знову переробляйте.';

  @override
  String get remittanceExtFailed =>
      'Хтось пішов неправильно і запит не був здійснений. птиця.';

  @override
  String remittanceDueOverdue(String due) {
    return 'В зв\'язку $due і є надмірним';
  }

  @override
  String remittanceDueBy(String due) {
    return 'Рука над $due';
  }

  @override
  String remittanceDueByMinutes(String due, int minutes) {
    return 'Передати до $due · залишилося $minutes хв';
  }

  @override
  String get remittanceExtGrantConfirmTitle => 'Додайте більше часу?';

  @override
  String get remittanceExtRequestConfirmTitle => 'Задайте магазин ще раз?';

  @override
  String get remittanceExtGrantConfirmBody =>
      'кур\'єр отримує додаткову годину з моменту повернення готівки. Після того, як ви надішлемо.';

  @override
  String get remittanceExtRequestConfirmBody =>
      'Магазин вирішує, і термін не переходить без його затвердження. Один запит на день, і тільки до закінчення строку.';

  @override
  String get remittanceExtGranted =>
      'Продовжуємо погодинно. Новий термін нижче.';

  @override
  String get remittanceExtRequestSent =>
      'Запит відправлено в магазин. Термін перебування, як це до тих пір, поки він затверджує.';

  @override
  String get remittanceObligationsLoadFailed =>
      'Чи не завантажуйте зобов’язання з грошовим переказом.';

  @override
  String get remittanceCashWithCaptain => 'Готівка ще з кур\'єром';

  @override
  String get remittanceCashToHandShop => 'Готівковий магазин';

  @override
  String get remittanceCashMerchantHint =>
      'кур\'єр рукує готівку протягом двох годин. Якщо він просить ще одну годину, ви надаєте його до закінчення строку.';

  @override
  String get remittanceCashDriverHint =>
      'Покупка магазину готівкою протягом двох годин. Якщо вам потрібно більше години, запитайте магазин до закінчення строку.';

  @override
  String remittanceCaptainName(String name) {
    return 'Кур\'єр: $name';
  }

  @override
  String remittanceShopName(String name) {
    return 'Магазини: $name';
  }

  @override
  String get remittanceOverdueMerchant =>
      'Термін пропущений, так що без розширення можливо. кур\'єр не працює до тих пір, поки він не забирає готівку.';

  @override
  String get remittanceOverdueDriver =>
      'Термін пропущений, так що без розширення можливо. Зробимо готівку в магазин, щоб знову попрацювати.';

  @override
  String get remittanceExtNotRequested =>
      'Про це зобов\'язання не зажадала кур\'єра.';

  @override
  String get remittanceExtWaitingShop =>
      'Продовжити замовлення; очікування магазину. Термін перебування, як це до тих пір, поки він затверджує.';

  @override
  String get remittanceExtCaptainAsked =>
      'На даний момент кур\'єр запросив ще одну годину.';

  @override
  String get remittanceExtGrantButton => 'Пожертвувати ще раз';

  @override
  String get remittanceExtRequestButton => 'Поставити магазин на одну годину';

  @override
  String get remittanceQrTitle => 'Рука готівку до торговця';

  @override
  String get remittanceScanHint =>
      'Сканування QR-коду показує після підрахунку готівки або типу коду. Цей сканування - це те, що закриває Ваше зобов\'язання.';

  @override
  String get remittanceEnterCode => 'Поштовий індекс';

  @override
  String get remittanceSuccess =>
      'Готівкові кошти, які передаються, і зобов\'язання закрито.';

  @override
  String get remittanceTokenInvalid =>
      'Цей код не є дійсним. Задайте торговець, щоб показати новий QR.';

  @override
  String get remittanceTokenExpired =>
      'Що QR розширився. Задайте торговець, щоб показати новий.';

  @override
  String get remittanceNoObligations =>
      'Відкриваємо грошові зобов’язання, щоб оплачувати прямо зараз.';

  @override
  String get remittanceAmountTooHigh =>
      'Сума більша за відкрите зобов’язання. Перерахуйте разом із продавцем.';

  @override
  String get remittanceNotDriver => 'Цей рахунок не є кур\'єром рахунку.';

  @override
  String get remittanceMerchantTitle => 'Отримати готівку від кур\'єра';

  @override
  String get remittanceAmountHint =>
      'Нарахуйте касу кур\'єра, надавшись, введіть фактичну суму, потім покажіть QR для нього, щоб сканування.';

  @override
  String get remittanceCreateQr => 'Створення дозволів QR';

  @override
  String get remittanceQrValidHint => 'QR діє протягом 10 хвилин і одноразово.';

  @override
  String get pickupQrTitle => 'Пікап QR для магазину';

  @override
  String get pickupQrShow => 'Показати пікап QR в магазин';

  @override
  String get pickupQrCreate => 'Створіть пікап QR';

  @override
  String get pickupQrHint =>
      'Покажіть цей QR в магазин. Касира, або торговець від торгового додатку, відсканує його і починається доставка.';

  @override
  String get pickupQrValidHint => 'QR діє протягом 5 хвилин і одноразово.';

  @override
  String get pickupQrNotReady => 'Замовлення ще не готовий до пікапу.';

  @override
  String get pickupQrNotYours => 'Ця доставка не призначена для вас.';

  @override
  String get pickupQrNoRide => 'Зараз немає активної доставки.';

  @override
  String get pickupQrSuspended =>
      'Ваш обліковий запис підвішений прямо зараз, тому ця доставка не може розпочати.';

  @override
  String get pickupQrUseCashierScan =>
      'У цьому магазині доставка починається, коли магазин сканує ваш пікап QR, на касірі або від торгового додатку. Покажіть QR в магазин.';

  @override
  String get pickupQrOrderNotFound => 'Замовити доставку не знайдено.';

  @override
  String pickupQrExpiresIn(String time) {
    return 'QR закінчується в $time';
  }

  @override
  String get pickupQrExpired =>
      'Цей QR розширився. Створіть новий і покаже його в магазин.';

  @override
  String get pickupQrStarted => 'Почати доставку.';

  @override
  String get merchantScanCaptainQr => 'Скандинавський кур\'єр QR';

  @override
  String get merchantScanCaptainQrTitle => 'Сканування пікапа кур\'єра';

  @override
  String get merchantScanCaptainQrAim =>
      'Точка камери на QR на телефоні кур\'єра';

  @override
  String get merchantScanCaptainQrManual => 'Код під керівництвом кур\'єра';

  @override
  String get merchantPickupStarted => 'Почати доставку. Замовити доставку';

  @override
  String get merchantPickupNotFound =>
      'Цей порядок не є однією з замовлень вашого магазину. Відновити список і спробувати знову.';

  @override
  String get merchantPickupNotAllowed =>
      'Цей обліковий запис не може бути переданий капітанам в цьому магазині.';

  @override
  String get merchantPickupTokenInvalid =>
      'Цей QR не діє. Задайте кур\'єра, щоб показати новий QR і відсканувати його знову.';

  @override
  String get merchantPickupTokenUsed =>
      'Цей QR вже використовувався. Відновити список, щоб побачити статус замовлення.';

  @override
  String get merchantPickupTokenExpired =>
      'Цей QR розширився. Задайте кур\'єра, щоб показати новий і відсканувати його прямо.';

  @override
  String get merchantPickupTokenOrderMismatch =>
      'Цей QR-код для іншого замовлення. Відкрийте праве замовлення та скануйте свій кур\'єр QR.';

  @override
  String get merchantPickupCaptainMismatch =>
      'кур\'єр, який показує цей QR, не є кур\'єром, призначеним для цього замовлення.';

  @override
  String get merchantPickupRideNotReady =>
      'Похід кур\'єра не може розпочати прямо зараз. Очікується, поки кур\'єр прибув, потім знову відсканував.';

  @override
  String get merchantPickupOrderNotReady =>
      'Замовлення ще не готовий залишити. Почати його спочатку, потім відсканувати кур\'єра QR.';

  @override
  String get merchantPickupPriceNotAgreed =>
      'кур\'єр ще не приймав ціну доставки. Зачекайте прийняття, потім скануйте.';

  @override
  String get merchantPickupCaptainSuspended =>
      'Цей обліковий запис кур\'єра призупинено, тому доставка не може розпочати. Замовлення залишається з вами.';

  @override
  String get merchantPickupUseCashier =>
      'Цей магазин починає поставки в касирі. Сканувати QR кур\'єра на касі програми.';

  @override
  String get pharmacyLicenseTitle => 'Ліцензія на фармацевтичну діяльність';

  @override
  String get pharmacyLicenseOpen => 'Ліцензія на фармацевтичну діяльність';

  @override
  String get pharmacyLicenseIntro =>
      'Затверджений ліцензійний доказ може продати ліки або використовувати касіру для нього. Відправте свій ліцензійний доказ тут; затвердження відкриває ворота, а відмова каже вам, чому.';

  @override
  String get pharmacyLicenseStatusNone => 'Немає доказів, що подано ще';

  @override
  String get pharmacyLicenseStatusSubmitted => 'На розгляді';

  @override
  String get pharmacyLicenseStatusApproved => 'Затверджено';

  @override
  String get pharmacyLicenseStatusRevoked => 'Відкликані';

  @override
  String get pharmacyLicenseStatusRejected => 'Відхилено — подайте новий доказ';

  @override
  String get pharmacyLicenseStatusExpired => 'Очікується — подайте новий доказ';

  @override
  String get pharmacyLicenseStatusInactive =>
      'Затвердження не в силі прямо зараз — подайте новий доказ';

  @override
  String get pharmacyLicenseNumber => 'Номер ліцензії';

  @override
  String pharmacyLicenseNumberValue(String number) {
    return 'Номер ліцензії: $number';
  }

  @override
  String pharmacyLicenseExpiresOn(String date) {
    return 'Закінчується $date';
  }

  @override
  String pharmacyLicenseReason(String reason) {
    return 'Причини: $reason';
  }

  @override
  String get pharmacyLicensePickProof => 'Виберіть файл підтвердження ліцензії';

  @override
  String get pharmacyLicensePickProofFirst =>
      'Спочатку введіть номер ліцензії та оберіть файл підтвердження';

  @override
  String get pharmacyLicenseSubmit => 'Відправити відгук';

  @override
  String get pharmacyLicenseSubmitted => 'Подається згідно з відгуками';

  @override
  String get pharmacyLicenseSubmitConfirmTitle => 'Відгук перед відправкою';

  @override
  String pharmacyLicenseSubmitConfirmFile(String file) {
    return 'Файл: $file';
  }

  @override
  String get pharmacyLicenseSubmitConfirmBody =>
      'Вони будуть відправлені на огляд. Нудота?';

  @override
  String get pharmacyLicenseViewProof => 'Перегляд доказів';

  @override
  String get pharmacyLicenseInvalidNumber => 'Номер ліцензії занадто короткий';

  @override
  String get pharmacyLicenseInvalidDocument => 'Неприйнятний файл';

  @override
  String get pharmacyLicenseProofTypeNotAllowed =>
      'Цей файл не приймається - доказ повинен бути PDF або зображення (JPG, PNG або WebP)';

  @override
  String get pharmacyLicenseProofTooBig =>
      'Файл більший, ніж 10 Мб — оберіть менший файл';

  @override
  String get pharmacyLicenseNotAllowed =>
      'Тільки власник магазину може подати доказ';

  @override
  String get pharmacyLicenseFailed =>
      'Хтось пішов неправильно. Спробуйте ще раз';

  @override
  String get pharmacyLicenseAdminTitle => 'Ліцензії фармації';

  @override
  String get pharmacyLicenseAdminNone => 'Ніщо в цій черзі';

  @override
  String get pharmacyLicenseAdminApprove => 'Затвердити';

  @override
  String get pharmacyLicenseAdminReject => 'Відхилити';

  @override
  String get pharmacyLicenseAdminRevoke => 'Скасувати доступ';

  @override
  String get pharmacyLicenseAdminReason => 'Причина';

  @override
  String get pharmacyLicenseAdminReasonOptional => 'Причини (необов\'язково)';

  @override
  String get pharmacyLicenseAdminExpiryOptional =>
      'Термін придатності (за бажанням)';

  @override
  String get pharmacyLicenseAdminDone => 'Готово';

  @override
  String get pharmacyLicenseAdminNotAllowed =>
      'Ви не можете вирішити це підтвердження';

  @override
  String get pharmacyLicenseAdminReasonRequired => 'Причина обов\'язково';

  @override
  String get pharmacyLicenseAdminInvalidExpiry =>
      'Термін придатності вже минулий';

  @override
  String get pharmacyLicenseAdminAlreadyDecided => 'Цей доказ вже вирішив';

  @override
  String get pharmacyLicenseAdminNotSubmitted =>
      'Немає доказів, що чекають на цей магазин';

  @override
  String get pharmacyLicenseAdminNotApproved => 'Дана ліцензія не затверджена';

  @override
  String get pharmacyLicenseAdminFailed =>
      'Хтось пішов неправильно. Спробуйте ще раз';

  @override
  String get pharmacyLicenseAdminVersionChanged =>
      'Вистосування змінено після того, як ви побачили його — перегляньте його знову перед похиленням';

  @override
  String get typePharmacy => 'Аптека';

  @override
  String get typeJuiceShop => 'Сік магазин';

  @override
  String get typeFood => 'Підготовлені продукти';

  @override
  String get typeGeneral => 'Універсальний магазин';

  @override
  String get shopTypeRequestsTitle => 'Запити на тип магазину';

  @override
  String get shopTypeRequestsSubtitle =>
      'Покупці, які писали свою активність вручну, чекали рішення типу';

  @override
  String get shopTypeCurrentType => 'Поточний тип:';

  @override
  String get shopTypeRequestedActivity => 'Заява про діяльність';

  @override
  String shopTypeRequestedNameValue(String name) {
    return 'Заява про діяльність: $name';
  }

  @override
  String shopTypeSubmittedAt(String date) {
    return 'Надіслано $date';
  }

  @override
  String shopTypeReviewedAt(String date) {
    return 'Огляди $date';
  }

  @override
  String shopTypeApprovedType(String type) {
    return 'Затверджений тип: $type';
  }

  @override
  String shopTypeReviewNote(String note) {
    return 'Огляд замітки: $note';
  }

  @override
  String get shopTypeApproveTitle => 'Затвердити тип магазину';

  @override
  String get shopTypeRejectTitle => 'Запит на в\'язкість';

  @override
  String get shopTypeSearchType => 'Типи магазинів';

  @override
  String get shopTypeNoTypeMatches =>
      'Немає типу магазину, що відповідає вашому пошуку';

  @override
  String get shopTypeNoteOptional => 'Примітка (необов\'язково)';

  @override
  String get shopTypePickTypeRequired => 'Оберіть тип магазину для продовження';

  @override
  String get shopTypeConfirmApprove => 'Затвердження підтвердження';

  @override
  String get shopTypeConfirmReject => 'Підтвердити відмову';

  @override
  String get shopTypeApprovedDone => 'Затверджений запит';

  @override
  String get shopTypeRejectedDone => 'Запит відхилений';

  @override
  String get shopTypeEmptyPending => 'Відсутність запитань про тип магазину';

  @override
  String get shopTypeEmptyApproved =>
      'Немає схвалених запитів типу магазину, але';

  @override
  String get shopTypeEmptyRejected => 'Не відхилити запити магазину ще';

  @override
  String get shopTypeUnavailableTitle => 'Не доступний ще';

  @override
  String get shopTypeUnavailableBody =>
      'Заявки на тип магазинів ще не переключені. Спробуйте ще раз.';

  @override
  String get shopTypeLoadFailed => 'Чи не завантажувати запити магазину';

  @override
  String get shopTypeLoadMore => 'Завантажити ще';

  @override
  String get shopTypeNotCashierType =>
      'Цей тип не може використовуватися з кеш\'ю. Виберіть інший тип.';

  @override
  String get shopTypeAlreadyDecided =>
      'Ця заявка вже була вирішена і була вилучена з списку.';

  @override
  String get shopTypeNotFound =>
      'Цей запит більше не існує і був вилучений з списку.';

  @override
  String get shopTypeMerchantNotFound =>
      'Про це не існує, тому цей запит було вилучено з списку.';

  @override
  String get shopTypeDecideFailed =>
      'Не вдалося зберегти рішення. Спробуйте ще раз.';

  @override
  String get merchantPenaltiesTitle => 'Капітанно-приватне скасування штрафів';

  @override
  String get merchantPenaltiesSubtitle =>
      'Штрафи за замовлення, скасовані після приїзду кур\'єра. Підтвердження або об’єкт до закінчення строку.';

  @override
  String get merchantPenaltiesEntryHint =>
      'Огляд штрафів і підтвердження або об\'єкта до закінчення терміну';

  @override
  String get merchantPenaltiesEmpty => 'Немає штрафів';

  @override
  String get merchantPenaltiesEmptyHint =>
      'Ви не маєте кур\'єра-приватного скасування штрафів.';

  @override
  String get mpStatePendingAck => 'Очікується підтвердження';

  @override
  String get mpStateDisputed =>
      'Ваше заперечення знаходиться під рецензією адміністратора';

  @override
  String get mpStateEscalated =>
      'Під час перевірки адміністратора після закінчення терміну підтвердження';

  @override
  String get mpStateOutstanding => 'Зовсім — ще не зібрано';

  @override
  String get mpStateExecuted => 'Виконаний';

  @override
  String get mpStateCollected => 'Збірний';

  @override
  String get mpStateRejected => 'Відхилено';

  @override
  String get mpStateWaived => 'Вуаєрист';

  @override
  String get mpAckButton => 'Підтвердити штраф';

  @override
  String get mpObjectButton => 'Об\'єкт';

  @override
  String get mpAckConfirmTitle => 'Підтвердити цей штраф?';

  @override
  String get mpAckConfirmBody =>
      'Підтверджуючи виконання штрафу з вашого гаманця. Якщо ви не погоджуєтесь.';

  @override
  String get mpObjectTitle => 'Об\'єкт до цього штрафу';

  @override
  String get mpObjectNoteHint =>
      'Чому ви об\'єкті? (станом на перегляд адміністратора)';

  @override
  String get mpObjectSubmit => 'Надіслати заперечення';

  @override
  String mpDeadlineRemaining(Object hours, Object minutes) {
    return '$hoursпн ${minutes}m зліва на підтвердження або об\'єкт';
  }

  @override
  String get mpDeadlinePassed => 'Термін підтвердження';

  @override
  String mpOrderLabel(Object order) {
    return 'Замовити $order';
  }

  @override
  String get mpRecordedAt => 'Записано';

  @override
  String get mpReasonLabel => 'Причина';

  @override
  String get mpCodeExecuted => 'Штраф був виконаний';

  @override
  String get mpCodeDisputed =>
      'Ваше заперечення було відправлено на перегляд адміністратора';

  @override
  String get mpCodeEscalatedObjectionRecorded =>
      'Ваше заперечення було записано і буде розглянуто ескалацією';

  @override
  String get mpCodeInAdminReview => 'Цей штраф під рецензією адміністратора';

  @override
  String get mpCodeNotPending => 'Цей штраф не чекає рішення зараз';

  @override
  String get mpCodeGenericError =>
      'Хтось пішов неправильно. Будь ласка, спробуйте ще раз';

  @override
  String get adminMerchantPenaltiesTitle => 'Merchant тонкий огляд';

  @override
  String get adminMpFilterDisputed => 'Об\'єкти';

  @override
  String get adminMpFilterEscalated => 'Ескальовано';

  @override
  String get adminMpFilterAll => 'Всі';

  @override
  String get adminMpEmpty => 'Немає відгуків';

  @override
  String get adminMpEmptyHint =>
      'Немає торгових штрафів, що відповідають цим фільтром.';

  @override
  String get adminMpAccept => 'Потрібні дрібні';

  @override
  String get adminMpReject => 'Відхиляти дрібні';

  @override
  String get adminMpDecisionNoteHint =>
      'Примітка прийняття рішення (за бажанням)';

  @override
  String get adminMpDecisionDone => 'Прийнято рішення';

  @override
  String get adminMpDecisionFailed => 'Рішення не може бути збережено';

  @override
  String get adminMpTotalAmount => 'Всього штрафів';

  @override
  String get adminMpCaptainShare => 'Капітанова частка';

  @override
  String get adminMpPlatformShare => 'Частка платформи';

  @override
  String get adminMpObjectionNote => 'Замітка об\'єкта';

  @override
  String get adminMpEscalationEvidence => 'Свідчення ескорту';

  @override
  String get adminMpAckDeadline => 'Термін дії';

  @override
  String get adminMpObjectedAt => 'Об\'єктований';

  @override
  String get adminMpEscalatedAt => 'Ескортований на';

  @override
  String get adminMpAckTimeoutLabel =>
      'Термін підтвердження торгової марки (години)';

  @override
  String adminMpAckTimeoutCurrent(Object hours) {
    return 'Поточний термін: $hours час';
  }

  @override
  String get adminMpAckTimeoutUnknown => 'Поточний строк не встановлено';

  @override
  String get adminMpAckTimeoutHint => 'Години, наприклад, 48 кв.м';

  @override
  String get adminMpAckTimeoutSave => 'Заощаджувати термін';

  @override
  String adminMpAckTimeoutSaved(Object hours) {
    return 'Збережено термін дії: $hours час';
  }

  @override
  String get adminMpAckTimeoutInvalid => 'Введіть дійсну кількість годин';

  @override
  String get captainCompensationsTitle => 'Скасування компенсацій';

  @override
  String get captainCompensationsEmpty =>
      'Ніяких компенсацій. Після того, як ви приїжджаєте, ваша компенсація з\'являється тут.';

  @override
  String get capStatePendingAck => 'Очікується підтвердження торгової марки';

  @override
  String get capStateDisputed => 'Під рецензією адміністратора';

  @override
  String get capStateEscalated =>
      'Під час перегляду адміністратора після закінчення терміну торгів';

  @override
  String get capStateOutstanding => 'Підтверджено — чек на збір';

  @override
  String get capStateExecuted => 'Виконаний';

  @override
  String get capStateRejected => 'Відхилено';

  @override
  String get capStateWaived => 'Мерчант вівсяний';

  @override
  String get adminMpMerchant => 'Продавець';

  @override
  String get adminMpAcceptedDistance => 'Підйомна відстань';

  @override
  String get adminMpArrivalDistance => 'Відстань при ануляції';

  @override
  String get adminMpEvidenceOrder => 'Замовлення';

  @override
  String get adminMpEvidenceAmount => 'Пеналті всього';

  @override
  String get adminMpEvidenceCaptainShare => 'Капітанова частка';

  @override
  String get adminMpEvidencePlatformShare => 'Частка платформи';

  @override
  String get adminMpEvidenceReason => 'Причини скасування';

  @override
  String get adminMpEvidenceCreatedAt => 'Пеналти записані в';

  @override
  String get adminMpEvidenceDeadline => 'Термін дії';

  @override
  String get adminMpEvidenceReminderAt => 'Зменшення відправлено на';

  @override
  String get adminMpEvidenceEscalatedAt => 'Ескортований на';

  @override
  String get adminMpEvidenceNotifications =>
      'Повідомлення відправлено в торговий';

  @override
  String adminMpEvidenceDistanceKm(String value) {
    return '$value км';
  }

  @override
  String adminMpEvidenceDistanceM(String value) {
    return '$value м.кв';
  }

  @override
  String get adminHandoffFollowups => 'Руководні дописи';

  @override
  String get handoffFollowupsEmpty => 'Ніщо не потребує сліду';

  @override
  String get handoffFollowupsEmptyBody =>
      'Скарга, або повернення однієї сторони, підтвердженої та іншої, яка залишається протягом більше 24 годин, показує тут.';

  @override
  String get handoffFollowupOrder => 'Замовлення';

  @override
  String get handoffFollowupResolve => 'Закрийте підписку';

  @override
  String get handoffFollowupResolveHint => 'Примітка (необов\'язково)';

  @override
  String get handoffFollowupResolved => 'Закрийте заявку';

  @override
  String get handoffStatePending => 'Очікується з двох сторін';

  @override
  String get handoffStateMerchantConfirmed =>
      'Магазин підтвердив, чекаючи кур\'єра';

  @override
  String get handoffStateDriverConfirmed =>
      'Кур\'єр підтвердив, чекаючи магазину';

  @override
  String get handoffStateComplaint => 'Подано скаргу';

  @override
  String get handoffComplaintFromDriver => 'Скарга подав кур\'єра';

  @override
  String get handoffComplaintFromMerchant => 'Скарга подається магазином';

  @override
  String get handoffStateBothConfirmed => 'Як підтверджено';

  @override
  String get handoffStateResolved => 'Закрити';

  @override
  String get languagePhoneOption => 'Мова телефону';

  @override
  String get languageFirstRunTitle => 'Виберіть мову';

  @override
  String get authSignInCancelled => 'Оголошено реєстрацію.';

  @override
  String get locationLatitudeLabel => 'Місцезнаходження (Лат)';

  @override
  String get locationLongitudeLabel => 'Місцезнаходження (Lng)';

  @override
  String get unitKilo => 'Кілограм';

  @override
  String unitKilos(int count) {
    return '$count кг';
  }

  @override
  String get unitKiloAndQuarter => 'Кілограм із чвертю';

  @override
  String get unitKiloAndHalf => 'Півтора кілограма';

  @override
  String get unitThreeQuarterKilo => 'Три чверті кілограма';

  @override
  String unitGrams(int count) {
    return '$count г';
  }

  @override
  String unitForAmount(String amount) {
    return 'За $amount EGP';
  }

  @override
  String get unitBundle => 'Пучок';

  @override
  String get unitOnePiece => 'Одна штука';

  @override
  String unitPack(int count) {
    return 'Упаковка: $count';
  }

  @override
  String get unitCarton => 'Коробка';

  @override
  String get unitLiter => 'Літр';

  @override
  String unitLiters(String count) {
    return '$count л';
  }

  @override
  String unitApproxKilo(String count) {
    return '≈ $count кг';
  }

  @override
  String unitApproxGrams(int count) {
    return '≈ $count г';
  }
}
