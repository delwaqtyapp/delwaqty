// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Russian (`ru`).
class AppLocalizationsRu extends AppLocalizations {
  AppLocalizationsRu([String locale = 'ru']) : super(locale);

  @override
  String get noSavedAddressesMessage =>
      'Сохраните свой дом, работу или любое другое место, чтобы быстрее заказать в следующий раз.';

  @override
  String get accuracyApproximate =>
      'Ваше местоположение приблизительное. При необходимости передвиньте метку на карте.';

  @override
  String get appTitle => 'Delwaqty';

  @override
  String get home => 'Главная';

  @override
  String get hello => 'Привет.';

  @override
  String helloName(String name) {
    return 'Здравствуйте, $name 👋';
  }

  @override
  String get goodEvening => 'Добрый вечер.';

  @override
  String get fastestWayToOrder => 'Самый быстрый способ заказать';

  @override
  String get places => 'места';

  @override
  String get freeDeliveryPromoSub => 'На заказы от 200 EGP';

  @override
  String get offersPromoSub => 'Эксклюзивные предложения в выбранных магазинах';

  @override
  String get welcome => 'Добро пожаловать';

  @override
  String get login => 'Войти';

  @override
  String get signIn => 'Войти';

  @override
  String get emailOrPhone => 'Электронная почта или телефон';

  @override
  String get emailOrUsername => 'Электронная почта или имя пользователя';

  @override
  String get rememberMe => 'Помни меня';

  @override
  String get or => 'или';

  @override
  String get logout => 'Выйти';

  @override
  String get confirmLogout => 'Ты уверен, что хочешь выйти?';

  @override
  String get register => 'Регистрация';

  @override
  String get createAccount => 'Создать аккаунт';

  @override
  String get fillDetailsToStart => 'Заполните свои детали, чтобы начать';

  @override
  String get preferencesTitle => 'Предпочтения';

  @override
  String get customizeExperience => 'Настройте свой опыт';

  @override
  String get receiveUpdatesOffers => 'Получать обновления и предложения';

  @override
  String get findNearbyServices => 'Найти близлежащие услуги';

  @override
  String get reviewAndConfirm => 'Отзывы и подтверждения';

  @override
  String get reviewSummaryHint =>
      'Убедитесь, что все правильно, прежде чем создавать учетную запись.';

  @override
  String get accountTypeLabel => 'Тип аккаунта';

  @override
  String get documentsAttached => 'Прилагаемые документы';

  @override
  String get noDocumentsRequired => 'Никаких документов не требуется';

  @override
  String get email => 'Электронная почта';

  @override
  String get location => 'Местоположение';

  @override
  String get password => 'Пароль';

  @override
  String get forgotPassword => 'Забыли пароль?';

  @override
  String get resetPassword => 'Сбросить пароль';

  @override
  String get settings => 'Настройки';

  @override
  String get openSettings => 'Открытые настройки';

  @override
  String get profile => 'Профиль';

  @override
  String get language => 'Язык';

  @override
  String get theme => 'Тема';

  @override
  String get darkMode => 'Темный режим';

  @override
  String get lightMode => 'Световой режим';

  @override
  String get systemMode => 'Система';

  @override
  String get save => 'Сохранить';

  @override
  String get merchantDeliveryPolicyTitle => 'Условия поставки';

  @override
  String get merchantDeliveryPolicySaved => 'Условия доставки обновлены';

  @override
  String get merchantDeliveryPolicyFailed =>
      'Не удалось обновить сроки доставки';

  @override
  String merchantDeliveryPolicyOpenGroup(int otherStoreCount) {
    return 'Этот магазин входит в открытую группу оформления заказа. Других магазинов в ней: $otherStoreCount. Дождитесь завершения группы, прежде чем менять способ доставки, или обратитесь в поддержку, если она останется открытой.';
  }

  @override
  String merchantDeliveryPolicyOpenGroupsWithOthers(int groupCount) {
    return 'Этот магазин входит в $groupCount открытых групп оформления заказа, в которых участвуют другие магазины. Дождитесь их завершения перед сменой способа доставки или обратитесь в поддержку, если они останутся открытыми.';
  }

  @override
  String merchantDeliveryPolicyOpenGroupsOwnStore(int groupCount) {
    return 'Этот магазин входит в $groupCount открытых групп оформления заказа, в которых есть только он. Дождитесь их завершения перед сменой способа доставки или обратитесь в поддержку, если они останутся открытыми.';
  }

  @override
  String merchantDeliveryPolicyRange(String min, String max) {
    return 'Введите $min в $max';
  }

  @override
  String get merchantDeliveryPolicyMinutes => 'мин.';

  @override
  String get merchantDeliveryPolicyReasonOptional => 'необязательный';

  @override
  String get cancel => 'Отмена';

  @override
  String get delete => 'Удалить';

  @override
  String get edit => 'Изменить';

  @override
  String get submit => 'Отправить';

  @override
  String get loading => 'Загрузка...';

  @override
  String get error => 'Ошибка';

  @override
  String get success => 'Успех';

  @override
  String get noData => 'Нет данных';

  @override
  String get retry => 'Повторить';

  @override
  String get confirm => 'Подтвердить';

  @override
  String get yes => 'Да';

  @override
  String get no => 'Нет';

  @override
  String get ok => 'OK';

  @override
  String get appName => 'Delwaqty';

  @override
  String get share => 'Поделиться';

  @override
  String get appNameAr => 'دلوقتي';

  @override
  String get splashTagline => 'Все, что нужно. Одно приложение.';

  @override
  String get splashTaglineAlt => 'Every need. One app.';

  @override
  String get egyptStatementLead => 'Египет.';

  @override
  String get egyptStatementBody => 'Всегда двигает мир вперёд.';

  @override
  String get egyptStatementLeadAlt => 'Egypt.';

  @override
  String get egyptStatementBodyAlt => 'Always moving the world forward.';

  @override
  String get madeInEgypt => 'Сделано в Египте';

  @override
  String get madeInEgyptAlt => 'Made in Egypt 🇪🇬';

  @override
  String get splashLoading => 'Подготовьте свой опыт...';

  @override
  String get onboardingNext => 'Следующий';

  @override
  String get onboardingSkip => 'Скип.';

  @override
  String get onboardingDone => 'Начинай.';

  @override
  String get onboardingTitle1 => 'Все ваши потребности... в одном приложении';

  @override
  String get onboardingDesc1 =>
      'Заказывайте продукты питания, книжные услуги и делайте покупки онлайн в магазинах рядом с вами. Все, что вам нужно, прямо у вас под рукой.';

  @override
  String get onboardingTitle2 => 'Заказать еду';

  @override
  String get onboardingDesc2 =>
      'Просматривайте рестораны, изучайте меню, настраивайте свою еду и быстро доставляйте ее к вашей двери.';

  @override
  String get onboardingTitle3 => 'Книжные услуги';

  @override
  String get onboardingDesc3 =>
      'Уборка, электрик, сантехник, ремонт кондиционеров — книга доверенных специалистов за считанные секунды.';

  @override
  String get onboardingTitle4 => 'Отслеживайте свой заказ';

  @override
  String get onboardingDesc4 =>
      'Отслеживание в режиме реального времени, живая карта, ETA водителя и мгновенные уведомления для каждого заказа.';

  @override
  String get onboardingTitle5 => 'Начните сейчас';

  @override
  String get onboardingDesc5 =>
      'Все вращается вокруг Delwaqty. Ваше супер приложение для повседневной жизни.';

  @override
  String get welcomeTitle => 'Добро пожаловать в Delwaqty';

  @override
  String get welcomeSubtitle => 'Заказ. Магазин. Все в Delwaqty.';

  @override
  String get welcomeLoginButton => 'У меня уже есть аккаунт';

  @override
  String get welcomeRegisterButton => 'Создайте новый аккаунт';

  @override
  String get welcomeGuestButton => 'Продолжить в качестве гостя';

  @override
  String get fullName => 'Полное имя';

  @override
  String get confirmPassword => 'Подтвердить пароль';

  @override
  String get alreadyHaveAccount => 'У вас уже есть аккаунт?';

  @override
  String get dontHaveAccount => 'У тебя нет аккаунта?';

  @override
  String get resetEmailSent =>
      'Ваш пароль был изменен. Вы можете войти сейчас.';

  @override
  String get resetEmailHint =>
      'Введите свой номер телефона и проверьте его через WhatsApp, затем выберите новый пароль.';

  @override
  String get backToLogin => 'Вернуться ко входу';

  @override
  String get noConnection => 'Нет подключения к интернету';

  @override
  String get connectionRestored => 'Восстановлено интернет-соединение';

  @override
  String get continueAsGuest => 'Продолжить в качестве гостя';

  @override
  String get getStarted => 'Начинай.';

  @override
  String get appearance => 'внешний вид';

  @override
  String get notifications => 'Уведомления';

  @override
  String get rewards => 'Вознаграждение';

  @override
  String get rewardsHint => 'День рождения и юбилейные награды';

  @override
  String get noRewards => 'Награды пока нет';

  @override
  String get noRewardsMessage =>
      'Вознаграждение выдаётся в день рождения и на годовщину аккаунта.';

  @override
  String get rewardBirthday => 'Вознаграждение за день рождения';

  @override
  String get rewardAnniversary => 'Юбилейная награда';

  @override
  String rewardPeriodBirthday(int year) {
    return 'Подарок на день рождения $year';
  }

  @override
  String rewardPeriodAnniversary(int years) {
    return 'С нами в $years годы';
  }

  @override
  String get rewardStatusGranted => 'Предоставленный';

  @override
  String get rewardStatusClaimed => 'Заявленный';

  @override
  String get rewardStatusExpired => 'просроченный';

  @override
  String get benefitNone => 'Спасибо, подарок';

  @override
  String get benefitCoupon => 'Купон';

  @override
  String get benefitPromoCode => 'Промо-код';

  @override
  String get benefitOffer => 'Предложение';

  @override
  String get benefitCodeCopy => 'Промо-код';

  @override
  String get benefitFreeDelivery => 'Бесплатная доставка';

  @override
  String get back => 'Назад';

  @override
  String get requiredField => 'Требуемый';

  @override
  String get search => 'Поиск';

  @override
  String get searchHint => 'Поиск...';

  @override
  String get searchNoResults => 'Результаты не найдены';

  @override
  String get searchNoResultsMessage =>
      'Попробуйте другой поисковый термин или категории просмотра.';

  @override
  String get sortBy => 'Сортировать по';

  @override
  String get sortByDistance => 'расстояние';

  @override
  String get sortByRating => 'Рейтинг';

  @override
  String get sortByPrice => 'Цена';

  @override
  String get popular => 'Популярный';

  @override
  String get restaurants => 'Рестораны';

  @override
  String get grocery => 'бакалея';

  @override
  String get supermarket => 'Супермаркет';

  @override
  String get fruits => 'Фрукты и овощи';

  @override
  String get meat => 'Мясо и птица';

  @override
  String get seafood => 'Морепродукты';

  @override
  String get bakery => 'пекарня';

  @override
  String get sweets => 'Сладости и десерты';

  @override
  String get flowers => 'Цветы и подарки';

  @override
  String get clothing => 'одежда';

  @override
  String get shoes => 'обувь';

  @override
  String get electronics => 'Электроника';

  @override
  String get mobile => 'Мобильные телефоны';

  @override
  String get furniture => 'Мебель';

  @override
  String get fashion => 'Мода';

  @override
  String get appliances => 'Домашняя техника';

  @override
  String get homeServices => 'Услуги на дом';

  @override
  String get cafe => 'Кафе и напитки';

  @override
  String get petShop => 'Магазины Pet';

  @override
  String get fitness => 'Фитнес и спортзалы';

  @override
  String get gas => 'Газовые станции';

  @override
  String get carwash => 'Автомойка';

  @override
  String get delivery => 'Доставка';

  @override
  String get offers => 'Предложения';

  @override
  String get recommended => 'рекомендованный';

  @override
  String get nearby => 'Неподалеку';

  @override
  String get recentOrders => 'Последние заказы';

  @override
  String get viewAll => 'Смотреть всё';

  @override
  String get mainCategories => 'Основные категории';

  @override
  String get discoverNearby => 'Обнаружить вокруг себя';

  @override
  String get homeHeadline => 'Delwaqty.. Все, что вам нужно';

  @override
  String get homeHeadlineSub => 'Рестораны • магазины • услуги.. и более';

  @override
  String get discoverBest => 'Откройте для себя лучшее';

  @override
  String get nearbySubtitle => 'Лучшие варианты рядом с вашим местоположением';

  @override
  String get closest => 'ближайший';

  @override
  String get topRated => 'Топ рейтинг';

  @override
  String get egyptStatementTitle => 'Египет';

  @override
  String get egyptStatementTagline => 'Всегда двигайте мир вперед';

  @override
  String get greetingSubtitle =>
      'Всегда с тобой... Все ваши потребности в одном месте';

  @override
  String get addToCart => 'Добавить в корзину';

  @override
  String get cart => 'Корзина';

  @override
  String get checkout => 'Оформить заказ';

  @override
  String get placeOrder => 'Заказ места';

  @override
  String get orderPlaced => 'Распоряжение размещено!';

  @override
  String get orderTracking => 'Отслеживание заказов';

  @override
  String get orderHistory => 'История заказов';

  @override
  String get myOrders => 'Мои заказы';

  @override
  String get deliveryAddress => 'Адрес доставки';

  @override
  String get paymentMethod => 'Способ оплаты';

  @override
  String get orderSummary => 'Резюме заказа';

  @override
  String get subtotal => 'субтотальный';

  @override
  String get deliveryFee => 'Стоимость доставки';

  @override
  String get tax => 'Налог';

  @override
  String get total => 'Итого';

  @override
  String get estimatedTime => 'Предполагаемое время';

  @override
  String get estimatedArrival => 'Предполагаемое прибытие';

  @override
  String get minutes => 'мин.';

  @override
  String get orderStatus => 'Статус заказа';

  @override
  String get deliveryStatus => 'Статус доставки';

  @override
  String get driverAssignedPending =>
      'Водитель будет назначен в ближайшее время';

  @override
  String get driverSearchRetried => 'В поисках водителя снова';

  @override
  String get dispatchStuckMessage =>
      'Водитель пока не принят. Убедитесь, что у вас есть подключение к Интернету, и попробуйте снова.';

  @override
  String get deliveryAddressNotFound =>
      'Не смог найти этот адрес. Пожалуйста, введите более конкретный адрес.';

  @override
  String get loginRequired => 'Сначала войдите';

  @override
  String get thisDevice => 'Это устройство';

  @override
  String get accountDeletionInfo =>
      'Вы вышли из аккаунта. Если удаление аккаунта не удалось, напишите нам на delwaqty.app@gmail.com';

  @override
  String get emptyCart => 'Ваша тележка пуста';

  @override
  String get emptyCartMessage =>
      'Добавьте предметы из ресторанов и магазинов, чтобы начать.';

  @override
  String get clearCart => 'Чистый Карт';

  @override
  String get browseMerchants => 'Просмотреть Merchants';

  @override
  String get proceedToCheckout => 'Приступайте к проверке';

  @override
  String get noOrders => 'Заказов пока нет';

  @override
  String get noOrdersMessage => 'История ваших заказов появится здесь.';

  @override
  String get categoriesTitle => 'Категории';

  @override
  String get workingHours => 'Рабочие часы';

  @override
  String get deliveryTime => 'Время доставки';

  @override
  String get rating => 'Рейтинг';

  @override
  String get reviews => 'Отзывы';

  @override
  String get menu => 'Меню';

  @override
  String get details => 'Подробности';

  @override
  String get gallery => 'Галерея';

  @override
  String get offersTab => 'Предложения';

  @override
  String get branches => 'филиалы';

  @override
  String get addBranch => 'Добавить ветку';

  @override
  String get branchName => 'Название филиала';

  @override
  String get phone => 'Телефон';

  @override
  String get address => 'Адрес';

  @override
  String get selectBranch => 'Выберите филиал';

  @override
  String get applyCoupon => 'Применить Купон';

  @override
  String get couponCode => 'Купонный код';

  @override
  String get removeCoupon => 'Удалить Купон';

  @override
  String get couponApplied => 'Купон подали!';

  @override
  String get couponInvalid => 'Недействительный код купона';

  @override
  String get quantity => 'Количество';

  @override
  String get specialInstructions => 'Специальные инструкции';

  @override
  String get specialInstructionsHint => 'Аллергия или предпочтения?';

  @override
  String get orderConfirmed => 'Заказ подтверждён';

  @override
  String get orderConfirmedMessage =>
      'Ваш заказ был подтвержден, и продавец готовит его.';

  @override
  String get preparing => 'Подготовка';

  @override
  String get ready => 'Готовы';

  @override
  String get outForDelivery => 'Выйти для доставки';

  @override
  String get delivered => 'доставленный';

  @override
  String get cancelled => 'отменено';

  @override
  String get rateOrder => 'Порядок тарифов';

  @override
  String get reorder => 'заказывать';

  @override
  String get callDriver => 'Звоните водителю';

  @override
  String get chatDriver => 'Чат с водителем';

  @override
  String get shareLocation => 'Поделиться местоположением';

  @override
  String get thankYou => 'Спасибо!';

  @override
  String get orderSuccessMessage =>
      'Ваш заказ успешно оформлен. Вы можете отслеживать его в реальном времени.';

  @override
  String get backToHome => 'Вернуться домой';

  @override
  String get trackYourOrder => 'Отслеживайте свой заказ';

  @override
  String get itemAddedToCart => 'Пункт, добавленный в корзину';

  @override
  String get viewCart => 'Посмотреть корзину';

  @override
  String get selectDeliveryAddress => 'Адрес доставки';

  @override
  String get addNewAddress => 'Добавить новый адрес';

  @override
  String get addressLabel => 'Ярлык (например). Домой?';

  @override
  String get addressLocationRequired =>
      'Выберите место на карте, чтобы сохранить этот адрес.';

  @override
  String get addressSaved => 'Адрес сохранен.';

  @override
  String get savedAddresses => 'Сохраненные адреса';

  @override
  String get myAddresses => 'Мои адреса';

  @override
  String get addAddress => 'Добавить адрес';

  @override
  String get addressLabelHint => 'Имя (дом, работа...)';

  @override
  String get setAsDefaultAddress => 'Устанавливается как default';

  @override
  String get defaultAddressBadge => 'дефолт';

  @override
  String get deleteAddressConfirm => 'Удалить этот сохраненный адрес?';

  @override
  String get addressDeleted => 'Адрес удален';

  @override
  String get addressUpdated => 'Обновленный адрес';

  @override
  String get noSavedAddresses => 'Никаких сохраненных адресов пока';

  @override
  String get addressLine1 => 'Адресная линия 1';

  @override
  String get addressLine2 => 'Адресная линия 2';

  @override
  String get city => 'Город';

  @override
  String get postalCode => 'Почтовый кодекс';

  @override
  String get cashOnDelivery => 'Оплата при получении';

  @override
  String get cashOnDeliveryHint => 'Собранный курьером при доставке';

  @override
  String get totalIncludesDelivery => 'Всего, включая доставку';

  @override
  String get creditCard => 'Кредитная карта';

  @override
  String get digitalWallet => 'Цифровой кошелек';

  @override
  String get selectPaymentMethod => 'Выберите способ оплаты';

  @override
  String get apply => 'Применить';

  @override
  String get orderDetails => 'Детали заказа';

  @override
  String get orderTimeline => 'Расписание заказов';

  @override
  String itemCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count товаров',
      many: '$count товаров',
      few: '$count товара',
      one: '$count товар',
      zero: 'Нет товаров',
    );
    return '$_temp0';
  }

  @override
  String get itemCountOther => 'предметы';

  @override
  String get egp => 'ЭГП';

  @override
  String get provTabCashier => 'Кассир';

  @override
  String get provTabMenu => 'Меню';

  @override
  String get provManageMenu => 'Управление меню';

  @override
  String get provTabItems => 'Пункты';

  @override
  String get provManageItems => 'Управление предметами';

  @override
  String get provTabTableBookings => 'Бронирование столов';

  @override
  String get provTabJobs => 'Вакансии';

  @override
  String get provServiceRequests => 'Запросы на обслуживание';

  @override
  String get provTabLessonRequests => 'Запросы на урок';

  @override
  String get provTabAppointments => 'Назначения';

  @override
  String get provTabMyServices => 'Мои услуги';

  @override
  String get provTabMyLessons => 'Мои уроки';

  @override
  String get provMyServicesPrices => 'Мои услуги и цены';

  @override
  String get provMyLessonsPrices => 'Мои уроки и цены';

  @override
  String get provPricesAdminManaged =>
      'Цены устанавливаются командой администратора. Контактная поддержка для их изменения.';

  @override
  String get provEmptyServices =>
      'Услуги на вашем аккаунте пока не зарегистрированы';

  @override
  String get provEmptyLessons =>
      'Уроки на вашем аккаунте пока не зарегистрированы';

  @override
  String get provHourlyRate => 'Почасовая ставка';

  @override
  String get provFixedPrice => 'Фиксированная цена';

  @override
  String get provPriceNotSet => 'Цена еще не установлена admin';

  @override
  String get searchRestaurants => 'Поиск ресторанов...';

  @override
  String get searchProducts => 'Поисковые продукты...';

  @override
  String get filters => 'Фильтры';

  @override
  String get openNow => 'Открыто';

  @override
  String get priceRange => 'Ценовой диапазон';

  @override
  String get freeDelivery => 'Бесплатная доставка';

  @override
  String get minOrder => 'Минь';

  @override
  String addMoreToReachMinOrder(String amount, String currency) {
    return 'Добавить $amount $currency больше для достижения минимального заказа';
  }

  @override
  String get highestRated => 'Самый высокий рейтинг';

  @override
  String get discount => 'Скидка';

  @override
  String get enterCouponCode => 'Введите код купона';

  @override
  String get resolved => 'решенный';

  @override
  String get pending => 'В ожидании';

  @override
  String get confirmed => 'Подтверждено';

  @override
  String get pickedUp => 'Взятый';

  @override
  String get inTransit => 'в транзитном';

  @override
  String get onboardingTitle6 => 'Магазин онлайн';

  @override
  String get onboardingDesc6 =>
      'От продуктов питания до электроники, от моды до мебели — делайте покупки в сотнях магазинов и получайте быструю доставку.';

  @override
  String get loginWithGoogle => 'Продолжайте с Google';

  @override
  String get loginWithApple => 'Продолжайте с Apple';

  @override
  String get loginWithFacebook => 'Продолжайте с Facebook';

  @override
  String get loginWithPhone => 'Продолжайте с телефоном';

  @override
  String get orContinueWith => 'Или продолжить с';

  @override
  String get agreementPrefix => 'Продолжая, вы соглашаетесь с нашим';

  @override
  String get termsOfService => 'Условия предоставления услуг';

  @override
  String get and => 'и';

  @override
  String get privacyPolicy => 'Политика конфиденциальности';

  @override
  String get superAppTagline => 'Ежедневное суперприложение';

  @override
  String get allServicesInOneApp => 'Все сервисы в одном приложении';

  @override
  String get fastDelivery => 'Быстрая доставка';

  @override
  String get fastDeliveryDesc => 'Получите ваши заказы в считанные минуты';

  @override
  String get trustedMerchants => 'Доверенные продавцы';

  @override
  String get trustedMerchantsDesc =>
      'Только проверенные и самые рейтинговые магазины';

  @override
  String get liveTracking => 'Отслеживание в реальном времени';

  @override
  String get liveTrackingDesc =>
      'Отслеживайте заказы в режиме реального времени';

  @override
  String get guestMode => 'Гостевой режим';

  @override
  String get guestModeHint =>
      'Войдите, чтобы получить доступ к вашим заказам, фаворитам и профилю.';

  @override
  String get noResults => 'Результаты не найдены';

  @override
  String get errorLoading =>
      'Что-то пошло не так. Пожалуйста, попробуйте еще раз.';

  @override
  String get nearbyEmptyHint =>
      'Торговцев поблизости не нашлось. Попробуйте расширить свой поиск.';

  @override
  String get nearbyServiceEmptyHint =>
      'Рядом нет исполнителей услуг. Попробуйте расширить поиск.';

  @override
  String homeDistanceKm(String km) {
    return '$km км.';
  }

  @override
  String homeDistanceMeters(String m) {
    return '$m м';
  }

  @override
  String get homeNearbyWidened =>
      'Не так много мест рядом, так что это самые близкие.';

  @override
  String get checkYourEmail => 'Проверьте свою электронную почту';

  @override
  String emailConfirmationSent(Object email) {
    return 'Мы отправили подтверждающую ссылку на $email. Пожалуйста, проверьте свой почтовый ящик и нажмите ссылку, чтобы активировать свою учетную запись.';
  }

  @override
  String get goToLogin => 'Перейти ко входу';

  @override
  String get admin => 'Администрировать';

  @override
  String get discover => 'Обзор';

  @override
  String get searchMerchantsProducts => 'Поиск продавцов, товаров...';

  @override
  String get all => 'Все';

  @override
  String get featured => 'Избранный';

  @override
  String get allMerchants => 'Все продавцы';

  @override
  String get noMerchantsFound => 'Торговцев не нашли';

  @override
  String get open => 'Открыть';

  @override
  String get closed => 'Закрыто';

  @override
  String get markAllRead => 'Марк все читал';

  @override
  String get noNotifications => 'Никаких уведомлений';

  @override
  String get noNotificationsMessage =>
      'Вы все пойманы! Здесь появятся новые уведомления.';

  @override
  String get totalUsers => 'Всего пользователей';

  @override
  String get totalMerchants => 'Продавцы';

  @override
  String get totalOrders => 'Общие заказы';

  @override
  String get revenue => 'Выручка';

  @override
  String get activeDrivers => 'Активные водители';

  @override
  String get recentActivity => 'Последняя активность';

  @override
  String get noDataAvailable => 'Нет данных';

  @override
  String get noRecentActivity => 'Никакой недавней активности';

  @override
  String get errorLoadingMetrics => 'Метрики загрузки ошибок';

  @override
  String get errorLoadingActivity => 'Загрузка по ошибке';

  @override
  String get userManagement => 'Управление пользователями';

  @override
  String get searchUsers => 'Поиск пользователей...';

  @override
  String get addUser => 'Добавить пользователя Admin';

  @override
  String get noUsersFound => 'Пользователи не нашли';

  @override
  String get activate => 'активировать';

  @override
  String get suspend => 'приостанавливать';

  @override
  String get role => 'Роль';

  @override
  String get create => 'создавать';

  @override
  String get orderManagement => 'Управление заказами';

  @override
  String get searchOrders => 'Поисковые ордера...';

  @override
  String get filterOrders => 'Заказы фильтров';

  @override
  String get noOrdersFound => 'Никаких заказов не найдено';

  @override
  String get noOrdersFoundHint => 'Новые заказы появятся здесь';

  @override
  String get markInTransit => 'Марка в транзите';

  @override
  String get markDelivered => 'Марк доставлен';

  @override
  String get cancelOrder => 'Отменить заказ';

  @override
  String get merchantManagement => 'Управление торговыми операциями';

  @override
  String get searchMerchantsAdmin => 'Поиск продавцов...';

  @override
  String get noMerchantsAdmin => 'Торговцев не нашли';

  @override
  String get filter => 'фильтр';

  @override
  String get verify => 'Проверить';

  @override
  String get setPending => 'Перевести в ожидание';

  @override
  String get platformSettings => 'Настройки платформы';

  @override
  String get generalSettings => 'Общие настройки';

  @override
  String get supportEmail => 'Поддержка электронной почты';

  @override
  String get maxDriversPerZone => 'Водители Max в зоне';

  @override
  String get defaultDeliveryRadiusKm => 'Радиус доставки по умолчанию max (км)';

  @override
  String get maintenanceMode => 'Режим технического обслуживания';

  @override
  String get maintenanceModeDesc => 'Временно отключить приложение';

  @override
  String get saveSettings => 'Сохранить настройки';

  @override
  String get settingsSaved => 'Сохраненные настройки';

  @override
  String get settingsFailed => 'Не удалось сохранить настройки';

  @override
  String get account => 'Аккаунт';

  @override
  String get privacySecurity => 'Конфиденциальность и безопасность';

  @override
  String get helpCenter => 'Центр помощи';

  @override
  String get about => 'О приложении';

  @override
  String get version => 'Версия 1.0.0';

  @override
  String get legal => 'Юридический';

  @override
  String get verified => 'проверенный';

  @override
  String get riyadhSaudiArabia => 'Эр-Рияд, Саудовская Аравия';

  @override
  String get searchingForLocation => 'Поиск местонахождения...';

  @override
  String get locationUnavailable => 'Местоположение недоступно';

  @override
  String get dineIn => 'Ужин в';

  @override
  String get takeaway => 'вынос';

  @override
  String get reserveATable => 'Забронировать стол';

  @override
  String get noBranches => 'Нет доступных филиалов';

  @override
  String get primaryBranch => 'Главный';

  @override
  String get distanceAway => 'уходить';

  @override
  String get km => 'км';

  @override
  String get prepTime => 'Время подготовки';

  @override
  String avgPrepTime(Object minutes) {
    return 'Авг. $minutes Минь';
  }

  @override
  String opensAt(Object time) {
    return 'Открытие $time';
  }

  @override
  String closesAt(Object time) {
    return 'Закрытие $time';
  }

  @override
  String get closedToday => 'Закрыто сегодня';

  @override
  String get openToday => 'Открыто сегодня';

  @override
  String get selectDate => 'Выберите дату';

  @override
  String get selectTime => 'Выбрать время';

  @override
  String get partySize => 'Размер партии';

  @override
  String get guests => 'гости';

  @override
  String get availableSlots => 'Доступные слоты';

  @override
  String get noSlotsAvailable => 'Нет доступных слотов на эту дату';

  @override
  String get confirmReservation => 'Подтвердить бронирование';

  @override
  String get reservationConfirmed => 'Подтверждено бронирование!';

  @override
  String get reservationPending => 'Бронирование в ожидании';

  @override
  String get reservationCancelled => 'Бронирование отменено';

  @override
  String get cancelReservation => 'Отменить бронирование';

  @override
  String get modifyReservation => 'Изменить резервацию';

  @override
  String get specialRequests => 'Специальные просьбы';

  @override
  String get specialRequestsHint =>
      'Любые диетические потребности или предпочтения сидения?';

  @override
  String get duration => 'Продолжительность';

  @override
  String minutesValue(Object value) {
    return '$value Минь';
  }

  @override
  String get myReservations => 'Мои бронирования';

  @override
  String get noReservations => 'Оговорок пока нет';

  @override
  String get noReservationsMessage =>
      'Забронируйте столик в любимом ресторане.';

  @override
  String get upcomingReservations => 'приближающийся';

  @override
  String get pastReservations => 'Прошлое';

  @override
  String get activeOffers => 'Активные предложения';

  @override
  String get noOffersAvailable => 'Нет доступных предложений';

  @override
  String validUntil(Object date) {
    return 'Действует до $date';
  }

  @override
  String minOrderRequired(Object amount, Object currency) {
    return 'Мин. заказ $amount $currency';
  }

  @override
  String get useOffer => 'Используйте предложение';

  @override
  String get offerExpired => 'Предложение истекло';

  @override
  String get automaticOffers => 'Автоматические предложения';

  @override
  String percentageOff(Object value) {
    return '$value% скидка';
  }

  @override
  String fixedOff(Object amount, Object currency) {
    return '$amount $currency скидка';
  }

  @override
  String get deliveryZones => 'Зоны доставки';

  @override
  String get deliveryAvailableFeeAtCheckout =>
      'Доставка доступна для этого магазина — плата за доставку и время указаны при оформлении заказа';

  @override
  String get deliversTo => 'Доставка до';

  @override
  String zoneDeliveryFee(Object currency, Object fee) {
    return 'Доставка: $fee $currency';
  }

  @override
  String zoneMinOrder(Object amount, Object currency) {
    return 'Мин. Заказ: $amount $currency';
  }

  @override
  String estimatedDeliveryTime(Object minutes) {
    return '- $minutes мин.';
  }

  @override
  String get chooseOptions => 'Выберите варианты';

  @override
  String get requiredOption => 'Требуемый';

  @override
  String get optionalOption => 'необязательный';

  @override
  String get selectOne => 'Выберите один';

  @override
  String selectUpTo(Object count) {
    return 'Выберите $count';
  }

  @override
  String additionalCost(Object amount, Object currency) {
    return '+$amount $currency';
  }

  @override
  String get searchMenu => 'Поисковое меню...';

  @override
  String get noProductsInCategory => 'Нет предметов в этой категории';

  @override
  String get popularItems => 'Популярные предметы';

  @override
  String get mostRequested => 'Больше всего запрашиваемых';

  @override
  String get allCategories => 'Все';

  @override
  String get outOfStock => 'Из запаса';

  @override
  String get inStock => 'В запасе';

  @override
  String get writeReview => 'Написать рецензию';

  @override
  String get ratingBreakdown => 'Разбивка рейтинга';

  @override
  String ratingBreakdownIncludesProducts(Object count) {
    return 'Включает оценки ресторана и товаров ($count)';
  }

  @override
  String basedOnReviews(Object count) {
    return 'На основе отзывов $count';
  }

  @override
  String get noReviewsYet => 'Пока нет отзывов';

  @override
  String get noComment => 'Нет комментариев';

  @override
  String get beTheFirst => 'Станьте первым, кто пересмотрит!';

  @override
  String get yourRating => 'Ваш рейтинг';

  @override
  String get yourReview => 'Ваш отзыв';

  @override
  String get submitReview => 'Представление обзора';

  @override
  String get reviewAlreadySubmitted => 'Вы уже пересмотрели этот заказ.';

  @override
  String get reviewSubmitted => 'Обзор представлен! Спасибо.';

  @override
  String get reviewNeedsDeliveredOrder =>
      'Вы можете оценить этот магазин после того, как получите от него свой первый заказ.';

  @override
  String get reviewAlreadyRatedStore => 'Вы уже оценили этот магазин.';

  @override
  String get serviceReviewNeedsCompletedBooking =>
      'Вы можете оценить эту услугу после завершения первого бронирования.';

  @override
  String get selectBranchFirst => 'Пожалуйста, сначала выберите ветку';

  @override
  String get today => 'Сегодня';

  @override
  String get tomorrow => 'Завтра';

  @override
  String get fullMenu => 'Полное меню';

  @override
  String get viewFullMenu => 'Смотреть полное меню';

  @override
  String get allOffers => 'Все предложения';

  @override
  String get allReviews => 'Все отзывы';

  @override
  String get contactInfo => 'Контактная информация';

  @override
  String get directions => 'Направления';

  @override
  String get shareRestaurant => 'Поделиться рестораном';

  @override
  String get reportRestaurant => 'Доклад';

  @override
  String get merchantDashboard => 'Панель продавца';

  @override
  String get overview => 'Обзор';

  @override
  String get days => 'дни';

  @override
  String get analytics => 'Аналитика';

  @override
  String get quickActions => 'Быстрые действия';

  @override
  String get todayOrders => 'Сегодняшние заказы';

  @override
  String get viewOrders => 'Посмотреть заказы';

  @override
  String get manageProducts => 'Управление продуктами';

  @override
  String get createOffer => 'Создать предложение';

  @override
  String get manageOffers => 'Управлять предложениями';

  @override
  String get yourOffers => 'Ваши предложения';

  @override
  String get addOffer => 'Добавить предложение';

  @override
  String get editOffer => 'Изменить предложение';

  @override
  String get deleteOffer => 'Удалить предложение';

  @override
  String get offerTitle => 'Заголовок предложения';

  @override
  String get enterOfferTitle => 'Введите предложение title';

  @override
  String get offerDescription => 'Описание (факультативно)';

  @override
  String get enterOfferDescription => 'Введите описание предложения';

  @override
  String get discountType => 'Тип скидки';

  @override
  String get percentage => 'процентная доля';

  @override
  String get fixedAmount => 'Фиксированная сумма';

  @override
  String get discountValue => 'Скидочная стоимость';

  @override
  String get enterDiscountValue => 'Введите дисконтную стоимость';

  @override
  String get minimumOrder => 'Мин. заказ';

  @override
  String get enterMinimumOrder => 'ввести минимальную сумму заказа';

  @override
  String get maximumDiscount => 'Максимальная скидка (необязательно)';

  @override
  String get enterMaximumDiscount => 'Введите максимальную скидку';

  @override
  String get startDate => 'Дата начала';

  @override
  String get endDate => 'Дата окончания';

  @override
  String get activateOffer => 'Активировать предложение';

  @override
  String get deactivateOffer => 'Деактивировать предложение';

  @override
  String get confirmDeleteOffer =>
      'Вы уверены, что хотите удалить это предложение?';

  @override
  String get offerCreated => 'Предложение, созданное успешно';

  @override
  String get offerUpdated => 'Успешно обновлённое предложение';

  @override
  String get offerDeleted => 'Предложение успешно удалено';

  @override
  String get noOffersYet => 'Нет предложений пока';

  @override
  String get noOffersMessage =>
      'Создайте свое первое предложение для привлечения клиентов';

  @override
  String get searchOffers => 'Поисковые предложения...';

  @override
  String get orders => 'Заказы';

  @override
  String get accepted => 'принятый';

  @override
  String get customer => 'Клиент';

  @override
  String get accept => 'Принять';

  @override
  String get reject => 'Отклонить';

  @override
  String get startPreparing => 'Начать готовиться';

  @override
  String get markReady => 'Марк готов';

  @override
  String get editProduct => 'Редактировать продукт';

  @override
  String get addProduct => 'Добавить продукт';

  @override
  String get productPrice => 'Цена';

  @override
  String get comparePrice => 'Старая цена (compare-at)';

  @override
  String get productDescription => 'Описание';

  @override
  String get productCategory => 'Категория';

  @override
  String get productStock => 'Количество запасов';

  @override
  String get productAvailable => 'Доступен для клиентов';

  @override
  String get productImageUrl => 'URL изображения (необязательно)';

  @override
  String get saveProduct => 'Экономить продукт';

  @override
  String get productSaved => 'Сэкономленный продукт';

  @override
  String get productSaveFailed => 'Спасти не удалось, попробовать еще раз';

  @override
  String get saveChanges => 'Сохранить изменения';

  @override
  String get invalidImageUrl => 'Недействительный URL изображения';

  @override
  String get addProductImage => 'Добавить изображение продукта';

  @override
  String get productName => 'Название продукта';

  @override
  String get enterProductName => 'Введите название продукта';

  @override
  String get fieldRequired => 'Это поле необходимо';

  @override
  String get description => 'Описание';

  @override
  String get enterDescription => 'Введите описание';

  @override
  String get price => 'Цена';

  @override
  String get invalidPrice => 'Пожалуйста, введите действительную цену';

  @override
  String get category => 'Категория';

  @override
  String get enterCategory => 'Введите категорию';

  @override
  String get imageUrl => 'Изображение URL';

  @override
  String get available => 'Доступно';

  @override
  String get unavailable => 'Недоступно';

  @override
  String get productAvailableHint => 'Доступность продукта Toggle';

  @override
  String get featuredProductHint =>
      'Покажите этот продукт на домашней странице';

  @override
  String get productUpdated => 'Успешно обновленный продукт';

  @override
  String get productCreated => 'Продукт, созданный успешно';

  @override
  String get noProductsFound => 'Продуктов не найдено';

  @override
  String get noResultsFound => 'Результаты не найдены';

  @override
  String get deleteProduct => 'Удалить продукт';

  @override
  String get areYouSureYouWantToDelete => 'Вы уверены, что хотите удалить';

  @override
  String get areYouSureYouWantToLogout => 'Ты уверен, что хочешь выйти?';

  @override
  String get productDeleted => 'Продукт удален';

  @override
  String get reservationDetails => 'Подробности бронирования';

  @override
  String partyOf(Object count) {
    return 'Партия $count';
  }

  @override
  String atTime(Object time) {
    return 'в $time';
  }

  @override
  String onDate(Object date) {
    return 'О компании $date';
  }

  @override
  String table(Object number) {
    return 'Таблица $number';
  }

  @override
  String get seatInfo => 'Информация о сидении';

  @override
  String get noItems => 'Никаких предметов';

  @override
  String get addItem => 'Добавить пункт';

  @override
  String get removeItem => 'Удалить';

  @override
  String maxQuantity(Object quantity) {
    return 'Макс. $quantity';
  }

  @override
  String minQuantity(Object quantity) {
    return 'Мин. $quantity';
  }

  @override
  String get monday => 'понедельник';

  @override
  String get tuesday => 'вторник';

  @override
  String get wednesday => 'среда';

  @override
  String get thursday => 'четверг';

  @override
  String get friday => 'Пятница';

  @override
  String get saturday => 'суббота';

  @override
  String get sunday => 'воскресенье';

  @override
  String get tryDifferentDate => 'Попробуйте другую дату или размер вечеринки.';

  @override
  String get perGuest => 'в гостях';

  @override
  String get myFavorites => 'Избранное';

  @override
  String get favoriteMerchants => 'Продавцы';

  @override
  String get favoriteProviders => 'Продавцы (услуги)';

  @override
  String get favoriteProducts => 'Продукты';

  @override
  String get noFavorites => 'Любимых пока нет';

  @override
  String get noFavoritesMessage =>
      'Нажмите на значок сердца у любого магазина или товара, чтобы сохранить его здесь.';

  @override
  String get noFavoriteProvidersMessage =>
      'Нажмите на сердце любого продавца, чтобы спасти его здесь.';

  @override
  String get noFavoriteMerchantsMessage =>
      'Нажмите на сердце в любом магазине, чтобы сохранить его здесь.';

  @override
  String get noFavoriteProductsMessage =>
      'Нажмите на сердце на любой продукт, чтобы сохранить его здесь.';

  @override
  String get addedToFavorites => 'Добавлено в избранное';

  @override
  String get removedFromFavorites => 'Удалены из фаворитов';

  @override
  String get favoritesTab => 'Избранное';

  @override
  String get noGalleryImages => 'Изображений галереи пока нет.';

  @override
  String get addOns => 'надстройки';

  @override
  String get orderCompletedTitle => 'Распоряжение размещено!';

  @override
  String get orderCompletedMessage =>
      'Ваш заказ был успешно выполнен. Вы можете отслеживать его в режиме реального времени.';

  @override
  String estimatedArrivalTime(Object minutes) {
    return 'Расчетное прибытие: $minutes мин.';
  }

  @override
  String get glassCardLabel => 'Стеклянная карта';

  @override
  String get skeletonLoading => 'Загрузка...';

  @override
  String get menuCategories => 'Категории';

  @override
  String get popularFirst => 'Первый популярный';

  @override
  String get priceLowToHigh => 'Цена: низкая к высокой';

  @override
  String get priceHighToLow => 'Цена: высокая-низкая';

  @override
  String get filterByCategory => 'Фильтр по категориям';

  @override
  String itemAddedToCartSuccess(Object name) {
    return '$name добавлен в корзину';
  }

  @override
  String get viewFullMenuHint => 'Просмотреть полное меню';

  @override
  String get restaurantGallery => 'Ресторанная галерея';

  @override
  String get shareThisRestaurant => 'Поделитесь этим рестораном с друзьями';

  @override
  String get reportIssue => 'Сообщить о проблеме';

  @override
  String get callRestaurant => 'Позвоните в ресторан';

  @override
  String get wallet => 'Кошелёк';

  @override
  String get availableBalance => 'Доступный баланс';

  @override
  String get topUp => 'Пополнить';

  @override
  String get transactions => 'Сделки';

  @override
  String get recentTransactions => 'Недавние сделки';

  @override
  String get noTransactions => 'Никаких сделок пока нет';

  @override
  String get topUpToGetStarted => 'Заполните свой кошелек, чтобы начать';

  @override
  String get walletNoActivity => 'Ваш кошелек еще не активен.';

  @override
  String get selectAmount => 'Выберите сумму';

  @override
  String get bankTransfer => 'Банковский перевод';

  @override
  String get confirmTopUp => 'Подтвердить Top Up';

  @override
  String get loginToViewWallet =>
      'Пожалуйста, войдите, чтобы просмотреть ваш кошелек';

  @override
  String get loginToViewFavorites => 'Войдите, чтобы увидеть избранное';

  @override
  String get loginToViewReservations =>
      'Войдите, чтобы увидеть ваши бронирования';

  @override
  String get loginToViewServiceBookings =>
      'Войдите, чтобы увидеть ваши записи на услуги';

  @override
  String get loginToViewOrders => 'Войдите, чтобы увидеть ваши заказы';

  @override
  String get loginToViewAddresses =>
      'Войдите, чтобы увидеть ваши сохранённые адреса';

  @override
  String get driverDashboard => 'Панель курьера';

  @override
  String get deliveryAccess => 'Ваш доступ';

  @override
  String get deliveryAccessSubtitle => 'Оперативный профиль доставки';

  @override
  String get accessManagedInAdmin =>
      'Управление ролью и разрешением осуществляется в Delwaqty Admin.';

  @override
  String get ownerFullControl =>
      'Владелец - полный оперативный контроль доставки.';

  @override
  String get accessRole => 'Нынешняя роль';

  @override
  String get accessStatus => 'статус';

  @override
  String get accessUnavailable => 'Детали доступа недоступны прямо сейчас.';

  @override
  String get online => 'Онлайн';

  @override
  String get offline => 'Оффлайн';

  @override
  String get totalDeliveries => 'Общие поставки';

  @override
  String get earnings => 'Заработок';

  @override
  String get vehicleInfo => 'Автомобильная информация';

  @override
  String get availableDeliveries => 'Доступные поставки';

  @override
  String get todayRevenue => 'Доходы сегодняшнего дня';

  @override
  String get pendingOrders => 'В ожидании заказов';

  @override
  String get inProgress => 'В прогрессе';

  @override
  String fieldRequiredWithName(Object field) {
    return '$field требуется';
  }

  @override
  String get emailRequired => 'Электронная почта требуется';

  @override
  String get emailInvalid => 'Введите действительный адрес электронной почты';

  @override
  String get phoneRequired => 'Требуется номер телефона';

  @override
  String get phoneInvalid => 'Введите действительный номер телефона';

  @override
  String get passwordRequired => 'Пароль необходим';

  @override
  String get passwordTooShort => 'Пароль должен быть не менее 8 символов.';

  @override
  String fieldMustBeAtLeast(Object field, Object min) {
    return '$field должен быть как минимум $min';
  }

  @override
  String fieldMustBeAtMost(Object field, Object max) {
    return '$field должен иметь максимум символов $max';
  }

  @override
  String get passwordsDoNotMatch => 'Пароли не совпадают';

  @override
  String get security => 'Безопасность';

  @override
  String get privacy => 'Конфиденциальность';

  @override
  String get changePassword => 'Изменить пароль';

  @override
  String get loginActivity => 'История входов';

  @override
  String get dataPrivacy => 'Данные и конфиденциальность';

  @override
  String get locationSharing => 'Местоположение Shareing';

  @override
  String get notificationPreferences => 'Предпочтения уведомлений';

  @override
  String get sharePhoneWithCaptain => 'Поделитесь своим номером с курьером';

  @override
  String get sharePhoneWithCaptainSubtitle =>
      'Выключен по умолчанию. Включите его, чтобы показать свой номер курьеру и магазину, пока идет заказ.';

  @override
  String get phoneShareTitle => 'Поделитесь своим номером с курьером?';

  @override
  String get phoneShareBody =>
      'Курьер может позвонить вам, если не сможет найти адрес. Мы разделяем его только для этого заказа.';

  @override
  String get phoneShareAction => 'Поделитесь моим номером';

  @override
  String get phoneShareNotNow => 'Не сейчас.';

  @override
  String get phoneShareDone => 'Ваш номер делится с курьером для этого заказа.';

  @override
  String get captainSharePhoneSetting => 'Поделитесь своим номером с клиентом';

  @override
  String get captainSharePhoneSettingSubtitle =>
      'Выключен по умолчанию. Включите его, чтобы показать свой номер клиенту, пока вы доставляете.';

  @override
  String get captainPhoneShareTitle => 'Поделитесь своим номером с клиентом?';

  @override
  String get captainPhoneShareBody =>
      'Они могут позвонить вам, если не смогут найти пикап. Мы разделяем его только для этого заказа.';

  @override
  String get captainPhoneShareDone =>
      'Ваш номер делится с клиентом для этого заказа.';

  @override
  String get currentLocation => 'Текущее местоположение';

  @override
  String get whereTo => 'Куда?';

  @override
  String get work => 'Работа';

  @override
  String get economy => 'Экономика';

  @override
  String get comfort => 'Удобство';

  @override
  String get premium => 'Премиум';

  @override
  String get rateDriverPrompt => 'Как твой водитель?';

  @override
  String get addFeedback => 'Добавьте свои отзывы...';

  @override
  String get submitRating => 'Представить рейтинг';

  @override
  String get pickup => 'Самовывоз';

  @override
  String get dropoff => 'Дропофф';

  @override
  String get distance => 'расстояние';

  @override
  String get time => 'Время';

  @override
  String get type => 'Тип';

  @override
  String get close => 'Закрыть';

  @override
  String get driverArriving => 'Водитель прибывает';

  @override
  String get arrived => 'Прибывший';

  @override
  String get driverEnRoute => 'Водитель в пути';

  @override
  String get cancelReasonWrongAddress => 'Неправильный адрес введен';

  @override
  String get cancelReasonChangedMind => 'Передумала.';

  @override
  String get cancelReasonDriverDelay => 'Водитель задерживается слишком долго';

  @override
  String get cancelReasonOther => 'Другая причина';

  @override
  String get cheapest => 'самый дешевый';

  @override
  String get medium => 'Среднеразмерный автомобиль';

  @override
  String get luxury => 'Роскошный автомобиль';

  @override
  String get enterDestination => 'Введите адрес назначения';

  @override
  String get savedPlace => 'Спасенное место';

  @override
  String get setDestination => 'Установить направление';

  @override
  String get destination => 'Направление';

  @override
  String get matched => 'Водитель сравнялся';

  @override
  String get pleaseLogIn => 'Пожалуйста, войдите';

  @override
  String errorWithMessage(Object message) {
    return 'Ошибка: $message';
  }

  @override
  String get becomeADriver => 'Станьте водителем';

  @override
  String get joinFleetSubtitle =>
      'Присоединяйтесь к нашему флоту и начинайте зарабатывать!';

  @override
  String get registerNow => 'Регистрируйтесь сейчас';

  @override
  String get notSet => 'Не установлен';

  @override
  String get clear => 'Чисто.';

  @override
  String get dateOfBirth => 'Дата рождения';

  @override
  String get dateOfBirthPrivacy =>
      'Дата вашего рождения является частной. Он используется только для того, чтобы дарить награды на день рождения и никогда не показывается другим пользователям.';

  @override
  String get verificationRejectedTitle => 'Проверка отклонена';

  @override
  String get verificationRejectedMessage =>
      'Ваши регистрационные документы были отклонены. Пожалуйста, свяжитесь со службой поддержки или попробуйте зарегистрироваться снова.';

  @override
  String verificationRejectionReason(Object reason) {
    return 'Причина: $reason';
  }

  @override
  String get verificationRejectReasonTitle => 'Причина отказа';

  @override
  String get verificationRejectReasonHint =>
      'Требуется. Это будет показано депутату.';

  @override
  String get reapplyVerification => 'Повторное применение';

  @override
  String get reapplyVerificationConfirmation => 'Повторно подавать документы?';

  @override
  String get reapplyVerificationSuccess =>
      'Проверка, представленная на рассмотрение';

  @override
  String get verificationReapplyFailed =>
      'Не удалось возобновить проверку. Пожалуйста, попробуйте еще раз.';

  @override
  String get noDeliveriesAvailable => 'Нет доступных поставок';

  @override
  String get enterValidAmount => 'Введите допустимую сумму, превышающую ноль';

  @override
  String get topUpSuccessful => 'Топ-ап успешный';

  @override
  String topUpFailed(Object error) {
    return 'Топ-ап провалился: $error';
  }

  @override
  String get applePay => 'Apple Pay';

  @override
  String get noTrackingData => 'Нет данных отслеживания';

  @override
  String get trackingUpdatesHint => 'Обновления отслеживания появятся здесь.';

  @override
  String get user => 'Пользователь';

  @override
  String get justNow => 'Только сейчас.';

  @override
  String get currencySymbol => 'EGP';

  @override
  String amountWithCurrency(Object amount, Object currency) {
    return '$amount $currency';
  }

  @override
  String get goOnline => 'Перейти онлайн';

  @override
  String get goOffline => 'Перейти в Offline';

  @override
  String get youAreOnline => 'Вы находитесь онлайн';

  @override
  String get youAreOffline => 'Вы оффлайн';

  @override
  String get arrivedAtPickup => 'Прибытие в Пикап';

  @override
  String get waitingForPassenger => 'В ожидании клиента';

  @override
  String get enterPickupOtp => 'Введите код пикапа';

  @override
  String get otpVerification => 'Проверочный код';

  @override
  String get invalidOtp => 'Недействительный код';

  @override
  String get todayEarnings => 'Сегодня';

  @override
  String get weeklyEarnings => 'На этой неделе';

  @override
  String get monthlyEarnings => 'В этом месяце';

  @override
  String get withdraw => 'Вывести';

  @override
  String get withdrawRequest => 'Отозвать запрос';

  @override
  String get bonuses => 'Бонусы';

  @override
  String get driverDocuments => 'Документы';

  @override
  String get drivingLicense => 'Водительское удостоверение';

  @override
  String get vehicleRegistration => 'Регистрация транспортного средства';

  @override
  String get identityDocument => 'Идентификационный документ';

  @override
  String get uploadDocument => 'Скачать документ';

  @override
  String get verificationPending => 'В ожидании';

  @override
  String get rejected => 'Отклонено';

  @override
  String get deliveryHub => 'Концентратор доставки';

  @override
  String get vehicleManagement => 'Управление транспортными средствами';

  @override
  String get addVehicle => 'Добавить автомобиль';

  @override
  String get vehicleModel => 'Модель автомобиля';

  @override
  String get vehiclePlateLabel => 'Номер таблички';

  @override
  String get vehicleColorLabel => 'цвет';

  @override
  String get searchingForDriver => 'В поисках близкого водителя...';

  @override
  String get driverOnTheWay => 'Водитель уже в пути';

  @override
  String get driverArrived => 'Ваш водитель прибыл';

  @override
  String get distanceLabel => 'расстояние';

  @override
  String get minutesShort => 'мин.';

  @override
  String get kmShort => 'км';

  @override
  String get savedPlaces => 'Спасенные места';

  @override
  String get addHome => 'Добавить домой';

  @override
  String get addWork => 'Добавить работу';

  @override
  String get homeAddress => 'Домой';

  @override
  String get workAddress => 'Рабочий адрес';

  @override
  String get favoritePlaces => 'Избранные места';

  @override
  String get searchDestination => 'Куда?';

  @override
  String get confirmPickup => 'Подтвердить пикап';

  @override
  String get promoCode => 'Промо-код';

  @override
  String get applyPromo => 'Применять';

  @override
  String get promoApplied => 'Продвижение применяется';

  @override
  String get promoInvalid => 'Недействительный промо-код';

  @override
  String get copyCode => 'Код копирования';

  @override
  String get codeCopied => 'Код скопирован!';

  @override
  String get dataExported => 'Ваши данные были скопированы в буфер обмена';

  @override
  String get cash => 'Наличные';

  @override
  String get card => 'Карта';

  @override
  String get rateYourDriver => 'Оцените своего водителя';

  @override
  String get complaint => 'Жалоба';

  @override
  String get fileComplaint => 'Подать жалобу';

  @override
  String get support => 'Поддержка';

  @override
  String get favoriteDrivers => 'Избранные водители';

  @override
  String daysAgo(Object count) {
    return '$count дн. назад';
  }

  @override
  String hoursAgo(Object count) {
    return '$count ч. назад';
  }

  @override
  String minutesAgo(Object count) {
    return '$count мин. назад';
  }

  @override
  String get weekdayMon => 'Пн';

  @override
  String get weekdayTue => 'Тюи';

  @override
  String get weekdayWed => 'Свадьба';

  @override
  String get weekdayThu => 'Ту';

  @override
  String get weekdayFri => 'Фри';

  @override
  String get weekdaySat => 'Садись';

  @override
  String get weekdaySun => 'Солнце';

  @override
  String get comingSoon => 'Скоро будет';

  @override
  String get builtWithLove => 'Построенный с любовью командой Delwaqty';

  @override
  String get dataCreditsTitle => 'Кредиты на данные';

  @override
  String get dataCreditsBody =>
      'Границы и географические названия: OCHA COD-AB Egypt (CC BY-IGO)\nИмена мест: GeoNames (CC BY 4.0) и OpenStreetMap (ODbL)';

  @override
  String get pageNotFound => 'Страница не найдена';

  @override
  String get driverFound => 'Водитель найден!';

  @override
  String get noDriversFound =>
      'Водителей поблизости нет. Пожалуйста, попробуйте еще раз в ближайшее время.';

  @override
  String get pickupCode => 'Пикап код';

  @override
  String get shareCodeWithDriver =>
      'Поделитесь этим кодом со своим водителем на пикапе';

  @override
  String get luggage => 'багаж';

  @override
  String get choosePayment => 'Способ оплаты';

  @override
  String get promoRemoved => 'Промо убрали';

  @override
  String get confirmDestination => 'Подтвердить пункт назначения';

  @override
  String get waitingForAcceptance => 'Связь с ближайшими водителями...';

  @override
  String driversNearby(Object count) {
    return 'Близлежащие водители $count';
  }

  @override
  String get yourDriver => 'Ваш водитель';

  @override
  String get vehicleDetails => 'Подробности автомобиля';

  @override
  String arrivesInMinutes(Object minutes) {
    return 'Прибытие в $minutes Min';
  }

  @override
  String get loadingMap => 'Карта загрузки...';

  @override
  String seatsAndBags(Object bags, Object seats) {
    return 'Места $seats, сумки $bags';
  }

  @override
  String seatsOnly(Object seats) {
    return 'Места $seats';
  }

  @override
  String get documents => 'Документы';

  @override
  String get performance => 'Выступление';

  @override
  String get ratings => 'рейтинги';

  @override
  String get navigate => 'плавать';

  @override
  String get arrive => 'Прибытие';

  @override
  String get incomingRequest => 'Входящий запрос на поездку';

  @override
  String get estimatedEarnings => 'Ориентировочная прибыль';

  @override
  String get acceptanceRate => 'Ставка приема';

  @override
  String get pendingWithdrawals => 'В ожидании снятия';

  @override
  String get withdrawFunds => 'Вывод средств';

  @override
  String get requestWithdrawal => 'Просьба об отзыве';

  @override
  String get withdrawalRequested => 'Требуется снятие';

  @override
  String get earningsCredited => 'Прибыль, зачисленная';

  @override
  String get waitingForRides => 'В ожидании запросов на доставку';

  @override
  String get goOnlineToReceive =>
      'Зайдите в Интернет, чтобы получить запросы на поездку';

  @override
  String get arrivingAtPickup => 'Отправляйся на пикап';

  @override
  String get enterOtpToStart => 'Введите код клиента, чтобы начать доставку';

  @override
  String get confirmArrival => 'Я прибыл.';

  @override
  String get away => 'уходить';

  @override
  String get plateNumber => 'Номер таблички';

  @override
  String get vehicleMake => 'Делать';

  @override
  String get phoneNumber => 'Телефонный номер';

  @override
  String get seats => 'Сиденья';

  @override
  String get withdrawalMethod => 'Метод вывода';

  @override
  String get minimumFareNotMet => 'Минимальная сумма доставки не выполнена';

  @override
  String get amountExceedsBalance => 'Сумма превышает баланс';

  @override
  String get enterAmount => 'Введите сумму';

  @override
  String get earningsHistory => 'Зарабатывающая история';

  @override
  String get trip => 'Путешествие';

  @override
  String get bonus => 'Бонус';

  @override
  String get withdrawalType => 'Снятие';

  @override
  String get adjustment => 'Корректировка';

  @override
  String get driverBusy => 'У вас уже есть активная поездка';

  @override
  String get done => 'Готово';

  @override
  String get recentSearches => 'недавнее';

  @override
  String get favorites => 'Избранное';

  @override
  String get airport => 'Аэропорт';

  @override
  String get hospital => 'Больница';

  @override
  String get shopping => 'Шопинг';

  @override
  String get more => 'Больше';

  @override
  String get searchResults => 'Результаты';

  @override
  String get searchOnMap => 'Нарисовано на карте';

  @override
  String get chooseOnMap => 'Выбрать на карте';

  @override
  String get saveThisPlace => 'Сохранить это место';

  @override
  String get clearAll => 'Все чисто.';

  @override
  String get networkError => 'Ошибка сети. Проверьте свою связь.';

  @override
  String get replySent => 'Присланный ответ';

  @override
  String get updatedSuccessfully => 'Успешно обновлено';

  @override
  String get tryAgain => 'Попробуйте еще раз.';

  @override
  String get addFavorite => 'Добавить любимый';

  @override
  String get removeFavorite => 'Удалить';

  @override
  String get placeSaved => 'Место спасено';

  @override
  String get locationServicesOff => 'Услуги по размещению отключены';

  @override
  String get rateLimitReached =>
      'Слишком много запросов, пожалуйста, подождите минутку.';

  @override
  String get confirmLocation => 'Подтвердить местоположение';

  @override
  String get setOnMap => 'Нарисовано на карте';

  @override
  String get searchPlaceholderCity => 'Поиск места или адреса';

  @override
  String get onboardingCompleted => 'Посадка на борт завершена';

  @override
  String get onboardingTitle => 'Регистрация доставки';

  @override
  String get personalInfo => 'Персональная информация';

  @override
  String get nationalId => 'Национальный идентификационный номер';

  @override
  String get profilePhoto => 'Фото профиля';

  @override
  String get uploadPhoto => 'Загрузить фото';

  @override
  String get uploadDrivingLicense => 'Загрузить водительскую лицензию';

  @override
  String get uploadVehicleRegistration =>
      'Загрузить регистрацию транспортного средства';

  @override
  String get insurance => 'Страхование';

  @override
  String get uploadInsurance => 'Загрузить страховой документ';

  @override
  String get vehicleCategory => 'Категория транспортного средства';

  @override
  String get vehicleTukTuk => 'Тук Тук';

  @override
  String get vehicleTricycle => 'Трицикл';

  @override
  String get vehicleMotorcycle => 'мотоцикл';

  @override
  String get vehicleScooter => 'Скутер';

  @override
  String get vehicleElectricScooter => 'Электрический скутер';

  @override
  String get vehicleMiniScooter => 'Мини-скутер';

  @override
  String get vehicleBicycle => 'Велосипед';

  @override
  String get vehicleCar => 'Автомобиль';

  @override
  String get vehicleVan => 'Фургон';

  @override
  String get vehiclePickup => 'Пикап';

  @override
  String get vehicleLightTransport => 'Легкий транспорт';

  @override
  String get vehicleYear => 'Автомобильный год';

  @override
  String get vehicleColor => 'Цвет автомобиля';

  @override
  String get next => 'Далее';

  @override
  String get previous => 'Предыдущее';

  @override
  String get submitRegistration => 'Подать заявку на регистрацию';

  @override
  String get registrationSubmitted => 'Регистрация успешно проведена';

  @override
  String get registrationPendingApproval =>
      'Ваша регистрация находится в ожидании одобрения администратора';

  @override
  String get editVehicle => 'Редактировать автомобиль';

  @override
  String get vehicleActive => 'Активный';

  @override
  String get vehicleInactive => 'неактивный';

  @override
  String get vehicleVerified => 'проверенный';

  @override
  String get vehicleNotVerified => 'не подтверждено';

  @override
  String get noVehicles => 'Автомобили пока не зарегистрированы';

  @override
  String get documentManagement => 'Управление документами';

  @override
  String get vehiclePhoto => 'Фото автомобиля';

  @override
  String get documentPending => 'В ожидании обзора';

  @override
  String get documentVerified => 'проверенный';

  @override
  String get documentRejected => 'отклонено';

  @override
  String get noDocuments => 'Документов еще не загружено';

  @override
  String get replaceDocument => 'Заменить документ';

  @override
  String get expiresOn => 'Истекает';

  @override
  String get rejectionReason => 'Причина отказа';

  @override
  String get walletBreakdown => 'Распад кошелька';

  @override
  String get bonusBalance => 'Бонусы';

  @override
  String get incentiveBalance => 'Стимулы';

  @override
  String get totalWithdrawn => 'Тотальное снятие';

  @override
  String get cancellationRate => 'Отмена ставки';

  @override
  String stepOf(Object current, Object total) {
    return 'Шаг $current $total';
  }

  @override
  String get tapToUpload => 'Tap to download скачать';

  @override
  String get uploadComingSoon =>
      'Функциональность загрузки будет доступна в ближайшее время';

  @override
  String get tawsila => 'прокатиться';

  @override
  String get tawsilaDesc => 'Забронируйте поездку в любое время';

  @override
  String get directDelivery => 'Прямая доставка';

  @override
  String get whereToDeliver => 'Куда доставить?';

  @override
  String get pickupFrom => 'Возьми трубку?';

  @override
  String get describeYourOrder => 'Опишите свой заказ';

  @override
  String get requestDelivery => 'Запросить доставку';

  @override
  String get superAdmin => 'Суперадмин';

  @override
  String get deliverTo => 'доставить в';

  @override
  String get setMyLocation => 'Установите мое местоположение';

  @override
  String get placeDescription => 'Опишите местоположение или ориентир';

  @override
  String get placeDescriptionHint =>
      'Пример: Рядом с супермаркетом, здание 5, квартира 3';

  @override
  String get customerPhone => 'Телефонный номер';

  @override
  String get customerPhoneHint => 'Ваш номер телефона для водителя';

  @override
  String get saveNumber => 'Сохранить номер';

  @override
  String get numberSaved => 'Телефонный номер сохранен';

  @override
  String get shoppingList => 'Список покупок';

  @override
  String get itemName => 'Имя пункта';

  @override
  String get itemPrice => 'Предполагаемая цена';

  @override
  String get itemQuantity => 'количество';

  @override
  String get approvePurchase => 'Утвердить покупку';

  @override
  String get rejectPurchase => 'Отклонить';

  @override
  String get totalCost => 'Общая стоимость';

  @override
  String get serviceFee => 'Сервисная плата';

  @override
  String get grandTotal => 'Общая сумма';

  @override
  String get invoice => 'счет-фактура';

  @override
  String get invoiceDetails => 'Подробности счета';

  @override
  String get previousOrders => 'Мои предыдущие заказы';

  @override
  String get noPreviousOrders => 'Никаких предыдущих заказов пока нет';

  @override
  String get priceListReceived => 'Прайс-лист получен';

  @override
  String get priceListDescription =>
      'Пожалуйста, ознакомьтесь с расходами и утвердите';

  @override
  String get orderItems => 'Заказать предметы';

  @override
  String get priceBreakdown => 'Ценовой разрыв';

  @override
  String get deliveryCostLabel => 'Доставка';

  @override
  String get serviceFeeLabel => 'Услуга';

  @override
  String get errorLoadingData => 'Ошибка загрузки данных';

  @override
  String get family => 'Семья';

  @override
  String get friend => 'Дружба';

  @override
  String get colleague => 'Коллега';

  @override
  String get other => 'другой';

  @override
  String get call => 'Позвонить';

  @override
  String get pushNotification => 'Толкать';

  @override
  String get both => 'Оба';

  @override
  String get deleteContact => 'Удалить контакт';

  @override
  String deleteContactConfirmation(Object name) {
    return 'Удалите $name из ваших доверенных контактов.';
  }

  @override
  String get editContact => 'Редактировать Контакты';

  @override
  String get name => 'Имя';

  @override
  String get emailOptional => 'Электронная почта (необязательно)';

  @override
  String get relationship => 'Отношения';

  @override
  String get notificationMethod => 'Метод уведомления';

  @override
  String get notificationsDisabled => 'инвалид';

  @override
  String get editLabel => 'Редактировать';

  @override
  String get saveLabel => 'Спасти';

  @override
  String get deleteLabel => 'Исключить';

  @override
  String get unitKg => 'Кг';

  @override
  String get unitPiece => 'кусочек';

  @override
  String get unitNone => 'Нет';

  @override
  String get pieceUnitBox => 'Коробка';

  @override
  String get pieceUnitCarton => 'Картон';

  @override
  String get pieceUnitLiter => 'букварь';

  @override
  String get selectUnit => 'Подразделение';

  @override
  String get weightNone => 'Никакой фракции.';

  @override
  String get weightQuarter => 'Четверть килограмма';

  @override
  String get weightHalf => 'Половина килограмма';

  @override
  String get weightThird => 'Третий кг';

  @override
  String get weightThreeQuarters => 'Три четверти кг';

  @override
  String get weightEighth => 'восьмой кг';

  @override
  String get weightFifth => 'Пятый килограмм';

  @override
  String get weightBundle => 'Объединение';

  @override
  String get gettingLocation => 'Получить местоположение...';

  @override
  String get locationError => 'Вы не можете получить свое местоположение';

  @override
  String get accuracyInsufficient =>
      'Текущая точность недостаточна (1 м). Перейдите к окну или перейдите на открытую площадку и попробуйте еще раз.';

  @override
  String get improvingAccuracy => 'Повышение точности локации...';

  @override
  String get retryLocation => 'повторять';

  @override
  String get retryNow => 'Повторить сейчас';

  @override
  String get trackingNotFound =>
      'Доставка не найдена. Они могут быть отменены или скрыты.';

  @override
  String get trackingLoadTimeout =>
      'Все еще загружаю доставку. Проверьте свою связь и попробуйте еще раз.';

  @override
  String get yesterday => 'Вчера';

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
      'Delwaqty - это платформа для предоставления услуг и доставки «все в одном». Мы связываем вас с лучшими ресторанами и магазинами в вашем районе для быстрого и надежного обслуживания.';

  @override
  String get supportEmailAddress => 'support@delwaqty.com';

  @override
  String get driverManagement => 'Управление поставками';

  @override
  String get active => 'Активный';

  @override
  String get accountDeactivated => 'Деактивирован';

  @override
  String get searchDrivers => 'Поиск по имени или телефону...';

  @override
  String get noAdminDriversFound => 'Водителей не нашли';

  @override
  String get noDriversMatch =>
      'Ни один курьер не соответствует вашим критериям поиска.';

  @override
  String get suspended => 'Приостановил';

  @override
  String get tripsLabel => 'поездки';

  @override
  String get plateLabel => 'Пластина:';

  @override
  String get searching => 'Поиск';

  @override
  String get completed => 'Завершено';

  @override
  String get seated => 'Сидящий';

  @override
  String get assigned => 'Назначенный';

  @override
  String get deliveryManagement => 'Управление поставками';

  @override
  String get food => 'Еда';

  @override
  String get parcel => 'посылка';

  @override
  String get package => 'Упаковка';

  @override
  String get noDeliveriesFound => 'Доставок не найдено';

  @override
  String get noDeliveriesCreated => 'Доставок пока не было создано.';

  @override
  String get noDeliveriesSelectedType =>
      'Нет доставки с выбранным типом обслуживания.';

  @override
  String get deliveryNumber => 'Доставка #';

  @override
  String get from => 'из';

  @override
  String get to => 'То есть';

  @override
  String get updateStatus => 'Обновление статуса';

  @override
  String get markPickedUp => 'Марк подцепил';

  @override
  String get revenueOverview => 'Обзор доходов';

  @override
  String get revenueChart => 'Диаграмма доходов';

  @override
  String get orderTrends => 'Тенденции порядка';

  @override
  String get zeroOrdersToday => '0 заказов сегодня';

  @override
  String get peakHours => 'Пиковые часы';

  @override
  String get topMerchants => 'Лучшие продавцы';

  @override
  String get noDataYet => 'Нет данных пока';

  @override
  String get merchantPerformancePlaceholder =>
      'Данные о производительности продавцов появятся здесь.';

  @override
  String get driverPerformance => 'Производительность доставки';

  @override
  String get driverPerformancePlaceholder =>
      'Метрики производительности доставки появятся здесь.';

  @override
  String get typeSupermarket => 'Супермаркет';

  @override
  String get typeFruits => 'Фрукты и овощи';

  @override
  String get typeMeat => 'Мясо и птица';

  @override
  String get typeSeafood => 'Морепродукты';

  @override
  String get typeSweets => 'Сладкий';

  @override
  String get typeClothing => 'одежда';

  @override
  String get typeShoes => 'обувь';

  @override
  String get typeMobile => 'Мобильный';

  @override
  String get typeAppliances => 'Приборы';

  @override
  String get typeCafe => 'Кафе';

  @override
  String get typePetShop => 'Пет-магазин';

  @override
  String get typeFitness => 'Фитнес';

  @override
  String get typeGas => 'Газ';

  @override
  String get typeCarwash => 'Автомойка';

  @override
  String get typePerfumes => 'Парфюмерия';

  @override
  String get typeAdvertising => 'Реклама и продвижение';

  @override
  String get typeSpices => 'специи';

  @override
  String get typeDairy => 'молочный';

  @override
  String get typeAccessories => 'Женские аксессуары';

  @override
  String get typeButcher => 'мясник';

  @override
  String get typeVegetables => 'Овощи и фрукты';

  @override
  String get tosLastUpdated => 'Последнее обновление: 1 января 2025 года';

  @override
  String get tosSection1Title => '1. Принятие условий';

  @override
  String get tosSection1Body =>
      'Получая доступ или используя приложение и услуги Delwaqty, вы соглашаетесь соблюдать настоящие Условия предоставления услуг. Если вы не согласны с этими условиями, пожалуйста, не используйте наши услуги. Мы оставляем за собой право изменять эти условия в любое время, и дальнейшее использование Сервиса означает принятие любых изменений.';

  @override
  String get tosSection2Title => '2. Сервисное описание';

  @override
  String get tosSection2Body =>
      'Delwaqty предоставляет платформу по требованию, соединяющую пользователей с местными ресторанами, магазинами и поставщиками доставки для доставки продуктов питания, доставки заказов и услуг доставки. Мы выступаем в качестве посредника между клиентами и поставщиками услуг и не предоставляем услуги доставки напрямую.';

  @override
  String get tosSection3Title => '3. Учетные записи пользователей';

  @override
  String get tosSection3Body =>
      'Вы должны создать учетную запись для использования услуг Delwaqty. Вы несете ответственность за сохранение конфиденциальности ваших учетных данных и за все действия, которые происходят под вашей учетной записью. Вы соглашаетесь предоставлять точную и полную информацию во время регистрации и обновлять информацию о своей учетной записи. Вам должно быть не менее 18 лет для создания учетной записи.';

  @override
  String get tosSection4Title => '4. Заказы и платежи';

  @override
  String get tosSection4Body =>
      'Когда вы размещаете заказ через Delwaqty, вы соглашаетесь оплатить общую сумму, указанную при оформлении заказа, включая цену товара, плату за доставку, плату за обслуживание и любые применимые налоги. Оплата производится наличными курьеру доставки при доставке. Цены могут варьироваться в зависимости от местоположения, спроса и рекламных предложений. Возврат средств регулируется нашей политикой возврата.';

  @override
  String get tosSection5Title => '5. Доставка и услуги';

  @override
  String get tosSection5Body =>
      'Запросы на доставку и обслуживание предоставляются независимыми водителями и продавцами. Delwaqty облегчает подключение, но не несет ответственности за качество, безопасность или законность предоставляемых услуг. Расчетные сроки доставки и прибытия являются приблизительными и не гарантируются. Пользователи должны предоставлять точные места сбора и высадки.';

  @override
  String get tosSection6Title => '6. конфиденциальность';

  @override
  String get tosSection6Body =>
      'Использование вами Delwaqty также регулируется нашей Политикой конфиденциальности. Используя наши услуги, вы соглашаетесь на сбор и использование вашей личной информации, как описано в Политике конфиденциальности. Мы собираем данные, необходимые для предоставления и улучшения наших услуг, включая данные о местоположении для служб доставки.';

  @override
  String get tosSection7Title => '7. Ограничение ответственности';

  @override
  String get tosSection7Body =>
      'В максимальной степени, разрешенной законом, Delwaqty не несет ответственности за любой косвенный, случайный, специальный или косвенный ущерб, возникший в результате или в связи с использованием вами наших услуг. Наша общая ответственность не должна превышать сумму, которую вы заплатили за конкретную услугу, послужившую основанием для претензии. Мы не несем ответственности за задержки, отмены или проблемы качества, вызванные сторонними поставщиками.';

  @override
  String get ppLastUpdated => 'Последнее обновление: 1 января 2025 года';

  @override
  String get ppSection1Title => '1. Информация, которую мы собираем';

  @override
  String get ppSection1Body =>
      'Мы собираем информацию, которую вы предоставляете напрямую, включая ваше имя, адрес электронной почты, номер телефона, платежную информацию и адреса доставки. Мы также собираем информацию об устройстве, такую как тип устройства, операционная система и уникальные идентификаторы устройства. Когда вы используете наши услуги, мы автоматически собираем данные о местоположении и информацию об использовании, такую как история заказов и предпочтения.';

  @override
  String get ppSection2Title => '2. Как мы используем вашу информацию';

  @override
  String get ppSection2Body =>
      'Мы используем вашу информацию для предоставления, обслуживания и улучшения наших услуг, обработки транзакций, отправки обновлений заказов и уведомлений, персонализации вашего опыта, обнаружения и предотвращения мошенничества и общения с вами о рекламных акциях и обновлениях. Мы также можем использовать агрегированные и анонимные данные для аналитики и улучшения обслуживания.';

  @override
  String get ppSection3Title => '3. Данные о местоположении';

  @override
  String get ppSection3Body =>
      'Delwaqty собирает и использует данные о вашем местоположении для предоставления услуг доставки. Мы получаем доступ к вашему местоположению на переднем плане, когда вы запрашиваете услугу, и можем собирать приблизительное местоположение в фоновом режиме для оптимизации обслуживания. Вы можете контролировать доступ к местоположению с помощью настроек вашего устройства, но отключение местоположения может ограничить функциональность наших услуг.';

  @override
  String get ppSection4Title => '4. Обмен данными';

  @override
  String get ppSection4Body =>
      'Мы передаем вашу информацию водителям и продавцам только по мере необходимости для выполнения ваших заказов (например, ваше имя и адрес доставки для доставки). Мы можем обмениваться данными с платежными системами, поставщиками облачных услуг и службами аналитики. Мы не продаем вашу личную информацию третьим лицам для их маркетинговых целей.';

  @override
  String get ppSection5Title => '5. Безопасность данных';

  @override
  String get ppSection5Body =>
      'Мы внедряем стандартные меры безопасности для защиты вашей личной информации, включая шифрование в пути и в покое, безопасные серверы и регулярные проверки безопасности. Хотя мы стремимся защитить ваши данные, ни один способ электронной передачи или хранения не является на 100% безопасным, и мы не можем гарантировать абсолютную безопасность.';

  @override
  String get ppSection6Title => '6. Ваши права';

  @override
  String get ppSection6Body =>
      'Вы имеете право на доступ, исправление или удаление вашей личной информации в любое время через настройки приложения. Вы также можете запросить копию своих данных, отказаться от маркетинговых сообщений и контролировать свои предпочтения в отношении конфиденциальности. Чтобы воспользоваться этими правами, свяжитесь с нами по адресу support@delwaqty.com.';

  @override
  String get ppSection7Title => '7. Конфиденциальность детей';

  @override
  String get ppSection7Body =>
      'Услуги Delwaqty не предназначены для лиц в возрасте до 18 лет. Мы сознательно не собираем личную информацию от детей. Если нам станет известно, что ребенок предоставил нам личную информацию, мы предпримем шаги для оперативного удаления такой информации.';

  @override
  String get ppSection8Title => '8. Изменения в политике';

  @override
  String get ppSection8Body =>
      'Мы можем время от времени обновлять настоящую Политику конфиденциальности, чтобы отразить изменения в нашей практике или правовых требованиях. Мы уведомим вас о любых существенных изменениях, опубликовав обновленную политику в приложении и по электронной почте или push-уведомлениям. Ваше дальнейшее использование Сервиса после внесения изменений означает принятие обновленной политики.';

  @override
  String get helpSection => 'Часто задаваемые вопросы';

  @override
  String get faqQuestion1 => 'Как оформить заказ?';

  @override
  String get faqAnswer1 =>
      'Просто просмотрите рестораны или магазины рядом с вами, добавьте предметы в корзину, подтвердите адрес доставки и нажмите «Заказ места». Вы платите наличными курьеру при доставке.';

  @override
  String get faqQuestion2 => 'Как отследить мой заказ?';

  @override
  String get faqAnswer2 =>
      'Как только ваш заказ будет подтвержден, вы можете отслеживать его в режиме реального времени со вкладки «Заказы». Вы увидите местоположение водителя, предполагаемое время прибытия и обновления статуса на каждом этапе доставки.';

  @override
  String get faqQuestion3 => 'Как стать поставщиком доставки?';

  @override
  String get faqAnswer3 =>
      'Нажмите на опцию «Поставщик доставки» в приложении и заполните регистрационную форму. Вам нужно будет предоставить свой идентификатор, информацию о транспортном средстве и водительские права. После проверки вы можете начать принимать запросы на доставку.';

  @override
  String get faqQuestion4 => 'Как добавить деньги в кошелек?';

  @override
  String get faqAnswer4 =>
      'Перейдите в раздел «Кошелек» из меню боковой панели и нажмите «Вверх». Выберите предпочтительный способ оплаты и введите сумму. Ваш баланс будет обновляться сразу после успешной оплаты.';

  @override
  String get faqQuestion5 => 'Как связаться со службой поддержки?';

  @override
  String get faqAnswer5 =>
      'Вы можете связаться с нашей службой поддержки по электронной почте support@delwaqty.com или через раздел «Контакты» в приложении. Наша команда доступна 24/7, чтобы помочь вам с любыми проблемами или вопросами.';

  @override
  String get faqQuestion6 => 'Как сообщить о проблеме?';

  @override
  String get faqAnswer6 =>
      'Перейдите в историю заказов, выберите соответствующий заказ и нажмите «Проблема отчета». Выберите категорию вопроса, добавьте описание, и наша команда рассмотрит и ответит как можно быстрее.';

  @override
  String get unknown => 'неизвестный';

  @override
  String get sms => 'SMS';

  @override
  String get dispatching => 'диспетчеризация';

  @override
  String get delivering => 'доставка';

  @override
  String get kmUnit => 'км';

  @override
  String get kgUnit => 'кг';

  @override
  String get mockOrderConfirmed => 'Заказ подтвержден';

  @override
  String get mockOrderConfirmedBody =>
      'Ваш заказ от \"Аль-Байка\" подтвержден и готовится.';

  @override
  String get mockDeliveryOnWay => 'Доставка в пути';

  @override
  String get mockDeliveryOnWayBody =>
      'Ваш заказ от Panda Grocery уже в пути. ЭТА: 15 минут.';

  @override
  String get mockNewOffer => 'Новое предложение доступно';

  @override
  String get mockNewOfferBody =>
      'Получите скидку 20% от вашего следующего заказа в выбранных ресторанах!';

  @override
  String get mockServiceReminder => 'Напоминание об услуге';

  @override
  String get mockServiceReminderBody =>
      'Ваше назначение на техническое обслуживание кондиционера завтра в 10 утра.';

  @override
  String get mockWelcomeTitle => 'Добро пожаловать в Delwaqty';

  @override
  String get mockWelcomeBody =>
      'Исследуйте рестораны, магазины и услуги в одном приложении.';

  @override
  String get driver => 'водитель';

  @override
  String get merchant => 'продавец';

  @override
  String get merchantStaff => 'Персонал магазина';

  @override
  String get owner => 'Владелец';

  @override
  String get rolePortals => 'Ролевые порталы';

  @override
  String get adminPanel => 'Панель администраторов';

  @override
  String get restaurant => 'Ресторан';

  @override
  String get market => 'рыночный рынок';

  @override
  String get onboarding => 'на борту';

  @override
  String get splash => 'Всплеск';

  @override
  String get auth => 'аут';

  @override
  String get roleOwner => 'Владелец';

  @override
  String get roleAdmin => 'Администрировать';

  @override
  String get typeRestaurant => 'Ресторан';

  @override
  String get typeGrocery => 'бакалея';

  @override
  String get typeFlowers => 'Цветы';

  @override
  String get typeBakery => 'пекарня';

  @override
  String get typeElectronics => 'Электроника';

  @override
  String get typeFurniture => 'Мебель';

  @override
  String get typeMarket => 'рыночный рынок';

  @override
  String get typeFashion => 'Мода';

  @override
  String get typeHome => 'Домой';

  @override
  String get typeOther => 'другой';

  @override
  String get passwordUpdated => 'Пароль успешно обновился';

  @override
  String get changePasswordDescription =>
      'Обновите пароль своей учетной записи';

  @override
  String get newPassword => 'Новый пароль';

  @override
  String get updatePassword => 'Изменить пароль';

  @override
  String get enableTwoFactor => 'Обеспечить двухфакторную аутентификацию';

  @override
  String get twoFactorDescription =>
      'Добавьте дополнительный уровень безопасности в свой аккаунт';

  @override
  String get twoFactorEnabled => 'Двухфакторная аутентификация включена';

  @override
  String get twoFactorDisabled => 'Двухфакторная аутентификация отключена';

  @override
  String get backupCodes => 'Резервные коды';

  @override
  String get backupCodesInfo =>
      'Создание резервных кодов для восстановления учетной записи';

  @override
  String get authenticatorApp => 'Приложение Authenticator';

  @override
  String get authenticatorSetup => 'Настройте приложение для аутентификации';

  @override
  String get currentTime => 'Теперь';

  @override
  String get currentSession => 'текущий';

  @override
  String get exportMyData => 'Экспорт моих данных';

  @override
  String get exportDataDescription => 'Скачать копию ваших персональных данных';

  @override
  String get exportRequestSubmitted => 'Заявка на экспорт данных';

  @override
  String get deleteAccount => 'Удалить аккаунт';

  @override
  String get deleteAccountDescription =>
      'Постоянно удаляйте свою учетную запись и данные';

  @override
  String get deleteAccountConfirm =>
      'Это действие не может быть отменено. Все ваши данные будут навсегда удалены.';

  @override
  String get accountDeleted => 'Постоянно удаляется';

  @override
  String get dataSharing => 'Обмен данными';

  @override
  String get dataSharingDescription =>
      'Контролируйте, как ваши данные передаются';

  @override
  String get dataSharingInfo =>
      'Ваши данные передаются только продавцам по мере необходимости';

  @override
  String get shareWithDriver => 'Поделиться с водителем';

  @override
  String get shareWithDriverDescription =>
      'Позволяет водителям видеть ваше местоположение во время поездок.';

  @override
  String get shareWithMerchant => 'Поделиться с Merchant';

  @override
  String get shareWithMerchantDescription =>
      'Позвольте продавцам увидеть ваше местоположение для доставки.';

  @override
  String get backgroundLocation => 'Справочное местоположение';

  @override
  String get backgroundLocationDescription =>
      'Разрешить доступ к местоположению, когда приложение находится в фоновом режиме';

  @override
  String get backgroundLocationEnabled =>
      'Фоновое местоположение включено для лучшего обслуживания';

  @override
  String get locationPrivacyNote =>
      'Ваши данные о местоположении зашифрованы и используются только для предоставления услуг доставки и езды.';

  @override
  String get deliveryUpdates => 'Обновления доставки';

  @override
  String get deliveryUpdatesDescription =>
      'Получить уведомление об изменениях статуса доставки';

  @override
  String get chatMessages => 'Сообщения Chat';

  @override
  String get chatMessagesDescription =>
      'Получите уведомление, когда получите сообщение';

  @override
  String get promotions => 'Пропаганда';

  @override
  String get promotionsDescription => 'Получать рекламные предложения и скидки';

  @override
  String get securityAlerts => 'Предупреждения о безопасности';

  @override
  String get securityAlertsDescription =>
      'Получить уведомление о подозрительной деятельности';

  @override
  String get somethingWentWrong =>
      'Что-то пошло не так. Пожалуйста, попробуйте еще раз.';

  @override
  String get locationPermissionRequired =>
      'Требуется разрешение на местоположение';

  @override
  String get securityCenter => 'Центр безопасности';

  @override
  String get trustedDevices => 'Доверенные устройства';

  @override
  String get mainSection => 'Главный';

  @override
  String get servicesSection => 'Услуги';

  @override
  String get servicesDirectorySubtitle => 'Услуги, которые упрощают ваш день';

  @override
  String get servicesDirectorySearchHint => 'Найдите услугу...';

  @override
  String get servicesOpenNow => 'Открыто сейчас';

  @override
  String get servicesClosedNow => 'Закрыто';

  @override
  String get servicesDirections => 'Маршрут';

  @override
  String get servicesCall => 'Позвонить';

  @override
  String servicesCallWithNumber(String number) {
    return 'Позвонить · $number';
  }

  @override
  String get servicesPharmacyPhoneNote =>
      'Цены и заказ обсуждаются с аптекой по телефону';

  @override
  String get servicesMapNote =>
      'Карта есть только на карточке аптеки. Всё остальное — метка и адрес, так легче слабому телефону.';

  @override
  String get allServices => 'Все услуги';

  @override
  String get providerServices => 'Услуги, которые вы предоставляете';

  @override
  String get providerServicesHint =>
      'Выберите один или несколько — ваши услуги будут показаны клиентам.';

  @override
  String get bookingServices => 'Услуги по бронированию';

  @override
  String get supportSection => 'Поддержка';

  @override
  String get complaints => 'Жалобы';

  @override
  String get complaintsManagement => 'Управление жалобами';

  @override
  String get noComplaints => 'Никаких жалоб пока нет';

  @override
  String get noComplaintsDescription => 'Жалобы появятся здесь после подачи.';

  @override
  String get submitComplaint => 'Подать жалобу';

  @override
  String get myComplaints => 'Мои жалобы';

  @override
  String get suggestions => 'Предложения';

  @override
  String get suggestionsProfileSubtitle =>
      'Поделитесь своими идеями по улучшению платформы';

  @override
  String get newSuggestion => 'Новое предложение';

  @override
  String get mySuggestions => 'Мои предложения';

  @override
  String get noSuggestions => 'Предложений пока нет';

  @override
  String get noSuggestionsDescription =>
      'Ваши предложения появятся здесь после отправки.';

  @override
  String get suggestionSubject => 'Тема';

  @override
  String get suggestionDescription => 'Напишите свое предложение';

  @override
  String get suggestionCategory => 'Категория';

  @override
  String get suggestionCategoryGeneral => 'Генерал';

  @override
  String get suggestionCategoryApp => 'Приложение';

  @override
  String get suggestionCategoryFeature => 'Новая особенность';

  @override
  String get suggestionCategoryPayment => 'Оплата';

  @override
  String get suggestionCategoryOther => 'другой';

  @override
  String get suggestionSubmit => 'Отправить';

  @override
  String get suggestionSent => 'Ваше предложение дошло до нас, спасибо';

  @override
  String get suggestionStatusPending => 'Новый';

  @override
  String get suggestionStatusReviewing => 'В ходе обзора';

  @override
  String get suggestionStatusAccepted => 'принятый';

  @override
  String get suggestionStatusRejected => 'отклонено';

  @override
  String get suggestionStatusImplemented => 'Осуществленный';

  @override
  String get suggestionResolutionNote => 'Примечание к резолюции';

  @override
  String get suggestionFromApp => 'Из приложения';

  @override
  String get suggestionAppCustomer => 'Клиент';

  @override
  String get suggestionAppDriver => 'Курьер';

  @override
  String get suggestionAppProvider => 'продавец';

  @override
  String get suggestionAppAdmin => 'Администрировать';

  @override
  String get suggestionLinkedUrl =>
      'Связанная проблема или задача (ссылка https)';

  @override
  String get suggestionOpenLink => 'Открытая ссылка';

  @override
  String get suggestionLinkInvalid =>
      'Введите действительную ссылку https или оставьте ее пустой';

  @override
  String get suggestionLinkTooLong =>
      'Ссылка должна быть 500 символов или меньше.';

  @override
  String get suggestionSaveUnconfirmed =>
      'Не смог подтвердить спасение - оно, возможно, прошло. Проверьте список и попробуйте еще раз.';

  @override
  String get adminSuggestionsTitle => 'Предложения пользователей';

  @override
  String get complaintType => 'Тип жалобы';

  @override
  String get complaintSubmitted => 'Жалоба подана успешно';

  @override
  String get subject => 'Тема';

  @override
  String get priority => 'Приоритет';

  @override
  String get addAdminNote => 'Добавить Admin Note';

  @override
  String get addNote => 'Добавить комментарий';

  @override
  String get escalationQueueTitle => 'Эскалационная очередь';

  @override
  String get escalationPending => 'Никакой эскалации не предвидится';

  @override
  String get noEscalationsDescription =>
      'Эскалации появятся здесь однажды поднятыми.';

  @override
  String get tamperAlertsTitle => 'Предупреждения Тампера';

  @override
  String get clientPricedSection => 'Кассирные линии (последние 30 дней)';

  @override
  String get noTamperSignals =>
      'Никаких несанкционированных сигналов за последние 30 дней.';

  @override
  String clientPricedRatioLabel(Object lines, Object pct, Object total) {
    return '$lines линий $total по цене кассира ($pct%)';
  }

  @override
  String get bookingQuotePending => 'Цена указана при завершении';

  @override
  String get finalPriceLabel => 'Окончательная цена';

  @override
  String get finalPriceRequired =>
      'Введите окончательную цену, чтобы завершить это бронирование';

  @override
  String get bookingErrInvalidTransition =>
      'Это изменение статуса не допускается для этого бронирования.';

  @override
  String get bookingErrInvalidPrice =>
      'Введите действительную цену больше нуля';

  @override
  String get bookingErrNotYours => 'Это бронирование не назначено вам';

  @override
  String get bookingErrTerminal => 'Данное бронирование уже закрыто';

  @override
  String get myBookings => 'Мои заказы';

  @override
  String get noBookingsYet => 'Бронирования пока нет';

  @override
  String get escalationEscalate => 'Эскалация';

  @override
  String get escalationReason => 'Эскалация причины';

  @override
  String get escalationReasonHint =>
      'Требуется. Объясните, почему эта жалоба должна быть усилена.';

  @override
  String get escalationRequired => 'Требуется причина для эскалации';

  @override
  String get escalationFailed => 'Эскалация провалилась';

  @override
  String get escalationEscalatedSuccess => 'Жалоба обострилась';

  @override
  String get escalationAssignedTo => 'назначенный на';

  @override
  String get escalationUnassigned => 'неназначенный';

  @override
  String get escalationScoped => 'региональный';

  @override
  String get escalationGlobal => 'глобальный';

  @override
  String get escalationOwnerQueue => 'Очередь владельца';

  @override
  String get sanctions => 'Санкции';

  @override
  String get sanctionsManagement => 'Управление санкциями';

  @override
  String get generalPenalties => 'Общие наказания';

  @override
  String get generalPenaltiesSubtitle =>
      'Штрафы применяются по всей платформе. Изменить их может только владелец аккаунта.';

  @override
  String get cancelSuspensionPenalty => 'Неоднократные штрафы за отмену';

  @override
  String get cancelSuspensionPenaltyDescription =>
      'Приостанавливает действие аккаунта клиента после третьей отмены в том же месяце (выплата: 2).';

  @override
  String get refusalSuspensionPenalty => 'Штраф за повторный отказ в доставке';

  @override
  String get refusalSuspensionPenaltyDescription =>
      'Приостанавливает аккаунт клиента после третьего отказа в доставке в том же месяце (выплата: 2 предупреждения).';

  @override
  String get editPenalty => 'Редактировать штраф';

  @override
  String get suspensionDaysLabel => 'Продолжительность приостановки (дни)';

  @override
  String get penaltyChangeReasonHint => 'Причины изменений (факультативно)';

  @override
  String get penaltyUpdated => 'Штраф обновили';

  @override
  String get ownerOnlyPenalties =>
      'Общий список штрафов доступен только для учетной записи владельца.';

  @override
  String get invalidSuspensionDays =>
      'Продолжительность должна составлять от 1 до 365 дней';

  @override
  String get noSanctions => 'Никаких санкций пока нет';

  @override
  String get noSanctionsDescription =>
      'Санкции появятся здесь, как только будут введены.';

  @override
  String get activeOnly => 'Активно только';

  @override
  String get fineAmount => 'Прекрасная сумма';

  @override
  String get inactive => 'неактивный';

  @override
  String get notes => 'Заметки';

  @override
  String get noActiveDrivers => 'Нет активных водителей';

  @override
  String get noActiveDriversDescription =>
      'Нет курьеров с недавними обновлениями местоположения.';

  @override
  String get mapView => 'Карта видения';

  @override
  String get mapApiKeyRequired => 'Требуется ключ API';

  @override
  String get activeDriversList => 'Активные водители';

  @override
  String get supportChat => 'Поддержка Chat';

  @override
  String get noChatRooms => 'Нет чатов.';

  @override
  String get noChatRoomsDescription => 'В чатах поддержки нет.';

  @override
  String get chatRoom => 'Чат-комната';

  @override
  String get participants => 'участники';

  @override
  String get noMessages => 'Пока нет сообщений';

  @override
  String get typeMessage => 'Введите сообщение...';

  @override
  String get closeChat => 'Близкий чат';

  @override
  String get closeChatConfirm =>
      'Вы уверены, что хотите закрыть этот чат? История разговора будет удалена через 7 дней.';

  @override
  String get closeChatConfirmTitle => 'Закрытый чат';

  @override
  String get chatClosed => 'Этот чат был закрыт командой поддержки.';

  @override
  String get chatClosedLabel => 'Закрытый';

  @override
  String get sendingMedia => 'Отправка СМИ...';

  @override
  String get sendImage => 'Отправить изображение';

  @override
  String get sendVideo => 'Отправить видео';

  @override
  String get sendVoiceMessage => 'Отправить голосовое сообщение';

  @override
  String get voiceRecording => 'Запись... Отпустить для отправки';

  @override
  String get attachment => 'Прикрепление';

  @override
  String get voiceMessage => 'Голосовое сообщение';

  @override
  String welcomeCustomerMessage(Object name) {
    return 'Добро пожаловать в поддержку Delwaqty! Я $name из команды поддержки и я буду помогать вам в решении вашего вопроса.';
  }

  @override
  String get welcomeSection => 'Отдел поддержки';

  @override
  String get tapToPlay => 'Прыжок, чтобы играть';

  @override
  String get tapToRecord => 'Держите запись';

  @override
  String get releaseToCancel => 'Релиз к отмене';

  @override
  String get voiceCallRequest => 'Голосовой звонок';

  @override
  String get callAccepted => 'Звонок принят';

  @override
  String get callDeclined => 'Звонок отклонен';

  @override
  String get acceptCall => 'соглашаться';

  @override
  String get declineCall => 'снижение';

  @override
  String get endCall => 'Конец вызова';

  @override
  String get callingLabel => 'Звонить...';

  @override
  String get callInProgress => 'Звоните в прогресс';

  @override
  String get callDeclinedLabel => 'Звонок отклонен';

  @override
  String get callEndedLabel => 'Звонок закончился';

  @override
  String get deleteChat => 'Удалить чат';

  @override
  String get deleteChatRefused =>
      'Этот чат нельзя удалить: чаты заказов хранятся 30 дней после закрытия, а удаление доступно владельцу или администратору в его регионе. Используйте закрытие.';

  @override
  String get deleteChatConfirmTitle => 'Удалить чат?';

  @override
  String get deleteChatConfirm =>
      'Этот чат и все его сообщения будут удалены навсегда.';

  @override
  String get someoneIsTyping => 'Напечатать...';

  @override
  String get chatSystemOwner => 'Владелец системы';

  @override
  String get chatToday => 'Сегодня';

  @override
  String get chatYesterday => 'Вчера';

  @override
  String get chatSearchInChat => 'Поиск в чате';

  @override
  String get chatMuteNotifications => 'Сигнал тревоги';

  @override
  String get chatUnmuteNotifications => 'Оповещения Unmute Message';

  @override
  String get chatSwipeToCancel => 'Swipe отменяется';

  @override
  String get chatSwipeToCancelRtl => 'Swipe право отменить';

  @override
  String get chatNoSearchResults =>
      'Никакие сообщения не соответствуют вашему поиску';

  @override
  String get chatMuted => 'приглушенный';

  @override
  String get chatMuteScope =>
      'Сообщение Silences предупреждает только внутри приложения';

  @override
  String get emoji => 'Эмодзи';

  @override
  String get openImage => 'Открытое изображение';

  @override
  String get downloadImage => 'скачать';

  @override
  String get imageDownloaded => 'Спасенный для';

  @override
  String get tapToStop => 'Нажмите, чтобы остановить';

  @override
  String get customerLabel => 'Клиент';

  @override
  String get chatPermissions => 'Разрешения Chat';

  @override
  String get chatPermissionsAdminSubtitle =>
      'Голос и медиа для всех пользователей';

  @override
  String get chatGlobalPermissions =>
      'Глобальные функции чата (для всех пользователей)';

  @override
  String get chatGlobalPermissionsHint =>
      'Когда функция отключена, ее кнопка исчезает из каждого чата поддержки.';

  @override
  String get chatVoiceEnabled => 'Голосовые сообщения';

  @override
  String get chatVoiceEnabledHint =>
      'Разрешить отправку голосовых записей в чате.';

  @override
  String get chatMediaEnabled => 'Фотографии и видео';

  @override
  String get chatMediaEnabledHint =>
      'Разрешить отправку изображений и видео в чате.';

  @override
  String get chatSaved => 'Спасенный';

  @override
  String get complaintNo => 'Жалобы нет.';

  @override
  String get startChat => 'Начать чат';

  @override
  String get newChat => 'Новый Чат';

  @override
  String get selectRecipient => 'Выберите участника для общения с';

  @override
  String get noMembersFound => 'Не найдено ни одного члена';

  @override
  String get chatOriginCustomer => 'От клиента';

  @override
  String get chatOriginDriver => 'С доставкой';

  @override
  String get chatOriginAdmin => 'От менеджмента';

  @override
  String get chatOriginProvider => 'Продавец (услуги)';

  @override
  String get originTag => 'Открыто';

  @override
  String get noSupportRooms => 'Никаких чатов поддержки';

  @override
  String get startSupportChatDescription =>
      'Начните разговор с командой поддержки.';

  @override
  String get editProfile => 'Редактировать профиль';

  @override
  String get username => 'Имя пользователя';

  @override
  String get usernameInvalid =>
      'Имя пользователя должно быть 3-30 английских букв, цифр или подчеркиваний, а не только цифр.';

  @override
  String get usernameTaken => 'Это имя пользователя взято. Попробуй другой.';

  @override
  String get changePhoto => 'Изменить фото';

  @override
  String get chooseFromGallery => 'Выбираем из галереи';

  @override
  String get takePhoto => 'Сфотографироваться';

  @override
  String get pushNotificationsTitle => 'Push уведомления';

  @override
  String get connectedDevices => 'Подключенные устройства';

  @override
  String get notificationTitle => 'Название уведомления';

  @override
  String get notificationBody => 'Сообщение уведомления';

  @override
  String get targetTopic => 'Тематика темы';

  @override
  String get sendPushGuide =>
      'Составьте свое сообщение, а затем отправьте его из консоли Firebase или с помощью скопированной команды.';

  @override
  String get copyCommand => 'Копии FCM Command';

  @override
  String get copiedToClipboard => 'Команду скопировали в буфер обмена';

  @override
  String get sendNotification => 'Отправить уведомление';

  @override
  String get audience => 'Целевая аудитория';

  @override
  String get audienceAll => 'Все пользователи';

  @override
  String get audienceCustomer => 'Клиенты';

  @override
  String get audienceDriver => 'Водители';

  @override
  String get audienceMerchant => 'Продавцы';

  @override
  String get audienceAdmin => 'Админы';

  @override
  String get notificationType => 'Тип уведомления';

  @override
  String get typeInfo => 'Инфо';

  @override
  String get typeWarning => 'Предупреждение';

  @override
  String get typeSuccess => 'Успех';

  @override
  String get typeReminder => 'Напоминание';

  @override
  String get deepLink => 'Deep Link (необязательно)';

  @override
  String sentToDevices(int count) {
    return 'Отправлено на устройства $count';
  }

  @override
  String get sendFailed => 'Не удалось отправить уведомление';

  @override
  String get loadDevicesFailed =>
      'Не удалось загрузить подключенные устройства';

  @override
  String get broadcastNote =>
      'Мгновенное уведомление в приложении, доставляемое в режиме реального времени на подключенные устройства через Supabase Realtime';

  @override
  String get devicesOnline => 'Онлайн';

  @override
  String get devicesOffline => 'Оффлайн';

  @override
  String get devicesReceived => 'Полученные устройства';

  @override
  String get deleteAllNotifications => 'Удалить все';

  @override
  String get deleteAllNotificationsConfirm => 'Удалить все уведомления?';

  @override
  String get deleteNotification => 'Удалить уведомление';

  @override
  String get chat => 'Чат';

  @override
  String get messagesTooltip => 'Сообщения';

  @override
  String get opTitle => 'Платежи';

  @override
  String get opOrderTotal => 'Общий заказ';

  @override
  String get opDeposit => 'Заявка на внесение депозита';

  @override
  String get opDepositNone => 'Заявки на депозит не запрашиваются';

  @override
  String get opPaid => 'Оплачиваемый';

  @override
  String get opPendingConfirm => 'В ожидании подтверждения';

  @override
  String get opRemaining => 'Сохранение';

  @override
  String get opPayDeposit => 'Оплата депозита';

  @override
  String get opPayRemaining => 'Оставшаяся оплата';

  @override
  String get opAmountSent => 'Сумма, которую вы отправили';

  @override
  String get opSendTo => 'Отправить деньги на';

  @override
  String get opNoMerchantAccount =>
      'Продавец еще не добавил платежные реквизиты. Сообщите им из службы поддержки или из чата заказа.';

  @override
  String get opSubmit => 'Я послал его.';

  @override
  String get opSubmitted => 'Отправлено. Продавец подтвердит это.';

  @override
  String get opStatusPending => 'В ожидании продавца';

  @override
  String get opStatusConfirmed => 'Подтверждено';

  @override
  String get opStatusRejected => 'отклонено';

  @override
  String get opSetDeposit => 'Запросить депозит';

  @override
  String get opPercent => 'Процент';

  @override
  String get opFixedAmount => 'Фиксированная сумма';

  @override
  String get opDepositSaved => 'Депозит сохранен';

  @override
  String get opConfirmReceived => 'Подтверждено полученное';

  @override
  String get opReject => 'Отклонить';

  @override
  String get opRejectReason => 'Причина (факультативно)';

  @override
  String get opViewProof => 'Просмотр доказательств';

  @override
  String get opMyAccounts => 'Где клиенты платят';

  @override
  String get opAddAccount => 'Добавить платежные реквизиты';

  @override
  String get opNoAccounts =>
      'Детали оплаты пока нет. Добавьте свой номер InstaPay или Vodafone Cash, чтобы клиенты знали, куда отправить депозит.';

  @override
  String get opPaymentsButton => 'Платежи';

  @override
  String get opAccountSaved => 'Спасенный';

  @override
  String get opNoPayments => 'Никаких платежей пока нет';

  @override
  String get topupNoReceiver =>
      'Детали оплаты по этому методу пока не добавлены. Пожалуйста, выберите другой метод или попробуйте позже.';

  @override
  String get topupSendToTitle => 'Отправить деньги на';

  @override
  String get shareMerchant => 'Поделиться';

  @override
  String get deliveryFeeLabel => 'Плата за доставку';

  @override
  String get minimumOrderLabel => 'Минимальный заказ';

  @override
  String get estimatedDelivery => 'Сметная доставка';

  @override
  String get knowMore => 'Узнать больше';

  @override
  String get callNow => 'Позвоните сейчас';

  @override
  String get getDirections => 'Получить указания';

  @override
  String get similarMerchants => 'Похожие купцы';

  @override
  String get noSimilarMerchants => 'Подобных продавцов не найдено';

  @override
  String get businessInfo => 'Деловая информация';

  @override
  String get reviewPlaceholder => 'Поделитесь своим опытом...';

  @override
  String searchInMerchant(Object name) {
    return 'Поиск по $name...';
  }

  @override
  String showingNProducts(Object count) {
    return 'Показать товары $count';
  }

  @override
  String get noResultsInMerchant => 'Результаты не найдены';

  @override
  String discountPercent(Object percent) {
    return '$percent% скидка';
  }

  @override
  String get platformCredit => 'Подарок Delwaqty';

  @override
  String platformCreditAutoApplied(Object amount) {
    return 'У вас есть Delwaqty подарок $amount EGP. Он автоматически вычитается из этого заказа.';
  }

  @override
  String get mostOrdered => 'Большинство заказов';

  @override
  String get addedToCart => 'Добавлено в корзину';

  @override
  String get options => 'Варианты';

  @override
  String get calories => 'Калории';

  @override
  String get ingredients => 'ингредиенты';

  @override
  String get preparationTime => 'Время подготовки';

  @override
  String get warnings => 'Предупреждения';

  @override
  String get weight => 'вес';

  @override
  String get expiryDate => 'Дата истечения';

  @override
  String get storageInstructions => 'Инструкции по хранению';

  @override
  String get allergens => 'Аллергены';

  @override
  String get serviceDuration => 'Срок службы';

  @override
  String get whatsIncluded => 'Что включено';

  @override
  String get biometricReason =>
      'Аутентификация с помощью отпечатка пальца, чтобы продолжить';

  @override
  String get biometricFailed =>
      'Биометрическая аутентификация провалилась. Пожалуйста, попробуйте еще раз.';

  @override
  String get biometricNotAvailable =>
      'Биометрическая аутентификация недоступна на этом устройстве';

  @override
  String get biometricLogin => 'Логин с отпечатком пальца';

  @override
  String get biometricLoginDescription =>
      'Используйте свой отпечаток пальца, чтобы быстро войти';

  @override
  String get fingerprintLogin => 'Логин с отпечатком пальца';

  @override
  String get fingerprintLoginDescription =>
      'Используйте свой отпечаток пальца, чтобы быстро войти';

  @override
  String get enableFingerprint => 'Включить вход по отпечатку пальца';

  @override
  String get fingerprintEnabled => 'Включен логин отпечатка пальца';

  @override
  String get fingerprintDisabled => 'Логин отпечатка пальца отключен';

  @override
  String get enterPasswordForFingerprint =>
      'Введите пароль один раз, чтобы включить логин отпечатка пальца';

  @override
  String get enterEmailForFingerprint =>
      'Сначала введите свою электронную почту, используя логин отпечатков пальцев';

  @override
  String get noBiometricAccountSaved =>
      'Ни в одной сохраненной учетной записи не включен логин отпечатков пальцев. Войдите и включите его в настройках.';

  @override
  String get biometricNotEnrolled =>
      'Отпечатков пальцев на этом устройстве нет. Добавьте один в настройках устройства, чтобы использовать логин отпечатков пальцев.';

  @override
  String get enableBiometricPromptTitle => 'Включить логин отпечатков пальцев?';

  @override
  String get enableBiometricPromptMessage =>
      'Хотите включить логин отпечатков пальцев в следующий раз?';

  @override
  String get enableBiometricConfirm => 'допускать';

  @override
  String get enableBiometricLater => 'Не сейчас.';

  @override
  String get biometricEnableFailed =>
      'Не удалось включить логин отпечатков пальцев. Пожалуйста, попробуйте еще раз.';

  @override
  String get biometricStaleCredentials =>
      'Биометрический логин вышел из строя. Сохраненный логин был сброшен для обеспечения безопасности. Пожалуйста, зарегистрируйтесь с вашим email и паролем.';

  @override
  String get saveAccount => 'Сохранить аккаунт';

  @override
  String get savedAccounts => 'Сохранённые аккаунты';

  @override
  String get savedAccountsHint =>
      'Нажмите сохраненную учетную запись, чтобы быстро войти';

  @override
  String get removeAccount => 'Удалить аккаунт';

  @override
  String removeSavedAccountConfirm(Object email) {
    return 'Удалить $email? Логин отпечатка пальца для этой учетной записи также будет отключен.';
  }

  @override
  String get accountSaved => 'Аккаунт сохранён';

  @override
  String get accountRemoved => 'Аккаунт удален';

  @override
  String get selectAccountType => 'Выберите тип вашей учетной записи';

  @override
  String get accountTypeDescription => 'Выберите, как использовать Delwaqty';

  @override
  String get userTypeCustomer => 'Клиент';

  @override
  String get userTypeCustomerDesc => 'Заказывайте еду сейчас';

  @override
  String get userTypeMerchant => 'продавец';

  @override
  String get userTypeMerchantDesc => 'Продавайте свою продукцию с Delwaqty';

  @override
  String get userTypeDriver => 'Водитель доставки';

  @override
  String get userTypeDriverDesc =>
      'Доставляйте заказы и зарабатывайте с Delwaqty';

  @override
  String get userTypeProvider => 'продавец';

  @override
  String get userTypeProviderDesc => 'Предлагайте свои услуги профессионально';

  @override
  String get uploadIdCard => 'Скачать National ID';

  @override
  String get uploadIdCardHint =>
      'Четкая фотография вашего национального удостоверения личности';

  @override
  String get uploadTradeLicense => 'Загрузить торговую лицензию';

  @override
  String get uploadTradeLicenseHint =>
      'Четкая фотография вашей торговой лицензии';

  @override
  String get uploadDrivingLicenseHint =>
      'Четкая фотография вашего водительского удостоверения';

  @override
  String get uploadProfilePhoto => 'Загрузить личное фото';

  @override
  String get uploadProfilePhotoHint => 'Недавнее личное фото';

  @override
  String get camera => 'Камера';

  @override
  String get documentsRequired =>
      'Для этого типа учетной записи требуются идентификатор и личная фотография.';

  @override
  String get verificationPendingTitle => 'Аккаунт в обзоре';

  @override
  String get verificationPendingMessage =>
      'Ваш аккаунт находится на рассмотрении администрации, пожалуйста, подождите.';

  @override
  String get verificationApproved => 'Одобрено';

  @override
  String get verificationRejected => 'Отклонено';

  @override
  String get adminVerifications => 'Проверки';

  @override
  String get verificationRequests => 'Запросы на проверку';

  @override
  String get approve => 'одобрять';

  @override
  String get noVerificationRequests => 'Нет ожидающих проверочных запросов';

  @override
  String get viewDocument => 'Посмотреть документ';

  @override
  String get confirmApproveVerification => 'Утвердить этот запрос на проверку?';

  @override
  String get confirmRejectVerification => 'Отклонить этот запрос на проверку?';

  @override
  String get approvalSuccessful => 'Учетная запись утверждена';

  @override
  String get rejectionSuccessful => 'Аккаунт отклонен';

  @override
  String get verificationDecisionFailed =>
      'Что-то пошло не так. Пожалуйста, попробуйте еще раз.';

  @override
  String get idCard => 'Национальный ID';

  @override
  String get emailConfirmationTitle => 'Проверьте свою электронную почту';

  @override
  String get emailVerifiedTitle => 'Ваш e-mail подтвержден';

  @override
  String get emailVerifiedBody =>
      'Спасибо! Ваша электронная почта была успешно подтверждена, и теперь ваша учетная запись активирована. Теперь вы можете зарегистрироваться и пользоваться всеми услугами Delwaqty.';

  @override
  String get emailVerifiedOk => 'Продолжать';

  @override
  String get emailNotConfirmed =>
      'Ваша электронная почта пока не подтверждена. Проверьте свой почтовый ящик и нажмите ссылку активации, которую мы отправили. Нужна еще раз?';

  @override
  String get resendActivationEmail => 'Отправить электронное письмо активации';

  @override
  String get documentsSectionTitle => 'Заполните свою проверку';

  @override
  String get documentsSectionMessage =>
      'Загрузите документы, чтобы представить свою учетную запись для проверки.';

  @override
  String get submitDocuments => 'Представить документы';

  @override
  String get documentsUploaded => 'Документы, успешно загруженные';

  @override
  String get documentsUploadFailed =>
      'Не удалось загрузить документы. Пожалуйста, попробуйте еще раз.';

  @override
  String get selectRegion => 'Выберите свой регион';

  @override
  String get regionSearchHint => 'Поисковые мухафазы, центры, деревни';

  @override
  String get regions => 'Регионы';

  @override
  String get regionSaved => 'Регион спасен';

  @override
  String get regionSelectionFailed => 'Не удалось спасти регион';

  @override
  String get regionUnavailable =>
      'Эта область больше не доступна. Выбери другую.';

  @override
  String get selectPlace => 'Выберите это место';

  @override
  String get allOfEgypt => 'Весь Египет';

  @override
  String get storefrontLocationRequired =>
      'Сначала установите местоположение вашего магазина на карте, а затем сохраните.';

  @override
  String get storefrontNoLocationBody =>
      'Клиенты рядом с вами не могут найти ваш магазин. Установите его место на карте со страницы Storefront.';

  @override
  String get storefrontNoLocationTitle => 'У вашего магазина пока нет места';

  @override
  String get subRegionsEmpty => 'Под этим местом нет субрегионов.';

  @override
  String get regionDistrict => 'район';

  @override
  String get regionCity => 'Город';

  @override
  String get regionNewCity => 'Новый город';

  @override
  String get regionArea => 'район';

  @override
  String get notificationToday => 'Сегодня';

  @override
  String get notificationYesterday => 'Вчера';

  @override
  String get notificationOlder => 'пожилой';

  @override
  String get notificationPriorityHigh => 'высокий';

  @override
  String get loadMore => 'Загрузить больше';

  @override
  String get campaignTitle => 'Кампания';

  @override
  String get campaignNotFound => 'Кампания не найдена';

  @override
  String get campaignStatus => 'статус';

  @override
  String get campaignType => 'Тип';

  @override
  String get campaignDates => 'Даты';

  @override
  String get campaignDescription => 'Описание';

  @override
  String get adminCommandCenter => 'Командный центр';

  @override
  String get adminMembers => 'Члены';

  @override
  String get adminUsersPage => 'Пользователи';

  @override
  String get adminMerchants => 'Продавцы';

  @override
  String get adminDrivers => 'Водители';

  @override
  String get permOrdersView => 'Посмотреть заказы';

  @override
  String get permOrdersManage => 'Управлять заказами';

  @override
  String get adminOrdersPage => 'Заказы';

  @override
  String get adminDeliveries => 'Доставки';

  @override
  String get adminEscalations => 'Эскалация';

  @override
  String get adminFinancialCenter => 'Финансовый центр';

  @override
  String get adminTransactionLedger => 'Сделка Ledger';

  @override
  String get adminWalletIntelligence => 'Кошелек разведки';

  @override
  String get adminServicePerformance => 'Производительность';

  @override
  String get adminServices => 'Услуги';

  @override
  String get adminServiceCompletion => 'Завершение обслуживания';

  @override
  String get adminSLA => 'Соблюдение SLA';

  @override
  String get adminServicePerformancePending =>
      'Данные об исполнении служебных обязанностей';

  @override
  String get adminSLAPlaceholder => 'Данные SLA находятся на рассмотрении';

  @override
  String get adminServiceCompletionPending =>
      'Данные о завершении обслуживания в ожидании';

  @override
  String get adminAnalytics => 'Аналитика';

  @override
  String get adminPushNotifications => 'Push уведомления';

  @override
  String get adminDeliveryIntelligence => 'Доставка разведданных';

  @override
  String get adminMerchantIntelligence => 'Торговая разведка';

  @override
  String get adminProviderIntelligence => 'Торговая разведка';

  @override
  String get adminSettingsPage => 'Настройки';

  @override
  String get adminSettingsMenu => 'Меню настроек';

  @override
  String get adminPlatformConfig => 'Настройки платформы';

  @override
  String get adminMore => 'Меры';

  @override
  String get adminQuickActions => 'Быстрые действия';

  @override
  String get adminOperationsSection => 'Операции';

  @override
  String get adminSupportSection => 'Поддержка';

  @override
  String get adminFinancialSection => 'Финансовый';

  @override
  String get adminMarketingSection => 'Маркетинг';

  @override
  String get adminAdvancedSection => 'продвинутый';

  @override
  String get adminCollapse => 'Административное меню Collapse';

  @override
  String get adminExpand => 'Расширить меню admin';

  @override
  String get adminLeadershipSection => 'Лидерство';

  @override
  String get adminMembersSection => 'Члены';

  @override
  String get adminPlatformSection => 'Платформа';

  @override
  String get adminAdministrationSection => 'Администрирование';

  @override
  String get adminSettingsGroupSection => 'Настройки Admin';

  @override
  String get adminShellMenu => 'Меню администратора';

  @override
  String get adminCommissions => 'Комиссии';

  @override
  String get adminCommissionManagement => 'Комиссии';

  @override
  String get adminCommissionManagementDesc =>
      'Настройка правил активной комиссии для каждого типа учетной записи, типа обслуживания и категории обслуживания';

  @override
  String get adminApprovals => 'Утверждение';

  @override
  String get adminApprovalsCenter => 'Утвердительный центр';

  @override
  String get adminApprovalsCenterDesc =>
      'Определить ожидающие админ, удаление членов, санкции, кампании и запросы на утверждение конфигурации';

  @override
  String get adminPersonalSettings => 'Персональные настройки';

  @override
  String get adminPersonalSettingsDesc =>
      'Предпочтения, хранящиеся на этом устройстве';

  @override
  String get adminGlobalSettings => 'Настройки глобальной платформы';

  @override
  String get adminGlobalSettingsDesc =>
      'Конфигурация всей платформы, которая влияет на каждого администратора';

  @override
  String get adminLanguage => 'Язык администратора';

  @override
  String get adminLanguageDesc =>
      'Независимость от языка приложения. Арабский по умолчанию';

  @override
  String get commissionAccountGroup => 'Типы аккаунтов';

  @override
  String get commissionServiceTypeGroup => 'Типы услуг';

  @override
  String get commissionServiceTypeCourier => 'Курьер';

  @override
  String get commissionServiceTypeDocumentDelivery => 'Доставка документов';

  @override
  String get commissionServiceTypeFlowerDelivery => 'Доставка цветов';

  @override
  String get commissionServiceTypeFoodDelivery => 'Доставка еды';

  @override
  String get commissionServiceTypeGroceryDelivery => 'Доставка продуктов';

  @override
  String get commissionServiceTypeMarketplaceDelivery => 'Доставка на рынок';

  @override
  String get commissionServiceTypePackageDelivery => 'Доставка посылок';

  @override
  String get commissionServiceTypeRetailDelivery => 'Розничная доставка';

  @override
  String get commissionServiceTypeRide => 'прокатиться';

  @override
  String get commissionServiceCategoryGroup => 'Категории услуг';

  @override
  String get commissionChange => 'Изменение курса';

  @override
  String get commissionNewRate => 'Новая ставка (%)';

  @override
  String get commissionRateHint => 'Ставка от 0 до 50';

  @override
  String get commissionSave => 'Скидка';

  @override
  String get commissionRateUpdated => 'Обновленная ставка комиссии';

  @override
  String get commissionRateFailed => 'Не удалось обновить ставку комиссии';

  @override
  String get commissionEffectiveFrom => 'Эффективный от';

  @override
  String commissionScheduled(String rate, String date) {
    return 'Расписание: $rate% от $date';
  }

  @override
  String get commissionNoExpiry => 'Нет истечения срока';

  @override
  String get commissionActive => 'Активный';

  @override
  String get commissionHistory => 'История';

  @override
  String get commissionAccountCustomer => 'Клиенты';

  @override
  String get commissionAccountAdmin => 'Персонал платформы';

  @override
  String get commissionAccountDriver => 'Водители';

  @override
  String get commissionAccountProvider => 'Продавцы';

  @override
  String get commissionAccountMerchant => 'Продавцы';

  @override
  String get commissionCategoryRestaurant => 'рестораны';

  @override
  String get commissionCategoryGrocery => 'Винодельни';

  @override
  String get commissionCategoryMarketplace => 'рыночная площадка';

  @override
  String get commissionCategoryPlumbing => 'сантехника';

  @override
  String get commissionCategoryElectrical => 'электрический';

  @override
  String get commissionCategoryCleaning => 'уборка';

  @override
  String get approvalRequest => 'Ходатайство об утверждении';

  @override
  String get approvalRequests => 'Запросы на одобрение';

  @override
  String get approvalDecide => 'Решать';

  @override
  String get approveRequest => 'одобрять';

  @override
  String get rejectRequest => 'Отклонить';

  @override
  String get rejectionReasonHint => 'Отказ требует причины';

  @override
  String get approvalApproved => 'Утвержденный';

  @override
  String get approvalRejected => 'отклонено';

  @override
  String get approvalPending => 'В ожидании';

  @override
  String get approvalRequestApproved => 'Запрос утвержден';

  @override
  String get approvalRequestRejected => 'Запрос отклонен';

  @override
  String get approvalConfirmApprove => 'Утвердить эту просьбу?';

  @override
  String get approvalConfirmReject => 'Отклонить эту просьбу?';

  @override
  String get approvalDecisionFailed => 'Не удалось принять решение по запросу';

  @override
  String get requestedBy => 'Запрошенный';

  @override
  String get requester => 'Запрашивающий';

  @override
  String get reason => 'Причина';

  @override
  String get noPendingApprovals => 'Нет ожидающих запросов на одобрение';

  @override
  String get reqTypeAdminCreate => 'Создать admin';

  @override
  String get reqTypeAdminRole => 'Изменение роли администратора';

  @override
  String get reqTypeAdminRegion => 'Изменение административного района';

  @override
  String get reqTypeAdminSupervisor => 'Смена супервайзера';

  @override
  String get reqTypeAdminDeactivate => 'Деактивировать admin';

  @override
  String get reqTypeCampaign => 'Утверждение кампании';

  @override
  String get reqTypeMemberBan => 'Запрет для членов';

  @override
  String get reqTypeMemberDelete => 'Удаление члена';

  @override
  String get reqTypeOfferApprove => 'Одобрение предложения';

  @override
  String get reqTypeOfferPublish => 'Опубликовать предложение';

  @override
  String get reqTypeRewardConfig => 'Вознаграждение за изменение конфигурации';

  @override
  String get periodToday => 'Сегодня';

  @override
  String get periodWeek => 'На этой неделе';

  @override
  String get periodMonth => 'В этом месяце';

  @override
  String get periodQuarter => 'В этом квартале';

  @override
  String get periodAll => 'Все';

  @override
  String get dashGroupPlatform => 'Платформа';

  @override
  String get dashGroupOperations => 'Операции';

  @override
  String get dashGroupFinancial => 'Финансовый';

  @override
  String get dashGroupRisk => 'Риск';

  @override
  String get kpiTotalUsers => 'Всего пользователей';

  @override
  String get kpiActiveMerchants => 'Активные продавцы';

  @override
  String get kpiOnlineDrivers => 'Онлайн водители';

  @override
  String get kpiPendingVerification => 'В ожидании проверок';

  @override
  String get kpiTotalOrders => 'Общие заказы';

  @override
  String get kpiOpenComplaints => 'Открытые жалобы';

  @override
  String get kpiActiveSanctions => 'Активные санкции';

  @override
  String get kpiTotalGmv => 'Общий GMV';

  @override
  String get kpiPlatformCommission => 'Платформенная комиссия';

  @override
  String get kpiWalletLiability => 'Ответственность кошелька';

  @override
  String get kpiPaymentFailures => 'Неудачи с оплатой';

  @override
  String get kpiPendingWithdrawals => 'В ожидании снятия';

  @override
  String get kpiCancelledOrders => 'Отмененные заказы';

  @override
  String get kpiPendingOrders => 'Предстоящие заказы';

  @override
  String get revenueGmv => 'Общий GMV';

  @override
  String get revenuePlatformCommission => 'Платформенная комиссия';

  @override
  String get revenueDeliveryGmv => 'Поставка GMV';

  @override
  String get operationalAlertsTitle => 'Оперативные оповещения';

  @override
  String get noOperationalAlerts => 'Никаких предупреждений';

  @override
  String get platformHealthy => 'Платформа работает в обычном режиме';

  @override
  String get allGovernorates => 'Все губернаторы';

  @override
  String get weeksAgo => 'нед. назад';

  @override
  String get recentActivityTitle => 'Недавние мероприятия';

  @override
  String get memberNotFound => 'Член не найден';

  @override
  String get memberNotFoundMessage =>
      'Этот член не существует или у вас нет доступа.';

  @override
  String get unnamed => 'Безымянный';

  @override
  String get onlineBadge => 'онлайн';

  @override
  String lastSeenLabel(Object time) {
    return 'Оригинальное название: $time';
  }

  @override
  String get identitySection => 'Идентичность';

  @override
  String get userTypeLabel => 'Тип пользователя';

  @override
  String get avatarUrl => 'URL аватара';

  @override
  String get tradeLicense => 'Торговая лицензия';

  @override
  String get verificationSection => 'проверка';

  @override
  String get failedToLoad => 'Не удалось загрузить';

  @override
  String get noVerificationAttempts => 'Никаких попыток проверки';

  @override
  String get attempts => 'Попытки';

  @override
  String get reviewedBy => 'Пересмотренный By';

  @override
  String get approveVerification => 'Утвердить проверку';

  @override
  String get rejectVerification => 'Отклонить проверку';

  @override
  String get approvalNote => 'Факультативная записка об утверждении';

  @override
  String get rejectionReasonRequired => 'Причина отказа *';

  @override
  String get locationSection => 'Местоположение';

  @override
  String get governorate => 'губернаторство';

  @override
  String get coordinates => 'координаторы';

  @override
  String get lastLocationUpdate => 'Последнее обновление местоположения';

  @override
  String get activityTimelineSection => 'Сроки деятельности';

  @override
  String get failedToLoadTimeline => 'Не удалось загрузить график';

  @override
  String get noEventsYet => 'Никаких событий пока';

  @override
  String get totalSpending => 'Общие расходы';

  @override
  String get deliveriesSection => 'Доставки';

  @override
  String get merchantOrdersSection => 'Торговые заказы';

  @override
  String get jobsSection => 'Вакансии';

  @override
  String get ordersRequestsSection => 'Заказы и запросы';

  @override
  String get responseRate => 'Скорость отклика';

  @override
  String get completionRate => 'Ставка завершения';

  @override
  String get serviceArea => 'Зона обслуживания';

  @override
  String get walletFinancialsSection => 'Кошелек и финансы';

  @override
  String get failedToLoadFinancials => 'Не удалось загрузить финансы';

  @override
  String get noFinancialData => 'Нет финансовых данных';

  @override
  String get balance => 'Баланс';

  @override
  String get availableStat => 'Доступный';

  @override
  String get totalEarned => 'Полностью заработанный';

  @override
  String get withdrawnStat => 'отозванный';

  @override
  String get commissionsStat => 'Комиссии';

  @override
  String get refunds => 'Возврат средств';

  @override
  String get earningsCommissionsSection => 'Прибыль и комиссии';

  @override
  String get noEarningsData => 'Нет данных о доходах';

  @override
  String get driverNetEarningsRecent => 'Чистая прибыль (недавние поездки)';

  @override
  String get driverTripNetEarnings => 'Прибыль от поездки (нетто)';

  @override
  String get driverEarningsAdjustments => 'Коррекция (коррекция)';

  @override
  String get driverTotalEarnings => 'Общий доход';

  @override
  String get grossEarnings => 'Валовая прибыль';

  @override
  String get commissionRate => 'Комиссионная ставка';

  @override
  String get netEarnings => 'Чистая прибыль';

  @override
  String get paid => 'Оплачиваемый';

  @override
  String get complaintsSection => 'Жалобы';

  @override
  String get noComplaintsFound => 'Никаких жалоб не найдено';

  @override
  String get resolvedStat => 'решенный';

  @override
  String get escalated => 'Эскалированный';

  @override
  String get urgent => 'срочный';

  @override
  String get latestComplaints => 'Последние жалобы';

  @override
  String get noSupportConversations => 'Никаких разговоров поддержки';

  @override
  String get conversations => 'Беседы';

  @override
  String get emergencyStat => 'Чрезвычайное положение';

  @override
  String get sanctionsSection => 'Санкции';

  @override
  String get activeSanctions => 'Активные санкции';

  @override
  String get issueSanction => 'Вопрос о санкциях';

  @override
  String get sanctionType => 'Тип';

  @override
  String get warning => 'Предупреждение';

  @override
  String get fine => 'Хорошо';

  @override
  String get suspension => 'Приостановка';

  @override
  String get temporaryBan => 'Временный запрет';

  @override
  String get permanentBan => 'Постоянный запрет';

  @override
  String get enterSanctionReason => 'Введите причину для санкции';

  @override
  String get issue => 'Вопрос';

  @override
  String get sanctionIssued => 'Санкции выданы';

  @override
  String issuedBy(Object issuer) {
    return 'от $issuer';
  }

  @override
  String get revoke => 'отозвать';

  @override
  String get revokeSanction => 'Отменить санкции';

  @override
  String revokeQuestion(Object type) {
    return 'Отменить $type?';
  }

  @override
  String get enterRevocationReason => 'Введите причину отзыва';

  @override
  String get sanctionRevoked => 'Санкции отменены';

  @override
  String get documentsSection => 'Документы';

  @override
  String get documentSubmitted => 'представленный';

  @override
  String get adminActionsSection => 'Административные действия';

  @override
  String get verificationDecision => 'Решение о проверке';

  @override
  String get restrictAccount => 'Ограниченный аккаунт';

  @override
  String get suspendAccount => 'Приостановить аккаунт';

  @override
  String get restoreAccount => 'Восстановить аккаунт';

  @override
  String actionAccountTitle(Object action) {
    return 'Аккаунт $action';
  }

  @override
  String actionConfirmMessage(Object action) {
    return 'Вы уверены, что хотите использовать этот аккаунт $action?';
  }

  @override
  String get enterReason => 'Введите причину';

  @override
  String get restorationUnsupported =>
      'Восстановление не поддерживается через API; свяжитесь с владельцем, чтобы восстановить учетную запись.';

  @override
  String accountActionCompleted(Object action) {
    return 'Аккаунт $action завершен';
  }

  @override
  String failedWithError(Object error) {
    return 'Провал: $error';
  }

  @override
  String get submitDeletionRequest => 'Запрос на удаление представления';

  @override
  String get deletionRequestSubmitted =>
      'Запрос об исключении, представленный на утверждение';

  @override
  String get deleteAccountMessage =>
      'Это навсегда деактивирует пользователя и анонимизирует его персональные данные. Для рассмотрения представляется просьба об утверждении.';

  @override
  String memberEmailLabel(Object email) {
    return 'Электронная почта: $email';
  }

  @override
  String get allUsersSafe => 'Все пользователи платформы в безопасности';

  @override
  String get noCriticalAlerts => 'Никаких критических предупреждений';

  @override
  String get noCriticalIssues =>
      'Никакие критические вопросы не требуют вмешательства.';

  @override
  String get timeNow => 'Теперь';

  @override
  String sinceMinutes(Object count) {
    return 'С $count мин.';
  }

  @override
  String sinceHours(Object count) {
    return 'С $count ч.';
  }

  @override
  String sinceDays(Object count) {
    return 'С $count дн.';
  }

  @override
  String get driversSection => 'Водители';

  @override
  String get totalDrivers => 'Всего водителей';

  @override
  String get verifiedStat => 'проверенный';

  @override
  String get deliveryPerformance => 'Производительность доставки';

  @override
  String get driverEarnings => 'Доходы водителей';

  @override
  String get withdrawalsSection => 'Снятие средств';

  @override
  String pendingWithdrawalsCount(Object count) {
    return '$count в ожидании снятия';
  }

  @override
  String paidWithdrawalsCount(Object count) {
    return '$count оплатил снятие средств';
  }

  @override
  String get revenueSummary => 'Резюме поступлений';

  @override
  String get commissionRules => 'Правила Комиссии';

  @override
  String get returnsLabel => 'Возвращение';

  @override
  String get commissionRate3 => '3%-я комиссия';

  @override
  String get realizedStat => 'реализуемый';

  @override
  String activeRulesCount(Object count) {
    return 'Активные правила ($count)';
  }

  @override
  String get serviceBookingType => 'Услуга';

  @override
  String get amount => 'Сумма';

  @override
  String get commissionLabel => 'Комиссия';

  @override
  String get netLabel => 'нет';

  @override
  String get totalLiability => 'Общая ответственность';

  @override
  String get merchantsByType => 'Продавцы по типу';

  @override
  String get providersByCategory => 'Продавцы по категориям';

  @override
  String get bookingsByCategory => 'Бронирование по категориям';

  @override
  String get typeLabel => 'Тип';

  @override
  String get statusLabel => 'статус';

  @override
  String get completedDeliveries => 'Завершенные поставки';

  @override
  String get pendingDeliveries => 'В ожидании поставок';

  @override
  String get cancelledDeliveries => 'Отмененные поставки';

  @override
  String get deliveryGmv => 'Поставка GMV';

  @override
  String get pendingWithdrawalsAmount => 'Предполагаемая сумма вывода';

  @override
  String get paidWithdrawalsAmount => 'Выплаченная сумма снятия';

  @override
  String get status => 'статус';

  @override
  String get region => 'регион';

  @override
  String get history => 'История';

  @override
  String get lastSeen => 'Последний увиденный';

  @override
  String get reasonRequired => 'Причина **';

  @override
  String get restrict => 'Ограничение';

  @override
  String get restore => 'Восстановление';

  @override
  String get submitted => 'Представленный';

  @override
  String get activeStat => 'Активный';

  @override
  String expiresIn(Object expiry) {
    return 'истекает $expiry';
  }

  @override
  String get onlineStat => 'Онлайн';

  @override
  String get pendingStat => 'В ожидании';

  @override
  String get unverified => 'непроверенный';

  @override
  String get newest => 'новейший';

  @override
  String get oldest => 'старейший';

  @override
  String get applyFilters => 'Применять фильтры';

  @override
  String get failedToLoadMembers => 'Не удалось загрузить членов';

  @override
  String get tryAdjustingSearch => 'Попробуйте настроить поиск или фильтры.';

  @override
  String get memberProfile => 'Профиль участника';

  @override
  String get sanctionTypeLabel => 'Тип санкций';

  @override
  String get durationDays => 'Длительность (дни)';

  @override
  String get contact => 'Контакт';

  @override
  String roleValueLabel(Object role) {
    return 'Роль: $role';
  }

  @override
  String get noActiveSanctions => 'Никаких активных санкций';

  @override
  String get timeline => 'шкала времени';

  @override
  String get memberOperationsCenter => 'Членский операционный центр';

  @override
  String get selectMemberHint => 'Выберите участника для просмотра деталей';

  @override
  String get allRoles => 'Все роли';

  @override
  String get nameLabel => 'Имя';

  @override
  String get retryLabel => 'повторять';

  @override
  String failedToIssueSanction(Object error) {
    return 'Не удалось ввести санкции: $error';
  }

  @override
  String failedToRevoke(Object error) {
    return 'Не удалось отозвать: $error';
  }

  @override
  String get amountDollars => 'Сумма (\$)';

  @override
  String get homeServiceCategoryPlumbing => 'сантехника';

  @override
  String get homeServiceCategoryElectrical => 'электрический';

  @override
  String get homeServiceCategoryCarpentry => 'Карпентри';

  @override
  String get homeServiceCategoryACMaintenance => 'AC техническое обслуживание';

  @override
  String get homeServiceCategoryPainting => 'живопись';

  @override
  String get homeServiceCategoryCleaning => 'уборка';

  @override
  String get homeServiceCategoryPestControl => 'Борьба с вредителями';

  @override
  String get homeServiceCategoryApplianceRepair => 'Ремонт бытовой техники';

  @override
  String get homeServiceCategoryOther => 'Другие услуги';

  @override
  String get bookingSentSuccessfully => 'Бронирование отправлено успешно';

  @override
  String get bookingErrorTryAgain => 'Ошибка, попробуйте еще раз';

  @override
  String get chooseServiceProvider => 'Выберите продавца';

  @override
  String get errorTitle => 'Ошибка';

  @override
  String get failedToLoadProviders => 'Не удалось загрузить продавцов';

  @override
  String get noProvidersAvailable => 'Торговцев нет в наличии';

  @override
  String get noAvailableProviders => 'Доступных продавцов не найдено';

  @override
  String get dateAndTimeOfBooking => 'Дата и время бронирования';

  @override
  String get problemDescription => 'Описание проблемы';

  @override
  String get explainProblemDetail => 'Объясните проблему подробно...';

  @override
  String get additionalNotesOptional =>
      'Дополнительные примечания (факультативно)';

  @override
  String get confirmBooking => 'Подтвердить бронирование';

  @override
  String get deleteAccountDirectMessage =>
      'Как владелец, эта учетная запись будет удалена навсегда.';

  @override
  String get deleteNow => 'Удалить сейчас';

  @override
  String get memberDeletedSuccessfully => 'Удаленный аккаунт успешно';

  @override
  String ownerPermanentDeleteConfirm(Object name) {
    return 'Участник $name будет навсегда удален с платформы и не сможет вернуться. Это не может быть отменено.';
  }

  @override
  String get profileUpdated => 'Обновленный профиль';

  @override
  String get verificationDecisionSuccessful => 'Решение о проверке сохранено';

  @override
  String get adminProfile => 'Профиль администратора';

  @override
  String get adminEarnings => 'Мой заработок';

  @override
  String get adminEarningsDesc =>
      'Доход, полученный от вашего управляемого региона';

  @override
  String get adminRole => 'Роль';

  @override
  String get adminPosition => 'Позиция';

  @override
  String get adminAssignedRegion => 'Назначенный регион';

  @override
  String get totalEarnings => 'Полная прибыль';

  @override
  String get platformRevenueShare => 'Платформенная прибыль';

  @override
  String get regionPerformance => 'Показатели региона';

  @override
  String get assignSubAdmin => 'Назначение субадмина';

  @override
  String get revokePermission => 'Отозвать разрешение';

  @override
  String get grantPermission => 'Разрешение на грант';

  @override
  String get permissionNeedsAdminRoleFirst =>
      'Сначала выберите роль администратора (этап 1). Разрешения не предоставляются неадминистративному члену автоматически.';

  @override
  String get permissionGrantNeedsAdminRoleHint =>
      'Для получения нового разрешения сначала требуется роль администратора (этап 1). Уже предоставленные разрешения могут быть отозваны.';

  @override
  String get permissionDelegation => 'Разрешение делегации';

  @override
  String get deletionApprovalPending => 'Удаление Approval Pending';

  @override
  String get approveDeletion => 'Утвердить удаление';

  @override
  String get rejectDeletion => 'Отклонить удаление';

  @override
  String get deletionApproved => 'Удаление утверждено';

  @override
  String get deletionRejected => 'Удаление отклонено';

  @override
  String get pendingDeletions => 'В ожидании удаления';

  @override
  String get ownerFullAccess => 'Полный доступ (владелец)';

  @override
  String get governorateAdmin => 'Административный совет';

  @override
  String get centerAdmin => 'Администратор центра';

  @override
  String get villageAdmin => 'Деревенский администратор';

  @override
  String get countryAdmin => 'Страновой администратор';

  @override
  String get regionGovernorate => 'губернаторство';

  @override
  String get regionCenter => 'Центр';

  @override
  String get regionVillage => 'Деревня';

  @override
  String get regionEzba => 'Эзба';

  @override
  String get regionNagaa => 'Нагаа';

  @override
  String get regionCountry => 'Страна';

  @override
  String get assignRegion => 'Назначить регион';

  @override
  String get selectGovernorate => 'Выберите Губернаторство';

  @override
  String get selectCenter => 'Выберите центр';

  @override
  String get selectVillage => 'Выберите Vills';

  @override
  String get noAdmins => 'Админы не найдены';

  @override
  String get noPendingDeletions => 'Никаких исключений в ожидании';

  @override
  String get allCaughtUp => 'Все наверху!';

  @override
  String get deviceUnlockTitle => 'Разблокировать приложение';

  @override
  String get deviceUnlockSubtitle =>
      'Войдите с вашим отпечатком пальца, PIN-кодом устройства или лицом';

  @override
  String get deviceUnlockAction => 'Разблокировать';

  @override
  String get deviceUnlockAnotherAccount => 'Используйте другой аккаунт';

  @override
  String get deviceUnlockFailed => 'Unlock не удалось, попробуйте еще раз';

  @override
  String get deviceUnlockLockedOut =>
      'Слишком много попыток устройства, используйте свой пароль';

  @override
  String get deviceUnlockNotEnrolled =>
      'Нет биометрических или учетных данных устройства';

  @override
  String get deviceUnlockStale =>
      'Сохраненные учетные данные недействительны, войдите с вашим паролем';

  @override
  String get deviceUnlockSignOutFailed =>
      'Я не мог подписаться на этот телефон. Попробуйте еще раз или закройте и откройте приложение.';

  @override
  String get adminMgmtList => 'Административное управление';

  @override
  String get adminMgmtRefresh => 'освежить';

  @override
  String get adminMgmtCreate => 'Создайте админ';

  @override
  String get adminMgmtSearch => 'Поисковые администраторы...';

  @override
  String get adminMgmtFilterRole => 'Роль';

  @override
  String get adminMgmtFilterStatus => 'статус';

  @override
  String get adminMgmtFilterRegion => 'регион';

  @override
  String get adminMgmtAll => 'Все';

  @override
  String get adminMgmtRoleOwner => 'Владелец';

  @override
  String get adminMgmtRoleAdmin => 'Администрировать';

  @override
  String get adminMgmtRoleCountryAdmin => 'Страновой администратор';

  @override
  String get adminMgmtRoleGovernorateAdmin => 'Административное управление';

  @override
  String get adminMgmtRoleCenterAdmin => 'Административный центр';

  @override
  String get adminMgmtRoleVillageAdmin => 'Деревенский администратор';

  @override
  String get adminMgmtVerificationGrantOwnerOnly =>
      'Этот администратор имеет грант на проверку. Только владелец может понизить или деактивировать их.';

  @override
  String get adminMgmtPermSearch => 'Разрешения на поиск...';

  @override
  String get adminOwnerCheckFailed =>
      'Вы не можете проверить, являетесь ли вы владельцем. Разрешения только для владельцев не предоставляются до тех пор, пока проверка владельца не увенчается успехом; другие действия проверяются при их попытке.';

  @override
  String get adminPromoteRegionRequired =>
      'Сначала выберите регион — администратор без региона не проскальзывает.';

  @override
  String get adminPromotePermsLoadFailed =>
      'Не удалось загрузить текущие разрешения. Попробуйте еще раз, прежде чем экономить.';

  @override
  String get adminForbiddenTitle => 'Не допускается';

  @override
  String get adminForbiddenBody => 'У вас нет права открывать этот раздел.';

  @override
  String get adminMgmtListCapHint =>
      'Показаны первые 200 администраторов. Используйте поиск, чтобы найти других.';

  @override
  String get adminWalletConfirmTitle => 'Подтвердить передачу';

  @override
  String get adminWalletLookupFirst =>
      'Сначала проверьте владельца аккаунта, затем подтвердите.';

  @override
  String adminWalletConfirmBody(String amount, String holder, String balance) {
    return 'Применить $amount к кошельку $holder? Новый баланс составит $balance.';
  }

  @override
  String get adminWalletInsufficientBalance =>
      'Этот дебет больше, чем текущий баланс, поэтому он будет отклонен.';

  @override
  String get adminWalletLookupForbidden =>
      'Только владелец может найти держателей кошельков.';

  @override
  String get adminWalletAccountNotFound =>
      'Для этого удостоверения не было найдено ни одного аккаунта.';

  @override
  String get memberRestoreSuccess => 'Аккаунт восстановлен';

  @override
  String get memberRestoreFailed => 'Не удалось восстановить аккаунт';

  @override
  String get adminMgmtStatusActive => 'Активный';

  @override
  String get adminMgmtStatusInactive => 'неактивный';

  @override
  String get adminMgmtSortCreated => 'новейший';

  @override
  String get adminMgmtSortName => 'Имя';

  @override
  String get adminMgmtSortRole => 'Роль';

  @override
  String get adminMgmtRegion => 'регион';

  @override
  String get adminMgmtUnknown => 'неизвестный';

  @override
  String get adminMgmtPage => 'Страница';

  @override
  String get adminMgmtNoAdmins => 'Админы не найдены';

  @override
  String get adminMgmtFailed => 'Операция провалилась';

  @override
  String get adminMgmtCreateTitle => 'Создать аккаунт Admin';

  @override
  String get adminMgmtFullName => 'Полное имя';

  @override
  String get adminMgmtEmail => 'Электронная почта';

  @override
  String get adminMgmtFullNameRequired => 'Требуется полное имя';

  @override
  String get adminMgmtEmailInvalid => 'Введите действительный e-mail';

  @override
  String get adminMgmtPassword => 'Пароль';

  @override
  String get adminMgmtPasswordHint => 'Не менее 8 персонажей';

  @override
  String get adminMgmtSelectSupervisor => 'Выберите руководителя';

  @override
  String get adminMgmtSelectRegion => 'Выберите регион';

  @override
  String get adminMgmtNone => 'Нет';

  @override
  String get adminMgmtCancel => 'отменять';

  @override
  String get adminMgmtCreateSuccess => 'Создана учетная запись Admin';

  @override
  String get adminMgmtProfile => 'Профиль администратора';

  @override
  String get adminMgmtIdentity => 'Идентичность';

  @override
  String get adminMgmtAccountStatus => 'Статус аккаунта';

  @override
  String get adminMgmtLastActivity => 'Последняя активность';

  @override
  String get adminMgmtNotTracked => 'Не отслеживается';

  @override
  String get adminMgmtHierarchy => 'Иерархия';

  @override
  String get adminMgmtSupervisor => 'Руководитель';

  @override
  String get adminMgmtChangeSupervisor => 'Смена руководителя';

  @override
  String get adminMgmtRegionScope => 'Сфера охвата регионов';

  @override
  String get adminMgmtScopeSelf => 'Только самость';

  @override
  String get adminMgmtScopeDescendants => 'Себя + потомки';

  @override
  String get adminMgmtAssignRegion => 'Назначить регион';

  @override
  String get adminMgmtPermissions => 'Разрешения';

  @override
  String get adminMgmtEffective => 'Эффективные разрешения';

  @override
  String get adminMgmtGranted => 'Явно предоставлено';

  @override
  String get adminMgmtGrant => 'Грант';

  @override
  String get adminMgmtRevoke => 'отозвать';

  @override
  String get adminMgmtAudit => 'История аудита';

  @override
  String get adminMgmtNoAudit => 'Нет истории аудита';

  @override
  String get adminMgmtDeactivate => 'деактивировать';

  @override
  String get adminMgmtReactivate => 'Реактивировать';

  @override
  String get adminMgmtConfirm => 'Подтвердите';

  @override
  String get adminMgmtReason => 'Причина';

  @override
  String get adminMgmtReasonHint => 'Предоставьте причину для этого действия';

  @override
  String get adminMgmtId => 'ID';

  @override
  String get adminMgmtStatus => 'статус';

  @override
  String get adminMgmtScope => 'Охват';

  @override
  String get adminMgmtNotFound => 'Административный не найден';

  @override
  String get adminMgmtAssignRole => 'Назначать роль';

  @override
  String get adminMgmtSelectRole => 'Выберите роль';

  @override
  String get adminMgmtRoleUpdated => 'Обновленная роль';

  @override
  String get adminMgmtGrantedUpdated => 'Разрешения обновлены';

  @override
  String get adminMgmtNoGrants => 'Нет явных грантов для отзыва';

  @override
  String get adminMgmtRole => 'Роль';

  @override
  String get adminMgmtRoleLabel => 'Роль';

  @override
  String get adminMgmtCreatedAt => 'Создан в';

  @override
  String get adminMgmtActions => 'Меры';

  @override
  String get adminMgmtDeactivated => 'Администратор деактивирован';

  @override
  String get adminMgmtReactivated => 'Реактивированный администратор';

  @override
  String get adminMgmtSupervisorUpdated => 'Обновленный супервайзер';

  @override
  String get adminMgmtRegionUpdated => 'Обновленный регион';

  @override
  String get bookingSubmitted => 'Бронирование представлено успешно';

  @override
  String get bookingErrorRetry =>
      'Произошла ошибка. Пожалуйста, попробуйте еще раз.';

  @override
  String get reservations => 'Бронирования';

  @override
  String get reset => 'Сброс';

  @override
  String get signOut => 'Подпишитесь';

  @override
  String get image => 'Изображение';

  @override
  String get nameAr => 'Имя (AR)';

  @override
  String get nameEn => 'Имя (EN)';

  @override
  String get sortOrder => 'Сортировать заказ';

  @override
  String get actions => 'Меры';

  @override
  String get complete => 'Полностью';

  @override
  String get upload => 'Загрузить';

  @override
  String get uploading => 'Загрузить...';

  @override
  String get descendants => 'потомки';

  @override
  String get self => 'Само собой';

  @override
  String get userApproved => 'Пользователь успешно одобрен';

  @override
  String get userRejected => 'Пользователь отклонил';

  @override
  String get adminAssigned => 'назначенный администратор';

  @override
  String get auditResourceServiceCategory => 'Категория обслуживания';

  @override
  String get auditCommissionRateUpdated => 'Обновленная ставка комиссии';

  @override
  String get walletTxCredit => 'Кредит';

  @override
  String get walletTxDebit => 'дебетовый';

  @override
  String get roleUpdated => 'Обновленная роль';

  @override
  String get addCategory => 'Добавить категорию';

  @override
  String get deleteCategory => 'Исключить категорию';

  @override
  String deleteCategoryConfirm(Object name) {
    return 'Удалить \"$name\"? Это не может быть отменено.';
  }

  @override
  String get adminCategories => 'Категории';

  @override
  String get adminCategoriesSubtitle =>
      'Управление категориями магазинов, изображениями и порядком отображения';

  @override
  String get adminCategoriesEmpty => 'Пока нет категорий';

  @override
  String get adminCategoriesEmptyHint =>
      'Добавьте свою первую категорию, чтобы начать';

  @override
  String get adminHomeServiceCategories => 'Категории домашних услуг';

  @override
  String get adminHomeServiceCategoriesEmpty => 'Домашних услуг пока нет';

  @override
  String get adminVerificationsSubtitle =>
      'Проверить и утвердить или отклонить регистрацию продавца и водителя';

  @override
  String get adminVerificationsEmpty => 'Никаких отложенных просьб';

  @override
  String adminPendingCount(Object count) {
    return '$count в ожидании';
  }

  @override
  String get editCategory => 'Категория редактирования';

  @override
  String get uploadImage => 'Загрузить изображение';

  @override
  String get removeImage => 'Удалить изображение';

  @override
  String get cancelReservationConfirm =>
      'Вы уверены, что хотите отменить это бронирование?';

  @override
  String get add => 'Добавить';

  @override
  String get documentUploaded => 'Документ, успешно загруженный';

  @override
  String get sequence => 'Заказ';

  @override
  String errorOccurred(Object error) {
    return 'Ошибка: $error';
  }

  @override
  String get todayRides => 'Сегодняшние поставки';

  @override
  String get noActiveTrip => 'Нет активной доставки';

  @override
  String get completedTrips => 'Завершенные поставки';

  @override
  String get kpiActiveDeliveries => 'Активные поставки';

  @override
  String get driverDuringTrip => 'Во время доставки';

  @override
  String get beforeTrip => 'Перед доставкой';

  @override
  String get afterTrip => 'После доставки';

  @override
  String get duringTrip => 'Во время доставки';

  @override
  String get beforeTripInstructions =>
      'Подтвердите адрес пикапа. Проверьте пункты заказа.';

  @override
  String get afterTripInstructions =>
      'Подтвердите завершение доставки. Собирайте отзывы.';

  @override
  String get duringTripInstructions =>
      'Следуйте по маршруту. Держите клиента в курсе.';

  @override
  String get notifyOnRide => 'Уведомить о доставке';

  @override
  String get notifyOnRideDescription =>
      'Оповещение доверенных контактов, когда доставка начинается';

  @override
  String get autoShareTrip => 'Доставка по автодоставке';

  @override
  String get autoShareTripDescription =>
      'Автоматически обмениваться живой доставкой с доверенными контактами';

  @override
  String get availability => 'Доступность';

  @override
  String get customersCanPlaceOrders => 'Клиенты могут размещать заказы';

  @override
  String get temporarilyUnavailable => 'Временно недоступен';

  @override
  String get storeOpenForBusiness => 'Магазин открыт для бизнеса';

  @override
  String get availabilityHint =>
      'Выключите, чтобы применить временное закрытие. Бэкенд остается источником истины.';

  @override
  String get weeklySchedule => 'недельное расписание';

  @override
  String get noScheduleSet => 'Нет расписания';

  @override
  String get configureWorkingHours =>
      'Настройка рабочего времени из настроек продавца.';

  @override
  String get pendingReview => 'Предстоящий обзор';

  @override
  String get notSubmitted => 'Пока не представлено';

  @override
  String get reapply => 'Повторное применение';

  @override
  String get choose => 'Выбрать';

  @override
  String get notUploaded => 'Не загружается';

  @override
  String get documentsSubmittedForReview =>
      'Документы, представленные на рассмотрение';

  @override
  String uploadedForReview(Object label) {
    return '$label загружен для просмотра';
  }

  @override
  String get replace => 'Заменить';

  @override
  String get license => 'Профессиональная лицензия';

  @override
  String get certification => 'Сертификация';

  @override
  String get docPreview => 'Предварительный документ';

  @override
  String docRemoved(Object label) {
    return '$label удалили';
  }

  @override
  String get financialCenter => 'Финансовый центр';

  @override
  String get walletBalance => 'Баланс кошелька';

  @override
  String get commission => 'Комиссия';

  @override
  String get noTransactionsYet => 'Никаких сделок пока нет.';

  @override
  String get pleaseLogInFinances =>
      'Пожалуйста, войдите, чтобы просмотреть свои финансы.';

  @override
  String get topUpAccount => 'Top Up Аккаунт';

  @override
  String get accountId => 'ID учетной записи';

  @override
  String get accountType => 'Тип аккаунта';

  @override
  String get provider => 'продавец';

  @override
  String get providerAdminLabel => 'Продавец (услуги)';

  @override
  String get note => 'Замечание';

  @override
  String get directTopupSuccess => 'Аккаунт успешно профинансирован';

  @override
  String directTopupFailed(Object reason) {
    return 'Топ-ап провалился: $reason';
  }

  @override
  String get accountIdRequired => 'Требуется ID аккаунта';

  @override
  String get requestTopUp => 'Запросить пополнение';

  @override
  String get noTopUpRequests => 'Запросов пока нет.';

  @override
  String topUpRequestCreated(Object code) {
    return 'Запрос сверху: $code';
  }

  @override
  String get submitRequest => 'Запрос на представление';

  @override
  String get pendingTopups => 'В ожидании пополнения';

  @override
  String get graceLabel => 'Грейс';

  @override
  String graceUsed(Object limit, Object remaining, Object used) {
    return 'Используемый $used / Limit $limit ($remaining оставшийся)';
  }

  @override
  String get topUpHistory => 'Верхняя история';

  @override
  String get transferReference => 'Справочная передача (факультативно)';

  @override
  String get messageOptional => 'Сообщение (необязательно)';

  @override
  String get paymentBankTransfer => 'Банковский перевод';

  @override
  String get paymentInstapay => 'InstaPay';

  @override
  String get paymentVodafoneCash => 'Vodafone наличные';

  @override
  String get paymentWallet => 'кошелек';

  @override
  String get walletPaymentFailed =>
      'Недостаточный баланс кошелька, поверх первого';

  @override
  String get paymentCash => 'наличные';

  @override
  String get proofOfPayment => 'Доказательство оплаты';

  @override
  String get tapToAddProof => 'Кнопка для прикрепления доказательства передачи';

  @override
  String get changeProof => 'Изменить доказательства';

  @override
  String get verification => 'проверка';

  @override
  String get identity => 'Идентичность';

  @override
  String get exitAppTitle => 'Приложение для выхода';

  @override
  String get exitAppConfirm => 'Вы уверены, что хотите выйти из приложения?';

  @override
  String get exitApp => 'выход';

  @override
  String get stayInApp => 'Оставайтесь на платформе';

  @override
  String get serviceOther => 'другой';

  @override
  String get noRequestsYet => 'Запросов пока нет';

  @override
  String get adminStartReview => 'Начать обзор';

  @override
  String get statusPending => 'В ожидании';

  @override
  String get statusReviewing => 'Обзор';

  @override
  String get statusApproved => 'Утвержденный';

  @override
  String get statusRejected => 'отклонено';

  @override
  String get statusCompleted => 'Завершено';

  @override
  String get statusCancelled => 'отменено';

  @override
  String get pickupAddress => 'Адрес пикапа';

  @override
  String get dropoffAddress => 'Выпадающий адрес';

  @override
  String get myRequests => 'Мои просьбы';

  @override
  String get noProvidersFound => 'Торговцев не нашли';

  @override
  String get noProvidersNearby =>
      'Никаких продавцов рядом с вами. Попробуйте больший радиус или проверьте позже.';

  @override
  String get searchRadius => 'Радиус поиска';

  @override
  String get perHour => 'час';

  @override
  String get scheduledTime => 'Запланированное время (факультативно)';

  @override
  String get openInMaps => 'Открыто в картах';

  @override
  String get chooseDateTime => 'Выберите дату и время';

  @override
  String get editScheduleTime => 'Редактировать';

  @override
  String get placeAndMap => 'Место и карта';

  @override
  String get openInMapsHint =>
      'Посмотреть расположение автомобиля водителя на карте';

  @override
  String get fillRequiredFields => 'Пожалуйста, заполните все необходимые поля';

  @override
  String get enterPickupHint => 'Например. 15 Талаат Харб Сент, Даунтаун';

  @override
  String get enterDropoffHint => 'Например. Новый Каир, Пятое поселение';

  @override
  String get enterPhoneHint => 'Например. 01012345678';

  @override
  String get enterNoteHint => 'Факультативная записка для водителя';

  @override
  String get seatsLabel => 'места';

  @override
  String get rateProvider => 'Оцените своего продавца';

  @override
  String get rateService => 'Оцените эту услугу';

  @override
  String get rateUs => 'Рейтинг Us';

  @override
  String get moderationSection => 'Умеренность контента';

  @override
  String get adminReviewsModeration => 'Отзывы об умеренности';

  @override
  String get merchantReviews => 'Отзывы о Merchant';

  @override
  String get serviceReviews => 'Отзывы об услугах';

  @override
  String get deleteReviewAction => 'Удалить обзор';

  @override
  String get confirmDeleteReview =>
      'Удалить этот обзор и его комментарий навсегда?';

  @override
  String get deleteMerchant => 'Удалить продавца';

  @override
  String get confirmDeleteMerchant =>
      'Удаление продавца навсегда удаляет все его продукты и отзывы. Продолжай?';

  @override
  String get demoShop => 'Демонстрационный магазин';

  @override
  String get markDemoShop => 'Марка как демо-магазин';

  @override
  String get unmarkDemoShop => 'Демонстрационный магазин Unmark';

  @override
  String get purgeDemoShop => 'Удалить демонстрационный магазин полностью';

  @override
  String get purgeDemoShopConfirm =>
      'Это навсегда удаляет магазин и все, что под ним: продукты, заказы, поездки, обзоры, выплаты и реестры. Это не может быть отменено. Введите название магазина ниже, чтобы подтвердить.';

  @override
  String get purgeDemoShopTypeName => 'Введите название магазина';

  @override
  String get demoShopPurged => 'Демо-магазин полностью убрали';

  @override
  String get demoShopPurgeFailed =>
      'Не удалось убрать демонстрационный магазин';

  @override
  String get demoShopMarked => 'Помечено как демо-магазин';

  @override
  String get demoShopUnmarked => 'Демонстрационная марка удалена';

  @override
  String get deleted => 'Удаленный успешно';

  @override
  String get deleteFailed => 'Удалить не удалось, попробовать еще раз';

  @override
  String get deleteSoftFailed =>
      'Не может быть удалено (ссылка на прошлые заказы); вместо этого элемент был скрыт.';

  @override
  String get checkForUpdate => 'Проверьте обновление';

  @override
  String get checkingForUpdate => 'Проверка обновлений...';

  @override
  String get youAreUpToDate => 'Вы находитесь в последней версии';

  @override
  String get updateAvailableNow => 'Доступна новая версия';

  @override
  String get serviceCategoryDoctor => 'Доктор Бронирование';

  @override
  String get serviceCategoryNurse => 'Сестринское дело';

  @override
  String get serviceCategoryTeacher => 'репетиторство';

  @override
  String get serviceCategoryBarber => 'Барбер';

  @override
  String get serviceCategoryPlumbing => 'сантехника';

  @override
  String get serviceCategoryElectrical => 'электрический';

  @override
  String get serviceCategoryCarpentry => 'Карпентри';

  @override
  String get serviceCategoryPainting => 'живопись';

  @override
  String get serviceCategoryCleaning => 'уборка';

  @override
  String get serviceCategoryAcMaintenance => 'AC техническое обслуживание';

  @override
  String get serviceCategoryPipeChange => 'Смена трубы';

  @override
  String get serviceCategoryPlastering => 'пластер';

  @override
  String get serviceCategoryCarpetCleaning => 'Уборка ковров';

  @override
  String get serviceCategoryDishRepair => 'Ремонт тарелок';

  @override
  String get serviceCategoryPestControl => 'Борьба с вредителями';

  @override
  String get serviceCategoryApplianceRepair => 'Ремонт бытовой техники';

  @override
  String get selectAll => 'Выберите все';

  @override
  String selectedCount(int count) {
    return 'Избранный $count';
  }

  @override
  String get adminManagementMode => 'Режим управления';

  @override
  String get inventory => 'инвентаризация';

  @override
  String get noInventoryItems => 'Описания пока нет';

  @override
  String get noInventoryItemsDescription =>
      'Добавьте продукты и установите их запасы, чтобы начать отслеживать запасы.';

  @override
  String get products => 'Товары';

  @override
  String get lowStock => 'Низкий запас';

  @override
  String get stockQuantity => 'Количество запасов';

  @override
  String get lowStockThreshold => 'Низкий уровень оповещения';

  @override
  String get availableLabel => 'доступный';

  @override
  String get noMerchantAccount => 'Нет аккаунта продавца';

  @override
  String get noMerchantAccountDescription =>
      'Эта учетная запись еще не связана с торговым магазином.';

  @override
  String get refresh => 'освежить';

  @override
  String get storefront => 'Магазин';

  @override
  String get storeIdentity => 'Идентификатор магазина';

  @override
  String get storeName => 'Название магазина';

  @override
  String get logoUrl => 'Логотип URL';

  @override
  String get deliveryPolicy => 'Политика доставки';

  @override
  String get storefrontAdminManaged =>
      'Плата за доставку, минимальный заказ, время доставки и категория магазина устанавливаются администратором.';

  @override
  String get deliveryTimeMinutes => 'Время доставки (минуты)';

  @override
  String get openAlerts => 'Открыть';

  @override
  String get markResolved => 'Решать';

  @override
  String get dismiss => 'Увольнение';

  @override
  String get auditLog => 'Журнал ревизии';

  @override
  String get noAuditEntries => 'Нет аудиторских записей';

  @override
  String get noAuditEntriesDescription =>
      'Административные действия появятся здесь.';

  @override
  String get searchAudit => 'Поисковые действия или ресурсы';

  @override
  String get assignToMe => 'Назначьте мне';

  @override
  String get complaintAssignedToYou => 'Жалоба теперь приписана вам.';

  @override
  String get bookings => 'бронирование';

  @override
  String get slaCompliance => 'SLA';

  @override
  String get deliveryRides => 'Поездки';

  @override
  String get deliveryDetails => 'Детали доставки';

  @override
  String get otpPrompt => 'Введите код подтверждения';

  @override
  String get arriveAtPickup => 'Прибытие в Пикап';

  @override
  String get startDelivery => 'Начать доставку';

  @override
  String get completeDelivery => 'Полная доставка';

  @override
  String get orderNotFound => 'Заказ не найден';

  @override
  String get items => 'Пункты';

  @override
  String get fare => 'Прощание';

  @override
  String expectedMinutes(Object minutes) {
    return '$minutes Минь';
  }

  @override
  String expectedKm(Object km) {
    return '$km км.';
  }

  @override
  String get selectServiceProvider => 'Выберите продавца';

  @override
  String get noProvidersDescription =>
      'Торговцев для этой категории не нашлось.';

  @override
  String get bookingDateTime => 'Дата и время бронирования';

  @override
  String get problemDescriptionHint => 'Подробно опишите проблему...';

  @override
  String get additionalNotes => 'Дополнительные примечания (факультативно)';

  @override
  String get submitSettlement => 'Отправить расчёт';

  @override
  String get instapay => 'InstaPay';

  @override
  String get settlementSubmitted => 'Расчёт отправлен';

  @override
  String get settlements => 'Расчёты';

  @override
  String get addPlatformReceivingAccount =>
      'Добавить аккаунт платформы для приёма';

  @override
  String get receivingAccountAdded => 'Добавлен аккаунт для приема';

  @override
  String get addReceivingWallet => 'Добавить приемный кошелек';

  @override
  String get receivingWalletAdded => 'Добавление кошелька';

  @override
  String get receivingAccounts => 'Аккаунты для приёма';

  @override
  String get globalFinancialAudit => 'Глобальный финансовый аудит';

  @override
  String get byRegion => 'по регионам';

  @override
  String get recentCollections => 'Последние коллекции';

  @override
  String get recentSettlements => 'Недавние расчёты';

  @override
  String get graceLimitUpdated => 'Обновленный лимит Grace';

  @override
  String get graceManagement => 'Управление Грейс';

  @override
  String get fetch => 'приносить';

  @override
  String get updateGraceLimit => 'Обновление Grace Limit';

  @override
  String get regionalCollections => 'Региональные коллекции';

  @override
  String get settlementApproved => 'Расчёт утверждён';

  @override
  String get settlementRejected => 'Расчёт отклонён';

  @override
  String get confirmApprove => 'одобрять';

  @override
  String get confirmReject => 'Отклонить';

  @override
  String get areYouSure => 'Ты уверен?';

  @override
  String get topupApproved => 'Верхний утвержденный';

  @override
  String get topupRejected => 'Пополнение отклонено';

  @override
  String get rejectReason => 'Причина отказа';

  @override
  String get reviewedByAdmin => 'Проверено admin';

  @override
  String topupConfirmBody(Object amount, Object symbol) {
    return 'Утвердить пополнение $amount $symbol? Он будет немедленно зачислен в кошелек участника.';
  }

  @override
  String get approveConfirmBody =>
      'Утвердить этот расчёт? Сумма будет выплачена.';

  @override
  String get rejectConfirmBody =>
      'Отклонить это соглашение? Это не может быть снято с этого экрана.';

  @override
  String get approveDeletionTitle => 'Утвердить удаление аккаунта?';

  @override
  String get approveDeletionBody =>
      'Это навсегда удаляет учетную запись участника и его данные. Его нельзя отменить.';

  @override
  String get rejectDeletionTitle => 'Отклонить этот запрос на удаление?';

  @override
  String get permanentActionWarning => 'Это действие является постоянным';

  @override
  String suspendDriverBody(Object name) {
    return 'Приостановить $name? Они перестанут получать предложения о доставке до тех пор, пока не будут активированы.';
  }

  @override
  String get operationFailed => 'Операция провалилась';

  @override
  String get nameInArabic => 'Имя на арабском языке';

  @override
  String get categoryName => 'Название категории';

  @override
  String get increase => 'Увеличение';

  @override
  String get decrease => 'уменьшать';

  @override
  String get showPassword => 'Покажи пароль';

  @override
  String get moveUp => 'Вставай.';

  @override
  String get openDetails => 'Открытые подробности';

  @override
  String get errorTimeout =>
      'Запрос занял слишком много времени. Пожалуйста, попробуйте еще раз.';

  @override
  String get errorUnauthenticated =>
      'Ваша сессия закончилась. Пожалуйста, подпишитесь еще раз.';

  @override
  String get errorForbidden => 'У вас нет на это разрешения.';

  @override
  String get unsupportedImageType =>
      'Этот тип файла не поддерживается. Выберите фотографию';

  @override
  String get imageTooLarge =>
      'Фотография слишком большая. Он должен быть 5 Мб или меньше.';

  @override
  String get errorNotFound => 'Этот пункт больше не доступен.';

  @override
  String get errorConflict =>
      'Что-то изменилось, когда вы работали. Освежьтесь и попробуйте еще раз.';

  @override
  String get errorServerIssue =>
      'Произошла ошибка сервера. Пожалуйста, попробуйте еще раз в ближайшее время.';

  @override
  String get adminDashboardOverview => 'Обзор Dashboard';

  @override
  String get adminDashboardOverviewSubtitle =>
      'Живая платформа с первого взгляда';

  @override
  String get adminLoadingLiveStats => 'Загрузка живой статистики...';

  @override
  String get adminTotalUsers => 'Всего пользователей';

  @override
  String get adminTotalMerchants => 'Всего продавцов';

  @override
  String get adminTotalOrders => 'Общие заказы';

  @override
  String get adminActiveDrivers => 'Активные водители';

  @override
  String get adminServiceBookings => 'Бронирование услуг';

  @override
  String get noSettlementsYet => 'Расчётов пока нет.';

  @override
  String get submitSettlementHint =>
      'Отправьте расчёт, чтобы переместить собранные средства.';

  @override
  String get lookupAccount => 'Поисковый аккаунт';

  @override
  String get noGraceAccount => 'Нет аккаунта';

  @override
  String get graceAccountHint =>
      'Введите действительный аккаунт UUID для управления его лимитом благодати.';

  @override
  String get currentGrace => 'Текущая Грейс';

  @override
  String get platformReceivingAccounts => 'Аккаунты платформы для приёма';

  @override
  String get methodType => 'Тип метода';

  @override
  String get displayNameLabel => 'Имя дисплея';

  @override
  String get accountNameLabel => 'Имя аккаунта';

  @override
  String get accountNumberLabel => 'Номер аккаунта';

  @override
  String get walletNumberLabel => 'Номер кошелька';

  @override
  String get instructionsLabel => 'Инструкции';

  @override
  String get regionIdLabel => 'Региональный ID (UUID)';

  @override
  String get addLabel => 'Добавить';

  @override
  String get rejectTopUpTitle => 'Отвергнуть верхнюю часть';

  @override
  String get rejectTopUpReasonHint => 'Причина (обязательно)';

  @override
  String get adminLabel => 'Администрировать';

  @override
  String get noTopUpRequestsScope =>
      'Запросов на пополнение в этой области нет.';

  @override
  String get settlementsGraceLimit => 'Новый льготный лимит';

  @override
  String get settlementsGraceLimitHint => '0, 1, 2, 3, 4, 5, 6, 10 ...';

  @override
  String get adminOwnerGlobalAudit => 'Владелец глобального аудита';

  @override
  String get chatPermissionsShort => 'Доступ к Chat';

  @override
  String get registerWithPhoneFast =>
      'Быстрая регистрация по телефону и WhatsApp';

  @override
  String get verifyViaWhatsApp => 'Проверить через WhatsApp';

  @override
  String get phoneChangeUnavailable =>
      'Ваш номер телефона связан с проверкой WhatsApp и не может быть изменен здесь.';

  @override
  String get phoneNotVerifiedHint =>
      'Сохраняется в качестве контактного номера (не используется для входа)';

  @override
  String get phoneAlreadyRegistered =>
      'Этот номер телефона уже зарегистрирован. Войдите или сбросьте пароль.';

  @override
  String get phoneIdentityMismatch =>
      'Проверенный номер не соответствует этой регистрации. Проверьте свой номер и проверьте его еще раз.';

  @override
  String get phoneSignupRequired =>
      'Используйте свой номер телефона и проверку WhatsApp или продолжайте работу с Google.';

  @override
  String get whatsappOtpTitle => 'Проверка аккаунта WhatsApp';

  @override
  String get whatsappOtpSubtitle =>
      'Откройте WhatsApp и отправьте сообщение о проверке с введенного вами номера. Мы подтвердим это автоматически.';

  @override
  String get sendCodeViaWhatsApp => 'Отправьте проверку через WhatsApp';

  @override
  String get openWhatsAppToVerify => 'Откройте WhatsApp для активации';

  @override
  String whatsappCodeSentBanner(String code) {
    return 'Код сообщения проверки: $code';
  }

  @override
  String get enterOtpCode => 'Введите 6-значный код проверки';

  @override
  String get verifyAndActivateAccount => 'Проверить и активировать аккаунт';

  @override
  String get resendWhatsAppCode => 'Отправить код';

  @override
  String get whatsappYourCodeLabel => 'Ваш код проверки';

  @override
  String get copyOtpCode => 'Код копирования';

  @override
  String get otpCodeCopied => 'Код копировался';

  @override
  String get whatsappWaitingAuto =>
      'В ожидании подтверждения WhatsApp. Этот экран обновляется автоматически, как только приходит ваше сообщение.';

  @override
  String otpExpiresIn(String time) {
    return 'Срок действия кода истекает в $time';
  }

  @override
  String get otpExpiredTitle => 'Срок действия кодекса истек.';

  @override
  String get otpExpiredBody =>
      'Коды длятся 10 минут. Получить свежий - это займет секунды.';

  @override
  String get requestNewOtpCode => 'Получить новый код';

  @override
  String otpNotConfirmedYet(String phone) {
    return 'Пока не подтверждено. Убедитесь, что вы отправили сообщение из своего WhatsApp ($phone), а затем дайте ему несколько секунд.';
  }

  @override
  String get wrongPhoneNumberHint =>
      'Неправильный номер? Закройте это и вернитесь к редактированию.';

  @override
  String resendOtpAvailableIn(String time) {
    return 'Доступно в $time';
  }

  @override
  String get retryRequest => 'Попробуйте еще раз.';

  @override
  String get iSentItCheckNow => 'Я послал его - проверьте сейчас';

  @override
  String get phoneOrEmailOrUsername => 'Номер телефона или имя пользователя';

  @override
  String get phoneOptionalEmailHint =>
      'Электронная почта (опционально - автогенерируется с телефона, если оставлена пустой)';

  @override
  String get whatsappVerifiedSuccess =>
      'Успешно проверяем номер телефона через WhatsApp!';

  @override
  String get invalidOtpCode =>
      'Недействительный или просроченный код проверки.';

  @override
  String get pickLocationOnMap => 'Выберите точное местоположение на карте';

  @override
  String get pickLocationOnMapCompact => 'Выберите место';

  @override
  String get exactLocationRequired =>
      'Выберите свое точное местоположение на карте, чтобы курьер мог найти вас.';

  @override
  String get pickOnMap => 'Выбрать на карте';

  @override
  String get smartGpsHighPrecision => 'Ультраточный Smart GPS';

  @override
  String get acquiringHighAccuracyGps =>
      'Привязка к высокоточному спутниковому сигналу';

  @override
  String get acquiringLocationCompact => 'Определяем место…';

  @override
  String gpsLockedWithinMeters(String meters) {
    return 'Высокоточный GPS заблокирован (±${meters}m)';
  }

  @override
  String gpsAccuracyCompact(String meters) {
    return 'Точность ±$meters м';
  }

  @override
  String get dragMapToRefineLocation =>
      'Переместите карту, чтобы разместить булавку у вашего точного порога';

  @override
  String get dragMapToRefineLocationCompact => 'Перетащите для выбора';

  @override
  String get confirmSelectedLocation => 'Подтвердить точное местоположение';

  @override
  String get selectedAddressLabel => 'Выбранное местоположение';

  @override
  String get useSmartGpsLocation => 'Определите мое местоположение точно';

  @override
  String get requireProviderDocumentsTitle =>
      'Требуйте документы торгового магазина';

  @override
  String get requireProviderDocumentsSubtitle =>
      'При отключении рестораны и продавцы могут зарегистрироваться и работать немедленно, не загружая документы магазина.';

  @override
  String get ownerExclusiveControlBadge => 'Владелец эксклюзивного органа';

  @override
  String get providerDocumentsDisabledNotice =>
      'Режим быстрого запуска активен: загрузка документов временно отменена владельцем платформы.';

  @override
  String get providerDocumentsOptionalBadge =>
      'Необязательно на начальном этапе запуска';

  @override
  String get navigateToPickup => 'Навигация для пикапа';

  @override
  String get navigateToCustomer => 'Навигация к клиенту';

  @override
  String get callCustomer => 'Позвоните клиенту';

  @override
  String get whatsappCustomer => 'WhatsApp клиент';

  @override
  String get callMerchant => 'Магазин звонков';

  @override
  String get whatsappMerchant => 'Магазин WhatsApp';

  @override
  String get liveDeliveryMapTitle => 'Live Route и карта клиентов';

  @override
  String get pickupPointLabel => 'Пункт выдачи (магазин)';

  @override
  String get dropoffPointLabel => 'Dropoff Point (Клиент)';

  @override
  String get orderItemsSummary => 'Заказать предметы';

  @override
  String get deliveryNotesLabel => 'Заметки о доставке';

  @override
  String estimatedMinutesValue(int minutes) {
    return '$minutes Минь';
  }

  @override
  String get confirmCancelDeliveryTitle => 'Отменить активную доставку?';

  @override
  String get confirmCancelDeliveryBody =>
      'Вы уверены, что хотите отменить это задание на доставку?';

  @override
  String get reportIncidentTitle => 'Сообщить о проблеме';

  @override
  String get reportIncidentBody =>
      'Заказ уже с водителем, поэтому его нельзя просто отменить. Сообщите о проблеме, и поддержка вмешается.';

  @override
  String get incidentKindBreakdown => 'Поломка транспортного средства';

  @override
  String get incidentKindAccident => 'Авария';

  @override
  String get incidentKindGoodsDamaged => 'Поврежденные товары';

  @override
  String get incidentKindCustomerUnreachable => 'Клиент недосягаем';

  @override
  String get incidentKindOther => 'Что-то еще';

  @override
  String get incidentNoteHint => 'Что случилось? (необязательно)';

  @override
  String get incidentReported =>
      'Отправлено сообщение. Поддержка возьмет это отсюда.';

  @override
  String get sendReport => 'Отправить доклад';

  @override
  String get radarSearchingForOrders =>
      'Сканирование близлежащих зон для входящих заказов.';

  @override
  String get onlineReadyForOrders => 'Вы онлайн и готовы к заказам';

  @override
  String get offlineTapToGoOnline =>
      'Вы находитесь в автономном режиме - Toggle для получения заказов';

  @override
  String get pickStoreLocationOnMap =>
      'Установите местоположение магазина на карте';

  @override
  String get useCurrentStoreGps => 'Используйте текущий GPS для магазина';

  @override
  String get storeCoordinatesSaved => 'Координаты карты магазина обновлены';

  @override
  String get copyHoursToAllDays => 'Применяется ко всем дням';

  @override
  String get uploadProductPhoto => 'Загрузить фото товара';

  @override
  String get productImagesTitle => 'Фотографии продуктов';

  @override
  String productImagesCount(String count, String max) {
    return '$count $max';
  }

  @override
  String get productImagesHint =>
      'Длинное нажатие и перетаскивание для переупорядочения. Первая фотография является основной.';

  @override
  String get productImagesLoadFailed =>
      'Мы не смогли загрузить фотографии этого продукта. Повторяйте перед редактированием.';

  @override
  String get productImagesAdd => 'Добавить фото';

  @override
  String get productImagesMainBadge => 'Главный';

  @override
  String get productImagesRemove => 'Удалить фото';

  @override
  String productImagesLimit(String max) {
    return 'Вы можете добавить в $max фотографии на продукт.';
  }

  @override
  String get productImagesFormats =>
      'JPG, PNG или WebP, до 5 МБ каждый. Фотографии автоматически изменяются, поэтому они быстро загружаются на старые телефоны.';

  @override
  String productGalleryPhotoLabel(String n, String total) {
    return 'Фото $n $total';
  }

  @override
  String get toggleProductAvailability => 'Доступность Toggle';

  @override
  String get startOrderDelivery => 'Выйти для доставки';

  @override
  String get orderCustomerPhone => 'Клиентский телефон';

  @override
  String get orderDeliveryAddress => 'Адрес доставки';

  @override
  String get orderSpecialNotes => 'Специальные инструкции';

  @override
  String get autoProvisionedStoreReady =>
      'Ваш профиль магазина активен и готов';

  @override
  String get dispatchDeliveryDriver => 'Диспетчер доставки';

  @override
  String get driverDispatchedSuccess => 'Доставка заказана водителем!';

  @override
  String get storeOpenStatus => 'Магазин открыт и получает заказы';

  @override
  String get storeClosedStatus => 'В настоящее время магазин закрыт';

  @override
  String get uploadStoreLogo => 'Загрузить логотип магазина';

  @override
  String get uploadStoreCover => 'Загрузить обложку';

  @override
  String get storeCategoryLabel => 'Магазин / Категория обслуживания';

  @override
  String get serviceBookingsTitle => 'Бронирование услуг';

  @override
  String get tableReservationsTitle => 'Бронирование столиков';

  @override
  String get markSeated => 'Марк пришвартован';

  @override
  String get markCompleted => 'Марк закончил';

  @override
  String guestsCount(int count) {
    return 'Гости $count';
  }

  @override
  String get primaryBranchBadge => 'первичный';

  @override
  String get branchDeleted => 'Отделение удалено';

  @override
  String get merchantReplyLabel => 'Хранить ответ';

  @override
  String get writeReplyHint => 'Напишите свой ответ клиенту...';

  @override
  String get receivingAccountTitle =>
      'Платформа для получения учетной записи (Transfer To)';

  @override
  String get copyAccountNumber => 'Копии/номер кошелька';

  @override
  String get viewDocumentTooltip => 'Предварительный документ';

  @override
  String get switchWorkspace => 'Сервис коммутации / Workspace';

  @override
  String get activeWorkspaceLabel => 'Активная бизнес-линия';

  @override
  String get requestAdditionalService => 'Добавить еще один бизнес / услуга';

  @override
  String get additionalServiceHint =>
      'Подать заявку на управление дополнительной линией обслуживания под одной учетной записью (требует одобрения администратора).';

  @override
  String get serviceDisplayName => 'Бизнес / Сервисное имя';

  @override
  String get serviceRequestSubmitted =>
      'Запрос отправлен! В ожидании одобрения администратора.';

  @override
  String get ownerAllModesUnlocked =>
      'Доступ для владельцев: все сервисные вертикали разблокированы';

  @override
  String get multiServiceRequestsTitle => 'Запросы на расширение мультисервиса';

  @override
  String get noMultiServiceRequests =>
      'Отсутствуют ожидающие многосервисные запросы';

  @override
  String minutesAgoShort(int minutes) {
    return '$minutes мин';
  }

  @override
  String hoursAgoShort(int hours) {
    return '$hours ч';
  }

  @override
  String daysAgoShort(int days) {
    return '$days дн.';
  }

  @override
  String get openMenuTooltip => 'Меню';

  @override
  String get notificationsTooltip => 'Уведомления';

  @override
  String get tapToAnswer => 'Нажмите, чтобы ответить';

  @override
  String get pushChannelName => 'Уведомления Delwaqty';

  @override
  String get pushChannelDescription =>
      'Заказы, поездки, сообщения и важные обновления';

  @override
  String get notifNewSupportMessageTitle => 'Новое сообщение поддержки';

  @override
  String get notifNewSupportMessageBody =>
      'У вас есть новый ответ в чате поддержки';

  @override
  String get notifNewCustomerMessageTitle => 'Новое сообщение клиента';

  @override
  String get notifNewCustomerMessageBody => 'Клиент ответил в чате поддержки';

  @override
  String get notifSupportEscalatedTitle => 'Чат поддержки обострился';

  @override
  String get notifSupportEscalatedBody =>
      'Ваш чат был переведен на следующий уровень поддержки.';

  @override
  String get notifEmergencySupportTitle => 'Запрос на экстренную поддержку';

  @override
  String get notifEmergencySupportBody => 'Немедленная помощь необходима.';

  @override
  String get notifNewComplaintTitle => 'Новая жалоба';

  @override
  String get notifNewComplaintBody => 'Новая жалоба требует пересмотра';

  @override
  String get notifComplaintUpdateTitle => 'Обновление жалоб';

  @override
  String get notifComplaintUpdateBody => 'Ваш статус жалобы был обновлен';

  @override
  String get notifVerificationApprovedTitle => 'Проверенный аккаунт';

  @override
  String get notifVerificationApprovedBody =>
      'Проверка вашей учетной записи была одобрена.';

  @override
  String get notifVerificationRejectedTitle => 'Обновление проверки';

  @override
  String get notifVerificationRejectedBody =>
      'Ваша проверка требует внимания. Пожалуйста, проверьте детали.';

  @override
  String get notifTopupApprovedTitle => 'Топ-ап утвержден';

  @override
  String get notifTopupApprovedBody =>
      'Ваш запрос на пополнение кошелька был одобрен и зачислен.';

  @override
  String get notifWalletCreditedTitle => 'Кошелек кредитуется';

  @override
  String get notifWalletCreditedBody =>
      'Баланс вашего кошелька был обновлен администрацией.';

  @override
  String get notifServiceApprovedTitle => 'Линия обслуживания утверждена';

  @override
  String get notifServiceApprovedBody =>
      'Ваша дополнительная линия обслуживания утверждена.';

  @override
  String get notifServiceRejectedTitle => 'Обновление линии обслуживания';

  @override
  String get notifServiceRejectedBody =>
      'Ваш запрос на дополнительную линию обслуживания был рассмотрен.';

  @override
  String get clearCartTitle => 'Чистая тележка?';

  @override
  String get clearCartConfirm =>
      'Вы уверены, что хотите удалить все предметы из вашей корзины?';

  @override
  String confirmTopUpMessage(String amount, String currency) {
    return 'Заполните свой кошелек $amount $currency?';
  }

  @override
  String confirmWithdrawAmount(String amount, String currency) {
    return 'Вывод $amount $currency?';
  }

  @override
  String get confirmBookingMessage => 'Подтвердить бронирование этой услуги?';

  @override
  String get addressRequired => 'Пожалуйста, введите адрес доставки';

  @override
  String get orderCancelled => 'Распоряжение отменено';

  @override
  String get rateDriver => 'Рулевой водитель';

  @override
  String get deliveryDriver => 'Водитель доставки';

  @override
  String get serviceProvider => 'продавец';

  @override
  String get lowPriority => 'низкий';

  @override
  String get mediumPriority => 'средний';

  @override
  String get highPriority => 'высокий';

  @override
  String get promotion => 'Поощрение';

  @override
  String get draft => 'Проект проекта';

  @override
  String get searchHintRestaurants => 'Поиск ресторанов или блюд...';

  @override
  String get searchHintMarket => 'Поиск продуктов или товаров...';

  @override
  String get searchHintServices => 'Поисковые услуги или ремонт...';

  @override
  String get searchHintDelivery => 'Поиск еды или быстрая доставка...';

  @override
  String get orderNowFast => 'Мгновенный пикап и доставка в любом месте';

  @override
  String get adminBannersTitle => 'Баннеры и реклама';

  @override
  String get createBanner => 'Создать баннерную рекламу';

  @override
  String get targetScope => 'Целевая аудитория';

  @override
  String get allEgypt => 'Весь Египет';

  @override
  String get specificGovernorate => 'Конкретная губернаторская';

  @override
  String get bannerTitleAr => 'Название (арабский)';

  @override
  String get bannerTitleEn => 'Название (английский)';

  @override
  String get bannerSubtitleAr => 'Подзаголовок (арабский)';

  @override
  String get bannerSubtitleEn => 'Подзаголовок (английский)';

  @override
  String get selectBannerImage => 'Выберите Баннерное изображение';

  @override
  String get submitForApproval => 'Представление для утверждения';

  @override
  String get publishNow => 'Опубликовать сейчас';

  @override
  String get pauseBanner => 'Пауза';

  @override
  String get resumeBanner => 'Резюме';

  @override
  String get bannerSubmitted =>
      'Баннер, представленный для утверждения администратором';

  @override
  String get bannerPublished => 'Баннер успешно издан';

  @override
  String get scheduleBanner => 'Расписание (необязательно)';

  @override
  String get editBanner => 'Редактировать баннер';

  @override
  String get deleteBanner => 'Удалить баннер';

  @override
  String get bannerUpdated => 'Баннер успешно обновился';

  @override
  String get bannerDeleted => 'Баннер успешно удален';

  @override
  String get manageRegions => 'Регионы и границы';

  @override
  String get addSubRegion => 'Добавить Город / Деревня / Местность';

  @override
  String get regionCoordinates => 'Координаты местонахождения';

  @override
  String get boundaryRadiusKm => 'Граница Радиус (км)';

  @override
  String get pickFromMap => 'Выбрать на карте';

  @override
  String get topUpRequestSubmitted =>
      'Запрос сверху отправлен. Ваш кошелек будет зачислен после проверки.';

  @override
  String get adjustWallet => 'Скорректировать кошелек';

  @override
  String adjustWalletSuccess(String balance) {
    return 'Кошелек скорректирован. Новый баланс: $balance';
  }

  @override
  String adjustWalletFailed(String code) {
    return 'Коррекция кошелька не удалась: $code';
  }

  @override
  String get noteRequired => 'Для корректировок требуется примечание';

  @override
  String get signedAmountHint =>
      'Используйте отрицательную сумму для списания (например, -750)';

  @override
  String get reviewDriverDocuments => 'Документы водителя';

  @override
  String get driverDocumentsReviewedIdOnly =>
      'Я проверил национальное удостоверение личности';

  @override
  String get driverDocumentsReviewedAll =>
      'Я проверил национальное удостоверение личности, водительские права и регистрацию транспортного средства.';

  @override
  String get driverRequiredDocuments =>
      'Загрузите свой национальный идентификатор перед отправкой. Водительские права и регистрация транспортного средства являются факультативными.';

  @override
  String get driverActiveVehicleRequired =>
      'Добавьте активный автомобиль перед подачей заявки.';

  @override
  String get identityDocumentSubtitle =>
      'Национальная идентификационная карточка';

  @override
  String get documentRequiredLabel => 'Требуемый';

  @override
  String get documentOptionalLabel => 'необязательный';

  @override
  String get documentOptionalHint => 'Не требуется активировать свой аккаунт';

  @override
  String get documentRequiredHint =>
      'Требуется активировать свою учетную запись';

  @override
  String get documentUploadedShort => 'Загруженный';

  @override
  String get documentNotUploadedLabel => 'Не загружается';

  @override
  String get documentsCompleteTitle => 'Готовы к активации';

  @override
  String get onboardingMissingRequiredDocument =>
      'Необходимый документ до сих пор отсутствует. Загрузите его, чтобы продолжить.';

  @override
  String get onboardingDocumentsRuleUnconfirmed =>
      'Мы не смогли подтвердить, какие документы необходимы. Мы подтвердим, когда вы подадите заявку.';

  @override
  String get nationalIdRejectedSentence =>
      'Ваше национальное удостоверение было отклонено. Загрузите новую фотографию, и мы еще раз ее рассмотрим.';

  @override
  String get documentsCompleteBody =>
      'Требуется ваш национальный паспорт. Водительские права и регистрация транспортного средства являются необязательными, как и любой другой документ на этом экране.';

  @override
  String get nationalIdUploadedShort => 'Загружено национальное удостоверение.';

  @override
  String get onboardingDocumentsLead =>
      'Ваше национальное удостоверение личности является единственным требуемым документом.';

  @override
  String get onboardingDocumentsLeadAll =>
      'Ваши национальные удостоверения личности, водительские права и регистрация транспортного средства необходимы.';

  @override
  String get onboardingNoOtherDocuments =>
      'Никакой другой документ не будет запрашиваться.';

  @override
  String get driverDocumentsMissingForReview =>
      'У этого курьера нет требуемого документа.';

  @override
  String get pickupHandoffCode => 'Код раздачи пикапа';

  @override
  String get recipientHandoffCode => 'Код передачи получателя';

  @override
  String get pickupHandoffHint =>
      'Отдайте этот код водителю только при передаче предметов.';

  @override
  String get recipientHandoffHint =>
      'Отдайте этот код водителю только после получения предметов. Для другого получателя поделитесь им, а не водителем.';

  @override
  String get showHandoffCode => 'Показать код передачи';

  @override
  String get askRecipientHandoff =>
      'Попросите получателя их код после передачи предметов.';

  @override
  String get askPickupHandoff =>
      'Спросите продавца или отправителя об их коде при сборе товаров.';

  @override
  String get adminUsersPageSubtitle =>
      'Каждая зарегистрированная учетная запись на платформе';

  @override
  String get adminUsersSearchHint =>
      'Поиск по имени, электронной почте или телефону...';

  @override
  String get adminUsersListForbidden =>
      'У вас нет разрешения перечислять пользователей.';

  @override
  String get adminUsersInvalidRole => 'Неизвестный фильтр ролей.';

  @override
  String get joinedDate => 'Присоединился';

  @override
  String get posCashier => 'Касса (POS)';

  @override
  String get posCompleteSale => 'Полная продажа';

  @override
  String get posSaleComplete => 'Продажа завершена';

  @override
  String get posSaleTotal => 'Заряженная сумма';

  @override
  String get posCustomerNameOptional => 'Имя клиента (факультативно)';

  @override
  String get posTapToAdd => 'Нажмите на продукт, чтобы добавить его';

  @override
  String get posVodafoneCash => 'Vodafone наличные';

  @override
  String get posSaleFailed => 'Продажа провалилась';

  @override
  String get posNoProducts => 'Продаваемой продукции пока нет';

  @override
  String get each => 'каждый';

  @override
  String get mapUnavailableOnWeb =>
      'Предварительный просмотр карты недоступен в браузере. Найдите свой адрес выше или используйте Detect My Location.';

  @override
  String get mapUnavailableOnWebRide =>
      'Предварительный просмотр карты не доступен в браузере. Используйте кнопки навигации ниже.';

  @override
  String get webMapSearchHint =>
      'Ищите свой адрес или нажмите «Обнаружить мое местоположение»';

  @override
  String get locationConfirmFailed =>
      'Не смог подтвердить местоположение. Проверьте свою связь и попробуйте еще раз.';

  @override
  String get earningsEmptyTitle => 'Доходов пока нет';

  @override
  String get earningsEmptyBody =>
      'Зайдите в Интернет и примите свою первую доставку, чтобы начать зарабатывать. Ваш баланс, бонусы и выплаты будут отображаться здесь.';

  @override
  String checkoutOutOfStock(String product) {
    return '$product вышел из строя';
  }

  @override
  String checkoutProductUnavailable(String product) {
    return '$product больше не доступен';
  }

  @override
  String get checkoutMerchantUnavailable => 'Этот магазин сейчас недоступен';

  @override
  String get checkoutEmptyCartError => 'Ваша тележка пуста';

  @override
  String checkoutBelowMinOrder(String amount) {
    return 'Этот магазин требует минимального заказа $amount.';
  }

  @override
  String get checkoutCouponInvalid =>
      'Этот купон не может быть использован для этого заказа.';

  @override
  String get checkoutWalletNotAvailable =>
      'Оплата кошелька пока не доступна. Пожалуйста, оплатите наличными при доставке.';

  @override
  String get checkoutCardNotAvailable =>
      'Оплата картой не доступна. Пожалуйста, оплатите наличными при доставке.';

  @override
  String get checkoutMissingDeliveryLocation =>
      'Пожалуйста, выберите место доставки на карте';

  @override
  String get checkoutDeliveryOutOfZone =>
      'Этот магазин не доставляет по этому адресу. Пожалуйста, выберите более близкий адрес доставки';

  @override
  String get checkoutAccountSuspended =>
      'Ваш аккаунт не может размещать заказы прямо сейчас.';

  @override
  String get checkoutRecipientPhoneRequired =>
      'Добавьте номер телефона, который может позвонить курьер, а затем попробуйте еще раз.';

  @override
  String get checkoutRecipientNameRequired =>
      'Добавьте имя человека, получающего заказ, а затем попробуйте еще раз.';

  @override
  String get checkoutItemOutOfStock => 'Этот товар отсутствует в наличии';

  @override
  String checkoutRequiredModifier(Object group) {
    return 'Пожалуйста, выберите вариант для: $group';
  }

  @override
  String checkoutModifierMaxExceeded(Object group) {
    return 'Слишком много вариантов: $group';
  }

  @override
  String get checkoutCommissionRateMissing =>
      'Комиссионная ставка для этого заказа еще не установлена, поэтому он не может быть завершен. Пожалуйста, попробуйте еще раз позже.';

  @override
  String get checkoutIdempotencyMismatch =>
      'Ваш заказ изменился во время его размещения. Пожалуйста, проверьте свою корзину и попробуйте еще раз.';

  @override
  String acceptRideWithFare(Object fare) {
    return 'Принять поездку · $fare';
  }

  @override
  String get decline => 'снижение';

  @override
  String get offerTimedOut =>
      'Запрос отложен. Он будет предложен другому водителю.';

  @override
  String get wentOfflineLocation =>
      'Обновления местоположения прекратились, поэтому вы были отключены. Вернитесь в интернет, когда вернетесь.';

  @override
  String get deliveryCompletedSuccess => 'Доставка завершена.';

  @override
  String deliveryCompletedEarnings(Object amount) {
    return 'Доставка завершена. Ты заработал $amount.';
  }

  @override
  String get pickupLabel => 'Пикап';

  @override
  String get dropoffLabel => 'Дропофф';

  @override
  String get secondsUnit => 'секунда';

  @override
  String get offerAddressAfterAccept => 'Адрес, указанный после принятия';

  @override
  String kmAway(Object km) {
    return '$km км.';
  }

  @override
  String minutesAway(Object minutes) {
    return '$minutes Минь';
  }

  @override
  String sinceMinutesAgo(Object minutes) {
    return '$minutes мин. назад';
  }

  @override
  String sinceHoursAgo(Object hours) {
    return '$hours ч. назад';
  }

  @override
  String get posCharge => 'Зарядка';

  @override
  String get authBrandingMerchant =>
      'Управляйте своим магазином с одного места';

  @override
  String get authBrandingDriver =>
      'Работайте в свое время, зарабатывайте ежедневно';

  @override
  String get authBrandingAdmin => 'Панель управления Delwaqty';

  @override
  String stepXOfY(Object current, Object total) {
    return 'Шаг $current $total';
  }

  @override
  String get errorRetryCta => 'Попробуйте еще раз.';

  @override
  String get noDriversYetAutoRetry =>
      'Водителей пока нет. Мы продолжаем перезаписываться автоматически; нажмите на отправку для повторного использования сейчас.';

  @override
  String get posModifierRequired => 'Требуемый';

  @override
  String get posModifierConfirm => 'Добавить в корзину';

  @override
  String get posErrModifierRequired =>
      'Необходимый вариант отсутствует для одного из пунктов.';

  @override
  String get posErrModifierMax =>
      'Слишком много вариантов, выбранных для одного из пунктов.';

  @override
  String get posErrModifierInvalid =>
      'Один из выбранных вариантов недействителен';

  @override
  String get posErrStock => 'Не хватает запаса для одного из предметов';

  @override
  String get posErrRecordsIncomplete =>
      'Записи партии для этого продукта не соответствуют его запасу. Подсчитайте продукт и установите количество, чтобы вы могли его продать.';

  @override
  String get posErrUnavailable => 'Один из предметов больше не доступен';

  @override
  String get posErrInvalidQty =>
      'Недействительное количество для одного из предметов';

  @override
  String get posErrMerchantSuspended =>
      'Магазин приостанавливается — продажи прекращаются. Контактная поддержка.';

  @override
  String get posErrMerchantAccountSuspended =>
      'Аккаунт владельца магазина приостанавливается — продажа прекращается. Контактная поддержка.';

  @override
  String get posErrLicenseRequired =>
      'Подписка кассира отсутствует или истекла — продлевайте ее, чтобы продолжать продавать.';

  @override
  String get posCashReceived => 'Полученная сумма (денежные средства)';

  @override
  String get posChangeDue => 'Перемены должны быть';

  @override
  String get posTenderedShort => 'Полученная сумма меньше общей';

  @override
  String get posErrTenderedShort =>
      'Полученная сумма меньше, чем сумма продажи';

  @override
  String get posTransferRef => 'Передача ссылки';

  @override
  String get posErrTransferRef =>
      'Введите ссылку на передачу (6-64 символа), чтобы можно было сопоставить передачу.';

  @override
  String get posScanBarcode => 'Сканировать штрих-код';

  @override
  String get posSearchHint => 'Поисковое имя или штрих-код';

  @override
  String get posScanAdded => 'Добавлено в корзину';

  @override
  String get posQuickAddTitle => 'Новый продукт для этого штрих-кода';

  @override
  String get posQuickAddCreate => 'Создавать и добавлять';

  @override
  String get barcodeFieldLabel => 'Штрих-код';

  @override
  String get barcodeFieldHint => 'Идентификатор продукта';

  @override
  String get barcodeUniqueHint => 'Один штрих-код на продукт в этом магазине';

  @override
  String get merchantPriceHelper =>
      'Это цена, которую платит клиент. Платформенная комиссия вычитается из нее после доставки заказа, поэтому вы получаете цену минус комиссия.';

  @override
  String merchantPriceHelperLive(String rate, String net) {
    return 'Это цена, которую платит клиент. Комиссия $rate%, вычитается после доставки: за цену 100 вы получаете $net.';
  }

  @override
  String get merchantOrderGoods => 'Товары';

  @override
  String merchantOrderCommission(String rate) {
    return 'Комиссия ($rate%)';
  }

  @override
  String get merchantOrderNet => 'Вы получаете';

  @override
  String get merchantDeliveryFeeHelper =>
      'Плата за доставку добавляется в счет клиента.';

  @override
  String get deliveryFeeFixedPlatformHelper =>
      'Плата за доставку оценивается платформой для этого магазина. Измените его в настройках цены доставки.';

  @override
  String get adminPricingModeTitle => 'Режим оплаты доставки';

  @override
  String adminPricingModeCurrent(String mode) {
    return 'Текущий режим: $mode';
  }

  @override
  String get adminPricingModeManual => 'Ручной';

  @override
  String get adminPricingModeAuto => 'Автоматическое (дорожное расстояние)';

  @override
  String get adminPricingModeManualHint =>
      'Плата исходит из правил ниже, или плата по умолчанию, когда правило не совпадает.';

  @override
  String get adminPricingModeAutoHint =>
      'Плата рассчитывается от расстояния до дороги с автоматической ставкой ниже.';

  @override
  String get adminPricingDefaultPrice => 'Плата за доставку по умолчанию (EGP)';

  @override
  String get adminPricingConfirmModeTitle => 'Изменить режим оплаты доставки?';

  @override
  String get adminPricingConfirmModeManual =>
      'Новые заказы будут использовать ручные правила и плату по умолчанию.';

  @override
  String get adminPricingConfirmModeAuto =>
      'Новые заказы будут оцениваться с расстояния до дороги.';

  @override
  String get adminPricingActiveSection => 'Активный сейчас';

  @override
  String get adminPricingRulesTitle => 'Ручные правила ценообразования';

  @override
  String get adminPricingPrecedence =>
      'Приоритет: конкретный магазин > место / деревня / город / центр > мухафаза > плата за дефолт. Минимальная плата всегда составляет 15 EGP.';

  @override
  String get adminPricingScopeShop => 'Конкретный магазин';

  @override
  String get adminPricingScopeRegion => 'регион';

  @override
  String get adminPricingSearchShopHint => 'Поиск магазинов по названию';

  @override
  String get adminPricingSearchRegionHint => 'Поиск регионов по названию';

  @override
  String get adminPricingSearchEmpty => 'Нет результатов';

  @override
  String get adminPricingRuleAmount => 'Стоимость доставки (EGP)';

  @override
  String get adminPricingAddRule => 'Добавить правило';

  @override
  String get adminPricingNoRules =>
      'Никаких ручных правил пока нет. Плата по умолчанию применяется к каждому заказу.';

  @override
  String get adminPricingRuleInactive => 'неактивный';

  @override
  String adminPricingAmountEgp(String amount) {
    return '$amount EGP';
  }

  @override
  String get adminPricingDeleteRuleTitle => 'Исключить это правило?';

  @override
  String adminPricingDeleteRuleBody(String name) {
    return 'Заказы на $name будут возвращаться к следующему правилу в приоритете или плате по умолчанию.';
  }

  @override
  String get adminPricingRuleSaved => 'Правило сохранено';

  @override
  String get adminPricingRuleDeleted => 'Правило удалено';

  @override
  String get adminPricingSelectTarget => 'Сначала выберите магазин или регион.';

  @override
  String get adminPricingAmountInvalid => 'Введите плату от 15 до 500 EGP';

  @override
  String get adminPricingAutoTitle => 'Автоматические цены';

  @override
  String get adminPricingAutoFormula =>
      'Плата = max (15, базовая плата + за км x расстояние до дороги в км)';

  @override
  String get adminPricingExampleDistance => 'Пример расстояния (км)';

  @override
  String adminPricingPreviewFare(String km, String fare) {
    return 'Проезд по $km км: $fare EGP';
  }

  @override
  String get adminPricingAutoInvalid =>
      'Введите действительные цифры. Базовая плата до 500, за км до 50.';

  @override
  String deliveryFeeFrom(String amount) {
    return 'Из $amount';
  }

  @override
  String get deliveryFeeCalculating => 'Расчет платы за доставку...';

  @override
  String get deliveryFeeUnavailable => 'Не смог рассчитать плату за доставку';

  @override
  String get deliveryFeePickLocation =>
      'Выберите место доставки, чтобы увидеть плату';

  @override
  String get deliveryFeeUpdatedReviewTotal =>
      'Стоимость доставки изменилась. Пожалуйста, просмотрите новую сумму, а затем разместите свой заказ.';

  @override
  String get merchantMinOrderHelper =>
      'Самая низкая стоимость заказа, которую принимает магазин.';

  @override
  String get merchantDeliveryTimeHelper =>
      'Ожидаемое время доставки в считанные минуты, показанные заказчику.';

  @override
  String get merchantDeliveryPolicyNote =>
      'Эти значения устанавливает команда Delwaqty. Контактная поддержка для их изменения.';

  @override
  String get barcodeScanToFill => 'Сканировать, чтобы заполнить';

  @override
  String get barcodeDuplicateError =>
      'Другой продукт в этом магазине уже использует этот штрих-код.';

  @override
  String get scannerTitle => 'Сканировать штрих-код';

  @override
  String get scannerTorch => 'Фонарик';

  @override
  String get scannerEnterManually => 'Введите штрих-код вручную';

  @override
  String get scannerManualHint => 'Штрих-код номер';

  @override
  String get scannerAimHint => 'Наведите камеру на штрих-код продукта';

  @override
  String get scannerPermissionNeeded =>
      'Доступ к камере необходим для сканирования штрих-кодов. Вы все еще можете ввести штрих-код вручную.';

  @override
  String get scannerGrantPermission => 'Разрешить камеру';

  @override
  String get scannerOpenSettings => 'Открытые настройки';

  @override
  String get productModifierRequiredError =>
      'Пожалуйста, сначала выберите необходимые опции';

  @override
  String get modifiersManage => 'Модификаторы';

  @override
  String get modifierAddGroup => 'Добавить группу';

  @override
  String get modifierAddOption => 'Добавить опцию';

  @override
  String get modifierGroupTitle => 'Группа модификаторов';

  @override
  String get modifierOptionTitle => 'Вариант модификатора';

  @override
  String get modifierNameEn => 'Имя (английский)';

  @override
  String get modifierNameAr => 'Имя (арабское)';

  @override
  String get modifierPriceAdjustment => 'Изменение цен';

  @override
  String get modifierMaxSelections => 'Макс выбор (0 = неограниченно)';

  @override
  String get modifierMaxInvalid => 'Введите целое число, 0 или более';

  @override
  String get modifierEmptyGroups => 'Пока нет модификационных групп.';

  @override
  String get accountSuspendedBody =>
      'Ваш доступ администратора был приостановлен. Свяжитесь с владельцем платформы, если вы считаете, что это ошибка.';

  @override
  String get appInvitationsTitle => 'Приглашения для загрузки App';

  @override
  String get appInvitationsSubtitle =>
      'У вашей утвержденной роли есть собственное приложение. Загрузите его здесь и войдите с той же учетной записью.';

  @override
  String get appInvitationsEmpty =>
      'Для этой учетной записи нет активных приглашений приложений. Одобренные роли появляются здесь после активации.';

  @override
  String get appInvitationsLoadFailed =>
      'Вы не можете проверить свои приглашения. Попробуй еще раз.';

  @override
  String get appInvitationUnavailable =>
      'Это приглашение больше не является активным. Контактная поддержка, если вам нужна помощь.';

  @override
  String get appInvitationProvider => 'Продавец Delwaqty';

  @override
  String get appInvitationDriver => 'Delwaqty Доставка';

  @override
  String get appInvitationAdmin => 'Администратор Delwaqty';

  @override
  String get appInvitationApproved => 'Утвержденный и активный';

  @override
  String get appInvitationDownload => 'Скачать приложение';

  @override
  String get appInvitationDownloading => 'Загрузить безопасно...';

  @override
  String get appInvitationInstallReady =>
      'Проверенная загрузка готова. Следите за быстрой установкой.';

  @override
  String get appInvitationInstall => 'Установить';

  @override
  String get appInvitationOpen => 'Открыть';

  @override
  String get appInvitationUpdate => 'Обновление';

  @override
  String get appInvitationUpToDate => 'Устанавливается и обновляется';

  @override
  String get appInvitationDownloadFailed =>
      'Загрузка не могла начаться. Проверьте свое соединение и разрешение на установку, а затем повторите попытку.';

  @override
  String get appInvitationsFooter =>
      'Загрузка приложения не дает роли. Доступ следует за утверждением вашей текущей учетной записи. Может потребоваться разрешение на установку Android.';

  @override
  String get adminProviderPricing => 'Торговые цены';

  @override
  String get adminProviderPricingDesc =>
      'Установите почасовые и фиксированные ставки для продавцов домашних услуг и дефолты категорий';

  @override
  String get providerPricingTabProviders => 'Продавцы';

  @override
  String get providerPricingTabCategories => 'Категория дефолтов';

  @override
  String get providerPricingSearchHint => 'Поиск по имени или городу';

  @override
  String get providerPricingAllCategories => 'Все категории';

  @override
  String get providerPricingHourly => 'Почасовая ставка';

  @override
  String get providerPricingFixedMin => 'Фиксированная цена от';

  @override
  String get providerPricingFixedMax => 'Фиксированная цена на';

  @override
  String get providerPricingNote => 'Примечание (факультативно)';

  @override
  String get providerPricingCustom => 'обычай';

  @override
  String get providerPricingCategoryDefault => 'Категория дефолта';

  @override
  String get providerPricingPlatformDefault => 'Платформа по умолчанию';

  @override
  String get providerPricingNoFixed => 'Нет фиксированной цены';

  @override
  String get providerPricingEditTitle => 'Редактировать цены';

  @override
  String get providerPricingSaved => 'Обновленные цены';

  @override
  String get providerPricingFailed => 'Не удалось обновить цены';

  @override
  String get providerPricingEmpty => 'Никаких продавцов в вашей сфере';

  @override
  String get providerPricingReadOnlyHint =>
      'Категория дефолтов может быть изменена только владельцем или администратором страны.';

  @override
  String get providerPricingLeaveEmpty =>
      'Оставьте пустой, чтобы использовать по умолчанию';

  @override
  String get providerMyPricing => 'Мои цены';

  @override
  String get providerMyPricingAdminNote =>
      'Цены устанавливаются администрацией. Контактная поддержка для запроса изменений.';

  @override
  String get providerMyPricingEmpty => 'Профили услуг пока отсутствуют';

  @override
  String get closesNextDay => 'Закрыт на следующий день';

  @override
  String get open24Hours => 'Открыт 24 часа';

  @override
  String get cashToCollectTitle => 'Денежные средства для сбора';

  @override
  String cashToCollectBody(String amount) {
    return 'Доставили. Соберите $amount у клиента, затем подтвердите.';
  }

  @override
  String get collectCashCta => 'Собранные наличные';

  @override
  String get cashCollectedTitle => 'Собранные наличные';

  @override
  String cashCollectedBody(String amount) {
    return 'Собрано $amount. Отображается в вашем расчёте.';
  }

  @override
  String get rateDriverAfterCollection =>
      'Вы можете оценить водителя, как только деньги будут собраны.';

  @override
  String get cashCollectionStateError =>
      'Не удалось загрузить состояние сборки. Проверьте соединение и повторите.';

  @override
  String get driverReviewHint =>
      'Напишите свой отзыв о капитане (факультативно)';

  @override
  String get providerPricingInvalidInput =>
      'Введите действительный номер в пределах разрешенного диапазона';

  @override
  String providerPricingShowingOf(int shown, int total) {
    return 'Показать $shown $total';
  }

  @override
  String get providerPricingLoadMore => 'Загрузить больше';

  @override
  String get otaTitle => 'Доступно новое обновление';

  @override
  String get otaIntro => 'Новые улучшения готовы к установке.';

  @override
  String get otaIntroHint =>
      'Обновление будет загружено и установлено без переустановки приложения.';

  @override
  String get otaDownloading => 'Скачать...';

  @override
  String get otaReadyTitle => 'Обновление готово к установке';

  @override
  String get otaReadyBody =>
      'Обновление было загружено. Нажмите Установка, чтобы закончить.';

  @override
  String get otaPermissionBody =>
      'Позвольте Delwaqty установить обновления на экран настроек, а затем вернуться. Установка будет продолжаться сама по себе, и загрузка будет сохранена.';

  @override
  String get otaDownloadFailed =>
      'Не удалось загрузить обновление. Проверьте свою связь и попробуйте еще раз.';

  @override
  String get otaInstallFailed =>
      'Не удалось запустить установку. Нажмите Установить, чтобы попробовать еще раз.';

  @override
  String get otaChecksumFailed =>
      'Загруженное обновление не может быть проверено. Нажмите Обновление сейчас, чтобы загрузить его снова.';

  @override
  String get otaLater => 'Позже';

  @override
  String get otaUpdateNow => 'Обновление сейчас';

  @override
  String get otaInstall => 'Установить';

  @override
  String get otaRetry => 'Попробуйте еще раз.';

  @override
  String get minVersionTitle => 'Пожалуйста, обновите приложение';

  @override
  String get minVersionBody =>
      'Эта версия слишком стара, чтобы продолжать работать. Обновление продолжается.';

  @override
  String get minVersionNoBuild =>
      'Новая версия пока не готова. Попробуй еще раз через минуту.';

  @override
  String get whatsappLaunchUnavailable =>
      'WhatsApp не может открыться Скопируйте код и отправьте его вручную.';

  @override
  String get whatsappOtpRateLimited =>
      'Слишком много запросов. Пожалуйста, попробуйте еще раз позже.';

  @override
  String get whatsappNotConfigured =>
      'Проверка WhatsApp пока не доступна. Вы все еще можете войти с Google.';

  @override
  String get approved => 'Утвержденный';

  @override
  String get settled => 'Рассчитано';

  @override
  String get collected => 'собранный';

  @override
  String get outstanding => 'выдающийся';

  @override
  String get underReview => 'В рамках обзора';

  @override
  String get failed => 'Не удалось';

  @override
  String get reconciliation => 'Примирение';

  @override
  String get totalCollected => 'Всего собрано';

  @override
  String get approvedSettlements => 'Утверждённые расчёты';

  @override
  String get closingOutstanding => 'Закрытие выдающееся';

  @override
  String get collectionLedger => 'Коллекция Ledger';

  @override
  String get noCollections => 'Никаких коллекций';

  @override
  String get noCollectionsYet => 'В этом регионе пока нет пополнений.';

  @override
  String get platformCollectionsAllRegions =>
      'Коллекции платформ (все регионы)';

  @override
  String get platformSettlementsAllRegions => 'Расчёты платформы (все регионы)';

  @override
  String get graceLimitLabel => 'предел';

  @override
  String get graceUsedLabel => 'использованный';

  @override
  String get graceRemainingLabel => 'Сохранение';

  @override
  String revokeSanctionConfirm(Object role, Object type) {
    return 'Отменить $type для $role?';
  }

  @override
  String get adminRegionScopeTitle => 'Сфера охвата регионов';

  @override
  String get adminRegionSelectUser =>
      'Выберите пользователя администратора для управления областью';

  @override
  String get adminRegionScopeSubtitle =>
      'Назначить область охвата для пользователей административного уровня на любом уровне (губернаторство, марказ, район, село, ...). Администратор без заданий является глобальным.';

  @override
  String get adminManagement => 'Административное управление';

  @override
  String get customerTourStep1Title => 'Исследуйте все вокруг себя';

  @override
  String get customerTourStep1Body =>
      'Рестораны, рынки, домашние услуги и многое другое, все с главного экрана перед вами.';

  @override
  String get customerTourStep3Title => 'Отслеживайте заказ в прямом эфире';

  @override
  String get customerTourStep3Body =>
      'Следуйте своему заказу на карте и получайте уведомление на каждом шагу, пока оно не достигнет вашей двери.';

  @override
  String get customerTourStep4Title => 'Ваш кошелек и награды';

  @override
  String get customerTourStep4Body =>
      'Следите за балансом вашего кошелька и собирайте бонусные баллы с каждым заказом.';

  @override
  String get customerTourStep5Title => 'Меню и уведомления';

  @override
  String get customerTourStep5Body =>
      'Из бокового меню вы получаете свои заказы, профиль и жалобы, а звонок держит вас в курсе событий.';

  @override
  String get merchantGuideStep1Title => 'Откройте свои продукты';

  @override
  String get merchantGuideStep1Body =>
      'Откройте экран продукта, чтобы увидеть и управлять всем, что вы продаете.';

  @override
  String get merchantGuideStep2Title => 'Нажмите кнопку Добавить';

  @override
  String get merchantGuideStep2Body =>
      'Нажмите кнопку +, чтобы начать добавлять новый продукт в свой каталог.';

  @override
  String get merchantGuideStep3Title => 'Настоящая фотография и четкое имя';

  @override
  String get merchantGuideStep3Body =>
      'Добавьте настоящую фотографию, четкое имя и краткое описание, чтобы клиенты покупали быстрее.';

  @override
  String get merchantGuideStep4Title => 'Цена и акции';

  @override
  String get merchantGuideStep4Body =>
      'Установите правильную цену и держите количество в актуальном состоянии, чтобы клиенты всегда видели, что доступно.';

  @override
  String get merchantGuideStep5Title => 'Сохранить и начать продавать';

  @override
  String get merchantGuideStep5Body =>
      'После того, как вы сэкономите, продукт находится в вашем каталоге, и клиенты видят его, когда он доступен - вы можете редактировать или приостанавливать его в любое время.';

  @override
  String get merchantGuideOpenTooltip => 'Как добавлять продукты';

  @override
  String get cashierLicenseTitle => 'Лицензия Cashier';

  @override
  String get cashierLicenseStartTrial =>
      'Начните 30-дневную бесплатную пробную версию';

  @override
  String get cashierLicenseIssuePaid => 'Выдача платной лицензии';

  @override
  String get cashierLicenseYourKey => 'Лицензионный ключ';

  @override
  String get cashierLicenseKeyHint =>
      'Введите этот код в приложение Delwaqty Cashier. Держите это в тайне.';

  @override
  String get cashierLicenseCopy => 'Код копирования';

  @override
  String get cashierLicenseCopied => 'Код копировался';

  @override
  String get cashierLicenseNone => 'Лицензии пока нет';

  @override
  String get cashierLicenseDaysOptional => 'Дни (необязательно)';

  @override
  String get cashierLicenseTrialUsed =>
      'Бесплатная пробная версия уже использовалась для этого магазина.';

  @override
  String get cashierLicenseAdminOnly =>
      'Платные лицензии выдаются только владельцем платформы.';

  @override
  String get cashierLicenseNotAllowed =>
      'Вам не разрешается выдавать лицензию на этот магазин.';

  @override
  String get cashierLicenseIssueFailed =>
      'Лицензию выдать не удалось. Попробуй еще раз.';

  @override
  String get cashierLicenseInvalidDays => 'Дни должны быть от 1 до 400.';

  @override
  String get cashierLicenseNeverExpires => 'Никогда не истекает';

  @override
  String cashierLicenseExpiresOn(String date) {
    return 'Истекает $date';
  }

  @override
  String get cashierLicensePrices => 'Цены на лицензии кассира';

  @override
  String cashierLicensePlanWithPrice(String plan, int price) {
    return '$plan: $price EGP';
  }

  @override
  String cashierLicensePlanPriceSoon(String plan) {
    return '$plan: цена скоро будет';
  }

  @override
  String get cashierLicensePlanTrial => 'Бесплатный пробный';

  @override
  String get cashierLicensePlanMonthly => 'ежемесячно';

  @override
  String get cashierLicensePlanBimonthly => 'Два месяца';

  @override
  String get cashierLicensePricesUnavailable => 'Не смогли поднять цены';

  @override
  String get cashierLicensePlanQuarterly => 'квартальный';

  @override
  String get cashierLicensePlanSemiannual => 'Полгода';

  @override
  String get cashierLicensePlanAnnual => 'Годовой';

  @override
  String get cashierLicensePlanLifetime => 'пожизненный';

  @override
  String get cashierLicenseOpen => 'Лицензия Cashier';

  @override
  String get cashierLicenseIssue => 'Вопрос';

  @override
  String get cashierLicenseStatusIssued => 'Выпущено, не активировано';

  @override
  String get cashierLicenseStatusActive => 'Активный';

  @override
  String get cashierLicenseStatusExpired => 'просроченный';

  @override
  String get cashierLicenseStatusSuspended => 'Приостановил';

  @override
  String get cancelOrderConfirmBody =>
      'Отменить этот заказ? Если вы уже заплатили, сумма возвращается.';

  @override
  String get cancelOrderLimitNote =>
      'Вы можете отменить 2 заказа в месяц. Третья отмена в том же месяце приостанавливает вашу учетную запись на несколько дней. Если это произойдет, обратитесь в службу поддержки в приложении, чтобы объяснить повторные отмены.';

  @override
  String get cancelOrderKeep => 'Сохраняйте порядок';

  @override
  String get cancelOrderDone => 'Распоряжение отменено';

  @override
  String get cancelOrderOutForDelivery =>
      'Заказ уже отправлен и не может быть отменен здесь.';

  @override
  String get cancelOrderNotAllowed =>
      'Этот заказ больше не может быть отменен.';

  @override
  String get cancelOrderFailed => 'Не смог отменить заказ. Попробуй еще раз.';

  @override
  String get refundRequestTitle => 'Запросить возврат';

  @override
  String get refundReasonMissingItem => 'Пункт отсутствует';

  @override
  String get refundReasonWrongItem => 'Неправильный пункт';

  @override
  String get refundReasonQuality => 'Проблема качества';

  @override
  String get refundReasonLate => 'Приехал слишком поздно';

  @override
  String get refundReasonDamaged => 'поврежденный';

  @override
  String get refundReasonOther => 'другой';

  @override
  String get refundDetailsHint => 'Расскажи, что случилось (необязательно)';

  @override
  String get refundSubmit => 'Отправить запрос';

  @override
  String get refundRequestSent => 'Запрос о возврате отправлен';

  @override
  String get refundStatusPending =>
      'Запрос о возмещении средств, находящийся на рассмотрении';

  @override
  String get refundStatusApproved =>
      'Возврат средств, добавленных в ваш кошелек:';

  @override
  String get refundStatusRejected => 'Запрос о возврате средств отклонен';

  @override
  String get refundErrorAlready =>
      'Запрос на возврат средств уже существует для этого заказа.';

  @override
  String get refundErrorWindow => '14-дневное окно возврата прошло.';

  @override
  String get refundErrorNotEligible =>
      'Этот заказ не имеет права на возмещение.';

  @override
  String get refundErrorGeneric =>
      'Не смог отправить запрос на возврат. Попробуй еще раз.';

  @override
  String get returnRequestTitle => 'Запросить возвращение';

  @override
  String get returnPolicyWarning =>
      'Возврат денежных средств осуществляется только путем возврата заказа. Товар должен быть в хорошем состоянии и не должен быть пищей или питьем. Вы несете как расходы на доставку: оригинальную доставку, так и обратную доставку.';

  @override
  String returnCashBackHint(String goods, String delivery) {
    return 'Цена товара: $goods EGP. Оригинальная доставка ($delivery EGP) не возвращается; возвратная доставка вычитается из возврата.';
  }

  @override
  String get returnFoodNotAllowed => 'Еду и питье нельзя вернуть.';

  @override
  String get returnUseReturn =>
      'Денежные переводы возмещаются только путем возврата.';

  @override
  String get returnRequestSent => 'Обратный запрос отправлен';

  @override
  String get returnStatusPending => 'Просьба о возвращении на рассмотрение';

  @override
  String get returnStatusApproved =>
      'Утвержденный возврат — возврат денежных средств:';

  @override
  String get returnAwaitingHandover =>
      'Денежные средства будут переданы вам, когда возврат будет собран.';

  @override
  String get returnHanded => 'Деньги вернули.';

  @override
  String get adminReturnKind => 'Возврат (наличные)';

  @override
  String get adminRefundKind => 'Возврат (кошелек)';

  @override
  String get adminReturnCondition => 'Товары находятся в хорошем состоянии';

  @override
  String get adminReturnConditionRequired =>
      'Подтвердите, что товар находится в хорошем состоянии первым.';

  @override
  String get adminReturnFeeHint => 'Возвратная доставка (EGP)';

  @override
  String get adminReturnFeeRequired => 'Введите плату за возврат доставки';

  @override
  String get adminReturnApproveBody =>
      'Денежные средства обратно клиенту (товары минус обратная доставка):';

  @override
  String get adminReturnConfirmHanded => 'Подтвердить вручение наличных';

  @override
  String get adminReturnHanded => 'Передача наличных зафиксирована';

  @override
  String get adminRefundRequests => 'Просьбы о возмещении';

  @override
  String get adminRefundNone => 'Нет отложенных запросов на возврат';

  @override
  String get adminRefundApproveBody => 'Зачислите эту сумму в кошелек клиента:';

  @override
  String get adminRefundRejectHint => 'Причина, показываемая клиенту';

  @override
  String get adminRefundNoteRequired => 'Требуется причина для отклонения';

  @override
  String get adminRefundApproved => 'Возврат утвержден и зачислен';

  @override
  String get adminRefundRejected => 'Запрос о возврате средств отклонен';

  @override
  String get merchantPayouts => 'Выплаты и бухгалтерская книга';

  @override
  String get payoutRequest => 'Запросить выплату';

  @override
  String get payoutRequested => 'Заявка на выплату';

  @override
  String get payoutRequestsTitle => 'Запросы на выплату';

  @override
  String get payoutLedgerTitle => 'Леджер';

  @override
  String get payoutLedgerEmpty => 'Записей в реестр пока нет';

  @override
  String get payoutStatusApproved => 'Утвержденный';

  @override
  String get payoutErrorBalance => 'Это больше, чем ваш доступный баланс.';

  @override
  String get payoutErrorPending =>
      'У вас уже есть ожидающий запрос на выплату.';

  @override
  String get payoutErrorAmount =>
      'Введите действительное количество (до 2 десятичных знаков).';

  @override
  String get payoutErrorGeneric =>
      'Не удалось завершить выплату. Попробуй еще раз.';

  @override
  String get payoutErrorForbidden => 'У тебя нет на это разрешения.';

  @override
  String get adminPayoutRequests => 'Запросы на выплату';

  @override
  String get adminPayoutNone => 'Нет ожидающих запросов на выплату';

  @override
  String get adminPayoutApproveBody =>
      'Утвердить и дебетовать торговую книгу путем:';

  @override
  String get adminPayoutApproved => 'Выплата утверждена';

  @override
  String get adminPayoutRejected => 'Выплата отклонена';

  @override
  String get payoutErrorMerchantUnsupported =>
      'Выплаты пока не поддерживаются для аккаунтов с более чем одним магазином или без магазина.';

  @override
  String get adminPayoutManualNote =>
      'Одобрение только записывает дебет в торговом реестре. Фактический перевод (InstaPay, Vodafone Cash или cash) осуществляется персоналом вручную.';

  @override
  String get adminWithdrawalApproveBody =>
      'Утвердить этот вывод. Сумма уже удерживалась с баланса водителя при создании запроса.';

  @override
  String get adminWithdrawalApproved => 'Снятие утверждено';

  @override
  String get adminWithdrawalRejected =>
      'Вывод отклонен — удерживаемая сумма возвращена водителю';

  @override
  String get adminWithdrawalMarkedPaid => 'Вывод отмечен как оплаченный';

  @override
  String get adminWithdrawalMarkPaid => 'Марк заплатил';

  @override
  String get adminWithdrawalMarkPaidBody =>
      'Запись о том, что банковский перевод на этот вывод был отправлен?';

  @override
  String get adminWithdrawalManualNote =>
      'Одобрение только разрешает передачу. Сумма уже удерживалась с баланса водителя в момент запроса; маркировка платила только записи о том, что был отправлен банковский перевод.';

  @override
  String get adminWithdrawalRejectHint => 'Причины, показанные водителю';

  @override
  String get adminWithdrawalNone => 'Запросов об отзыве нет';

  @override
  String get adminPayoutReverse => 'Обратная выплата';

  @override
  String get adminPayoutReverseHint => 'Разум, показанный торговцу';

  @override
  String get adminPayoutReversed => 'Выплаты отменены';

  @override
  String get adminPayoutMarkedPaid => 'Выплата, отмеченная как оплаченная';

  @override
  String get adminPayoutMarkPaid => 'Марк заплатил';

  @override
  String get adminPayoutMarkPaidBody =>
      'Запись о том, что банковский перевод на эту выплату был отправлен?';

  @override
  String get payoutStatusReversed => 'обращенный вспять';

  @override
  String get cartConflictTitle => 'Товары из другого магазина';

  @override
  String cartConflictMessage(String merchantName) {
    return 'В вашей тележке есть вещи от $merchantName. Добавление этого элемента очистит их и запустит новую корзину из этого магазина.';
  }

  @override
  String get cartConflictStartNew => 'Начать новую корзину';

  @override
  String get cartConflictMultiTitle => 'Добавить из другого магазина?';

  @override
  String cartConflictMultiMessage(String merchantName) {
    return 'В вашей тележке есть вещи от $merchantName. Вы также можете добавить из этого магазина - только 5 EGP доставка для дополнительного магазина.';
  }

  @override
  String get cartConflictMultiAdd => 'Добавить из другого магазина (+5 EGP)';

  @override
  String get cartMultiStoreFeeNote =>
      '+5 EGP для каждого дополнительного магазина';

  @override
  String get cartOtherStoresLabel =>
      'В вашей корзине есть предметы из других магазинов';

  @override
  String checkoutOrdersPartialFailure(int count) {
    return 'Заказы из $count магазинов прошли, но остальные не получились. Оформленные — в «Мои заказы».';
  }

  @override
  String get checkoutOrdersAlreadyPlaced =>
      'Эти заказы уже были размещены. Вы найдете их в Моих Заказах.';

  @override
  String get fulfillmentTypeLabel => 'Тип выполнения';

  @override
  String get fulfillmentTypeDelivery => 'Доставка';

  @override
  String get fulfillmentTypeShipping => 'Судоходство';

  @override
  String get fulfillmentTypeHelper =>
      'Магазин, который отправляется в мухафазы, никогда не делится тележкой с другими магазинами.';

  @override
  String get appSection => 'приложение';

  @override
  String get chooseAppLanguage => 'Выберите язык приложения';

  @override
  String get languageChangeAnytime =>
      'Вы можете изменить язык приложения в любое время.';

  @override
  String get contactUs => 'Свяжитесь с нами';

  @override
  String get adminDeliveryPricing => 'Цена доставки';

  @override
  String get adminDeliveryPricingNote =>
      'Изменения касаются только новых запросов на доставку. Поездки уже просили сохранить свою цену.';

  @override
  String get adminPricingBaseFee => 'Базовый сбор';

  @override
  String get adminPricingPerKm => 'За километр';

  @override
  String get adminPricingPerKg => 'За килограмм';

  @override
  String get adminPricingMinFee => 'Минимальная плата';

  @override
  String get adminPricingPriorityX => 'Приоритетный мультипликатор';

  @override
  String get adminPricingExpressX => 'Экспресс-множитель';

  @override
  String get adminPricingActive => 'Активный';

  @override
  String get adminPricingInvalid =>
      'Введите действительные цифры. Сборы: базовая и минимальная до 500, на км и на кг до 50. Умножители между 1 и 3.';

  @override
  String get adminPricingNotSaved =>
      'Не спасли. У вас нет разрешения на изменение цены доставки.';

  @override
  String get adminPricingDisableWarning =>
      'Отключение блокирует новые запросы этого типа сервиса до тех пор, пока он не будет снова включен.';

  @override
  String adminPricingConfirmSample(String fare) {
    return 'Продажа пробы на 5 км, 1 кг, стандарт: $fare';
  }

  @override
  String get adminPricingConfirmOff =>
      'Эта услуга будет отключена. Новые запросы будут заблокированы.';

  @override
  String get permShopTypesManage => 'Управление типами магазинов';

  @override
  String get adminPricingSaved => 'Цены сэкономлены';

  @override
  String get adminPricingReadOnly =>
      'Только администраторы на уровне страны и владелец могут редактировать цены. Вы можете посмотреть их здесь.';

  @override
  String adminPricingConfirmTitle(String service) {
    return 'Сохранить цены на $service?';
  }

  @override
  String get adminPricingConfirmNewOnly =>
      'Применяется только к новым запросам.';

  @override
  String get loginSecurityTitle => 'Логин и безопасность';

  @override
  String get showSavedPassword => 'Покажите сохраненный пароль';

  @override
  String get savedPasswordTitle => 'Сохраненный пароль';

  @override
  String get noSavedPassword =>
      'Пароль на этом устройстве не сохраняется. Включите логин отпечатков пальцев, чтобы сохранить его здесь.';

  @override
  String get deviceLockReason =>
      'Подтвердите, что это вы с вашим отпечатком пальца или замком телефона.';

  @override
  String get deviceLockFailed =>
      'Не смог подтвердить свою личность. Ничего не изменилось.';

  @override
  String get setLoginPassword => 'Установить или изменить пароль входа';

  @override
  String get setLoginPasswordHint =>
      'Используйте этот пароль с вашей электронной почтой или именем пользователя для входа.';

  @override
  String get loginPasswordSaved =>
      'Пароль сохранен. Вы можете подписаться на него сейчас.';

  @override
  String get changeEmail => 'Изменить e-mail';

  @override
  String get changeEmailHint =>
      'Мы отправляем ссылку подтверждения на новый адрес. Ваша электронная почта меняется только после ее открытия.';

  @override
  String get newEmailLabel => 'Новая электронная почта';

  @override
  String get emailChangeSent =>
      'Проверьте свою новую электронную почту и откройте ссылку, чтобы подтвердить изменение.';

  @override
  String get adminWorkRequests => 'Запросы на работу';

  @override
  String get workRequestsEmpty => 'Нет ожидающих рабочих запросов';

  @override
  String get workRequestsEmptyApproved => 'Нет утвержденных заявок';

  @override
  String get workRequestsEmptyRejected => 'Никаких отклоненных заявлений';

  @override
  String get workRequestsEmptyAll => 'Пока нет заявок';

  @override
  String get workRequestsOwnerOnly =>
      'Только владелец может просматривать запросы на работу.';

  @override
  String get workRequestDetails => 'Подробности применения';

  @override
  String get workRequestViewDetails => 'Посмотреть детали';

  @override
  String get workRequestSubmittedAt => 'Представленный';

  @override
  String get workRequestsTitleShort => 'Приложения';

  @override
  String get workRequestFilterType => 'Тип';

  @override
  String get workRequestRejectTitle => 'Отклонить заявку';

  @override
  String get workRequestReasonRequired => 'Требуемая причина отказа';

  @override
  String get workRequestNoDocuments => 'Никаких документов не прилагалось';

  @override
  String get workRequestTypeAreaAdmin => 'Административный центр';

  @override
  String get workRequestFieldFullName => 'Полное имя';

  @override
  String get workRequestFieldService => 'Услуга';

  @override
  String get workRequestFieldWhy => 'Почему хочет работать с нами';

  @override
  String get workRequestDocuments => 'Документы';

  @override
  String get adminUrgentInbox => 'Теперь нужно внимание';

  @override
  String get workRequestTypeMerchant => 'продавец';

  @override
  String get workRequestTypeProvider => 'Продавец (услуги)';

  @override
  String get workRequestTypeDriver => 'Курьер доставки';

  @override
  String get workRequestIdCard => 'Национальное удостоверение личности';

  @override
  String get workRequestViewIdCard => 'Посмотреть национальное фото';

  @override
  String get workRequestNoIdCard =>
      'Фотография без удостоверения личности (не требуется для продавцов)';

  @override
  String get workRequestOptionalDocs => 'Факультативные документы отправлены';

  @override
  String get workRequestDrivingLicense => 'Водительские права';

  @override
  String get workRequestTradeLicense => 'Торговая лицензия';

  @override
  String get workRequestCommercialRegister => 'Коммерческий регистр';

  @override
  String get workRequestConfirmApprove =>
      'Утвердить эту просьбу? Участник становится этим типом учетной записи и ему предлагается загрузить соответствующее приложение.';

  @override
  String get authOr => 'или';

  @override
  String get authContinueWithGoogle => 'Продолжайте с Google';

  @override
  String get authContinueWithFacebook => 'Продолжайте с Facebook';

  @override
  String get authLoginIdentifierHint =>
      'Мобильный, имя пользователя или электронная почта';

  @override
  String get forgotPasswordIntro =>
      'Не волнуйся! Введите свою электронную почту, и мы отправим вам ссылку на сброс.';

  @override
  String get forgotPasswordSendLink => 'Отправить ссылку';

  @override
  String get forgotPasswordSent =>
      'Если это письмо зарегистрировано у нас, ссылка на сброс дойдет до вас через несколько минут. Также проверьте папку спама.';

  @override
  String get forgotPasswordEmailInvalid =>
      'Введите адрес электронной почты вашей учетной записи.';

  @override
  String get biometricSignInFirst =>
      'Зарегистрируйтесь один раз с вашим паролем. После этого работает логин отпечатков пальцев.';

  @override
  String forgotPasswordResendIn(int seconds) {
    return 'Отправить в ${seconds}s';
  }

  @override
  String get authFullNameHint => 'Полное имя';

  @override
  String get authMobileHint => 'Мобильный номер';

  @override
  String get authAgreeTo => 'Я согласен с тем, что';

  @override
  String get authTermsLink => 'Положения и условия';

  @override
  String get authTermsRequired =>
      'Вы должны принять условия, чтобы продолжить.';

  @override
  String get authHaveAccount => 'У вас уже есть аккаунт?';

  @override
  String get authSessionExpired =>
      'Ваш сеанс закончился. Пожалуйста, подпишитесь еще раз.';

  @override
  String get authInvalidCredentials => 'Неправильные данные входа или пароль.';

  @override
  String get authTooManyAttempts =>
      'Слишком много попыток Пожалуйста, попробуйте еще раз через некоторое время.';

  @override
  String get authSignupFailed =>
      'Мы не можем создать ваш аккаунт прямо сейчас. Пожалуйста, попробуйте еще раз позже.';

  @override
  String get authApplicantHint =>
      'Здесь новый? Сначала создайте учетную запись клиента, затем нажмите «Работать с нами» в своем профиле, чтобы подать заявку.';

  @override
  String get resetPasswordTitle => 'Установите новый пароль';

  @override
  String get resetPasswordIntro =>
      'Выберите новый пароль для своей учетной записи.';

  @override
  String get resetPasswordSave => 'Сохранить пароль';

  @override
  String get resetPasswordDone =>
      'Пароль изменился. Войдите со своим новым паролем.';

  @override
  String get resetPasswordFailed =>
      'Не удалось изменить пароль. Ссылка может быть просрочена. Запросить новый.';

  @override
  String get workSvcMotorcycle => 'мотоцикл';

  @override
  String get workSvcTukTuk => 'Тук-тук';

  @override
  String get workSvcTricycle => 'Трицикл';

  @override
  String get workSvcCar => 'Автомобиль';

  @override
  String get workSvcRestaurant => 'Ресторан';

  @override
  String get workSvcCafe => 'Кафе';

  @override
  String get workSvcBakery => 'пекарня';

  @override
  String get workSvcSweets => 'Сладкий';

  @override
  String get workSvcGrocery => 'бакалея';

  @override
  String get workSvcSupermarket => 'Супермаркет';

  @override
  String get workSvcFashion => 'Мода';

  @override
  String get workSvcElectronics => 'Электроника';

  @override
  String get workSvcGeneral => 'Общий магазин';

  @override
  String get workSvcPlumbing => 'сантехника';

  @override
  String get workSvcElectrical => 'электрический';

  @override
  String get workSvcCleaning => 'уборка';

  @override
  String get workSvcHandyman => 'Рукопашник';

  @override
  String get workSvcCarpentry => 'Карпентри';

  @override
  String get workSvcAcMaintenance => 'Сопровождение переменного тока';

  @override
  String get workSvcPainting => 'живопись';

  @override
  String get workSvcPestControl => 'Борьба с вредителями';

  @override
  String get workSvcApplianceRepair => 'Ремонт приборов';

  @override
  String get workSvcDoctor => 'Доктор.';

  @override
  String get workSvcClinic => 'Клиника';

  @override
  String get workSvcHomeServices => 'Домашние услуги';

  @override
  String get workSvcAdvertising => 'Реклама и продвижение';

  @override
  String get workSvcOther => 'другой';

  @override
  String get workWithUsTitle => 'Работайте с нами';

  @override
  String get workWithUsSubtitle =>
      'Выберите тип учетной записи и отправьте свой запрос';

  @override
  String get workWithUsChooseService => 'Выберите сервис';

  @override
  String get workWithUsChooseVehicle => 'Выберите автомобиль';

  @override
  String get workWithUsBusinessName => 'Название компании';

  @override
  String get workWithUsFullName => 'Полное имя';

  @override
  String get workWithUsIdPhoto => 'ID фото';

  @override
  String get workWithUsRequired => 'Требуемый';

  @override
  String get workWithUsOptional => 'необязательный';

  @override
  String get workWithUsDrivingLicense => 'Лицензия на автомобиль';

  @override
  String get workWithUsTradeLicense => 'Торговая лицензия / Налоговая карта';

  @override
  String get workWithUsCommercialRegister => 'Коммерческий регистр';

  @override
  String get workWithUsOptionalNote =>
      'Дополнительные документы не требуются сейчас и могут быть добавлены позже.';

  @override
  String get workWithUsSubmit => 'Отправить запрос';

  @override
  String get workWithUsReviewNote =>
      'Ваш запрос будет рассмотрен администрацией до активации.';

  @override
  String get workWithUsAttached => 'прикрепленный';

  @override
  String get workWithUsPendingTitle => 'Ваш запрос находится на рассмотрении';

  @override
  String get workWithUsPendingBody =>
      'Мы уведомим вас, как только администрация примет решение.';

  @override
  String get workWithUsCancel => 'Отменить запрос';

  @override
  String get workWithUsCancelled => 'Запрос отменен.';

  @override
  String get workWithUsRejectedTitle =>
      'Ваша последняя просьба не была удовлетворена';

  @override
  String get workWithUsSent =>
      'Запрос отправлен. Мы уведомим вас после обзора.';

  @override
  String get workWithUsIdRequired => 'Требуется удостоверение личности.';

  @override
  String get workWithUsNameRequired => 'Введите название бизнеса.';

  @override
  String get workWithUsFullNameRequired => 'Введите свое полное имя.';

  @override
  String get workWithUsServiceRequired => 'Сначала выберите вариант.';

  @override
  String get workWithUsErrPending => 'У вас уже есть запрос на рассмотрение.';

  @override
  String get workWithUsErrRate =>
      'Слишком много запросов сегодня. Попробуй завтра.';

  @override
  String get workWithUsErrUpload =>
      'Не удалось загрузить файл. Попробуй еще раз.';

  @override
  String get workWithUsErrNotEligible =>
      'Только активные учетные записи клиентов могут отправить этот запрос.';

  @override
  String get workWithUsAreaAdminRole =>
      'Администратор района: вы отвечаете за целый район - посещаете магазины, регистрируете их, показываете им приложение и сообщаете о проблемах в вашем районе. Заявка уходит в офис, и с вами связываются напрямую.';

  @override
  String get workWithUsAreaAdminRegion =>
      'Район, за который вы будете отвечать';

  @override
  String get workWithUsAreaAdminWhy => 'Почему вы хотите работать с нами?';

  @override
  String get workWithUsAreaAdminWhyRequired =>
      'Напишите, почему вы подаёте заявку.';

  @override
  String get workWithUsAreaAdminTermsAccept => 'Я принимаю условия роли';

  @override
  String get workWithUsAreaAdminTermsRequired => 'Сначала примите условия.';

  @override
  String get workWithUsAreaAdminTermsClosed =>
      'Приём заявок на роль администратора района сейчас закрыт. Попробуйте позже.';

  @override
  String get workWithUsAreaAdminRegionRequired => 'Сначала выберите район.';

  @override
  String get workWithUsAreaAdminAlready => 'Вы уже администратор района.';

  @override
  String workWithUsRejectedReason(String reason) {
    return 'Причина: $reason';
  }

  @override
  String get workApprovedTitle => 'Поздравляю! Ваш запрос был одобрен';

  @override
  String get workApprovedBody =>
      'Ваш аккаунт активен. Загрузите соответствующее приложение и войдите с теми же деталями.';

  @override
  String get workApprovedDownload => 'Скачать приложение';

  @override
  String get workApprovedLater => 'Позже';

  @override
  String get authSignupClosedTitle => 'Скоро откроются новые подписки';

  @override
  String get authSignupClosedBody =>
      'Мы готовы приветствовать новых членов. Если у вас уже есть учетная запись, войдите ниже.';

  @override
  String get authSignupClosedGoogle =>
      'Вы также можете продолжить работу с Google с экрана входа.';

  @override
  String get authSignupBusy =>
      'Сейчас многие подписываются. Попробуйте еще раз через несколько минут.';

  @override
  String get authSignupWait => 'Подождите минутку, а затем попробуйте еще раз.';

  @override
  String get linkExpiredTitle => 'Эта ссылка больше не может использоваться';

  @override
  String get linkExpiredBody =>
      'Связь истекла или уже использовалась. Если ваша учетная запись еще не активна, войдите, и мы предложим отправить новое электронное письмо с активацией. Для сброса пароля запросите новую ссылку сброса.';

  @override
  String get verifiedBadgeTitle => 'Проверенный значок';

  @override
  String get verifiedBadgeGranted => 'Аккаунт проверяется';

  @override
  String get verifiedBadgeNotGranted => 'Аккаунт не проверяется';

  @override
  String get verifiedBadgeGrant => 'Грант проверил значок';

  @override
  String get verifiedBadgeRevoke => 'Удалить проверенный значок';

  @override
  String get verifiedBadgeDone => 'Проверенный значок обновлен';

  @override
  String get verifiedBadgeDocsMissing =>
      'Необходимые документы не являются полными';

  @override
  String get verifiedBadgeReviewIncomplete =>
      'Проверка аккаунта еще не завершена';

  @override
  String get verifiedBadgeNoPermission => 'У вас нет разрешения на проверку';

  @override
  String get verifiedBadgeOwnerOnly =>
      'Только владелец или администратор, разрешенный владельцем, может предоставить проверку.';

  @override
  String get verifiedBadgeDocIdCard =>
      'Национальная идентификационная карточка';

  @override
  String get verifiedBadgeDocDrivingLicense => 'Водительские права';

  @override
  String get verifiedBadgeDocTradeLicense => 'Торговая лицензия';

  @override
  String get verifiedBadgeDocCommercialRegister => 'Коммерческий регистр';

  @override
  String verifiedBadgeMissingDocs(String docs) {
    return 'Недостающие документы: $docs';
  }

  @override
  String get workApprovedRibbon => 'Поздравляю!';

  @override
  String get workApprovedLine => 'Ваша просьба была одобрена.';

  @override
  String workApprovedAs(String role) {
    return 'Теперь вы можете работать с нами как $role.';
  }

  @override
  String get workRoleDriver => 'курьер доставки';

  @override
  String get workRoleMerchant => 'купец';

  @override
  String get workRoleProvider => 'купец';

  @override
  String get workApprovedDownloadDriver => 'Скачать приложение Captain';

  @override
  String get workApprovedDownloadMerchant => 'Скачать приложение Merchant';

  @override
  String get workApprovedDownloadProvider => 'Скачать приложение Merchant';

  @override
  String get saveAccountPromptTitle =>
      'Сохраните эту учетную запись на этом устройстве?';

  @override
  String get saveAccountPromptMessage =>
      'Экономия также требует вашего отпечатка пальца или блокировки устройства каждый раз, когда вы открываете приложение. В следующий раз вы можете войти с кнопки сохраненных учетных записей. Ваш пароль остается зашифрованным только на этом устройстве.';

  @override
  String get saveAccountNoThanks => 'Нет, спасибо.';

  @override
  String get verifiedCelebrationLine => 'Ваша учетная запись проверена.';

  @override
  String verifiedCelebrationAs(String role) {
    return 'Ваша учетная запись теперь проверяется как $role.';
  }

  @override
  String get verifiedCelebrationBodyGeneric => 'Теперь ваш аккаунт проверен.';

  @override
  String get verifiedCelebrationGreat => 'Великолепный';

  @override
  String get activatedCelebrationLine => 'Ваш аккаунт активен.';

  @override
  String get activatedCelebrationBody =>
      'Ваша электронная почта подтверждена. Добро пожаловать в Delwaqty!';

  @override
  String get activatedCelebrationContinue => 'Продолжать';

  @override
  String get biometricNeedsPassword =>
      'Логину отпечатка пальца нужен пароль. Ваша учетная запись вошла в Google или Facebook и еще не имеет ни одного: используйте пароль Забыли на экране входа, чтобы установить его, а затем вернитесь.';

  @override
  String get biometricNeedsIdentifier =>
      'Сначала добавьте имя пользователя или номер телефона в свой профиль, а затем включите логин отпечатков пальцев.';

  @override
  String get adminHeroGmv => 'Общие продажи (GMV)';

  @override
  String get adminHeroAccrued => 'Начисленные (не заработанные)';

  @override
  String get adminAllActions => 'Все действия';

  @override
  String get adminHeroDelivered => 'Выполненные заказы';

  @override
  String get adminHeroAllTime => 'Все время';

  @override
  String get opProofVisible =>
      'Продавец увидит изображение доказательства, которое вы прикрепите.';

  @override
  String get opOwnerOnly =>
      'Управлять платежами может только владелец продавца.';

  @override
  String get adminNotifUnreadTab => 'нечитанный';

  @override
  String adminNotifUnreadCount(int count) {
    return '$count недоступен';
  }

  @override
  String get adminNotifAllRead => 'Все пойманные';

  @override
  String get adminNavFinance => 'Финансы';

  @override
  String get adminNavMembers => 'Члены';

  @override
  String get adminNavMore => 'Больше';

  @override
  String get savedAccountsTitle => 'Сохранённые аккаунты';

  @override
  String get savedAccountNeedsPassword => 'Зарегистрируйтесь со своим паролем';

  @override
  String get saveAccountOffNotice =>
      'Сохранение по отпечатку пальца отключено на этом телефоне. Включите его снова переключателем в форме входа.';

  @override
  String get chooseSavedAccount => 'Выберите аккаунт';

  @override
  String get saveAccountPromptMessageV2 =>
      'Ваш логин хранится в зашифрованном виде на этом телефоне и открывается с помощью отпечатка пальца. Когда вы выходите из системы, эта учетная запись остается зарегистрированной на этом телефоне, пока вы ее не удалите.';

  @override
  String get saveAccountSwitchLabel =>
      'Сохраните эту учетную запись (вход отпечатка пальца)';

  @override
  String get savedAccountStaysSignedIn =>
      'Эта учетная запись остается на этом телефоне. Удалите его из сохраненных учетных записей, чтобы подписать его.';

  @override
  String get accountRemovedPendingRevoke =>
      'Снято с этого телефона. Он будет подписан на сервере, когда вы вернетесь в Интернет.';

  @override
  String get fingerprintSavedAccountsOff =>
      'Сохраненные аккаунты нуждаются в отпечатке пальца на этом телефоне.';

  @override
  String get setPasswordPromptTitle => 'Установить пароль';

  @override
  String get setPasswordPromptMessage =>
      'Вы подписались на Google. Добавьте пароль, чтобы вы также могли войти с вашим именем пользователя или номером телефона.';

  @override
  String get setPasswordLater => 'Позже';

  @override
  String get setPasswordNow => 'Установить пароль';

  @override
  String get signOutAllDevices => 'Выйти из всех устройств';

  @override
  String get signOutAllDevicesConfirm =>
      'Это означает, что ваша учетная запись отображается везде, включая этот телефон. Продолжай?';

  @override
  String get passwordSetOthersSignedOut =>
      'Пароль установлен. Были подписаны и другие устройства.';

  @override
  String get welcomeBackLabel => 'С возвращением,';

  @override
  String get signInWithFingerprint => 'Войти с отпечатком пальца';

  @override
  String get usePasswordInstead => 'Используйте пароль вместо';

  @override
  String get switchAccount => 'Аккаунт Switch';

  @override
  String get addAnotherAccount => 'Добавить еще один аккаунт';

  @override
  String get removeFromThisPhone => 'Удалите эту учетную запись с телефона';

  @override
  String get turnOnFingerprintTitle => 'Включить логин отпечатков пальцев?';

  @override
  String get turnOnFingerprintYes => 'Да, включи';

  @override
  String get turnOnFingerprintNotNow => 'Не сейчас.';

  @override
  String removeSessionConfirm(String name) {
    return 'Удалить $name с этого телефона? Он будет подписан на этом телефоне и на всех других ваших устройствах, а логин отпечатков пальцев для него будет отключен.';
  }

  @override
  String get accountRemovedNotRevoked =>
      'С этого телефона сняли, но он не мог быть подписан на сервере. Чтобы завершить сеансы на других устройствах, войдите и используйте Sign из всех устройств.';

  @override
  String get fingerprintLoginToggleTitle => 'Логин отпечатка пальца';

  @override
  String get fingerprintLoginToggleSubtitle =>
      'Войдите в эту учетную запись на этом телефоне с вашим отпечатком пальца.';

  @override
  String get fingerprintLoginTurnedOff =>
      'Логин с отпечатками пальцев отключен. Этот телефон остается включенным, пока вы не выйдете из системы.';

  @override
  String get adminFinanceTools => 'Финансовые инструменты';

  @override
  String get financeMerchantCommission => 'Торговая комиссия';

  @override
  String get commissionSpecificAccount => 'Конкретный аккаунт';

  @override
  String get markDelivering => 'Марк доставляет';

  @override
  String adminOrdersToday(int count) {
    return 'Заказы сегодня: $count';
  }

  @override
  String get adminOrderStatusUpdated => 'Обновлен статус заказа';

  @override
  String get adminOrderMsgUnauthenticated => 'Пожалуйста, подпишитесь еще раз.';

  @override
  String get adminOrderMsgNotFound => 'Заказ не найден.';

  @override
  String get adminOrderMsgForbidden =>
      'У вас нет разрешения на изменение этого заказа.';

  @override
  String get adminOrderMsgInvalidStatus =>
      'Этот статус не является действительным.';

  @override
  String get adminOrderMsgTerminal => 'Этот заказ уже закрыт.';

  @override
  String get adminOrderMsgCompletionFlow =>
      'Доставка осуществляется продавцом или водителем, а не отсюда.';

  @override
  String get adminOrderMsgInvalidTransition =>
      'Этот заказ пока не может перейти в этот статус.';

  @override
  String get adminOrderMsgDriverRequired => 'Сначала назначьте водителя.';

  @override
  String get adminOrderMsgAssignedFlow =>
      'Этот заказ управляется через его связанную доставку.';

  @override
  String get adminDeliveryCancelTitle => 'Отменить доставку';

  @override
  String get adminOrderMsgReasonRequired => 'Сначала введите причину.';

  @override
  String get adminDeliveryMsgLinkedToOrder =>
      'Эта доставка принадлежит заказу. Измените его из заказа.';

  @override
  String get adminDeliveryMsgNotDelivery => 'Это не доставка.';

  @override
  String get adminDeliveryMsgProofRequired =>
      'Для доставки сначала нужна фотография с доказательством или собранные деньги.';

  @override
  String get adminDeliveryMsgPaymentSettled =>
      'Эта доставка уже оплачена. Отмените её из заказа, чтобы сумма вернулась.';

  @override
  String get adminDeliveryMsgInCustody =>
      'Товары с водителем. Это инцидент, а не отмена.';

  @override
  String get adminOrderMsgNotCancellable =>
      'Этот заказ больше не может быть отменен.';

  @override
  String get adminOrderMsgOutForDelivery =>
      'Заказ отправляется на доставку и не может быть отменен.';

  @override
  String get adminOrderCancelConfirmTitle => 'Отменить этот заказ?';

  @override
  String get adminOrderCancelConfirmBody =>
      'Если клиент уже заплатил, сумма возвращается в его кошелек. Сток освобождается. Это не может быть отменено.';

  @override
  String get adminOrderKeepOrder => 'Сохраняйте порядок';

  @override
  String adminActiveOrdersBadge(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count активных заказов',
      many: '$count активных заказов',
      few: '$count активных заказа',
      one: '$count активный заказ',
      zero: 'Нет активных заказов',
    );
    return '$_temp0';
  }

  @override
  String adminPendingMerchantsBadge(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count продавцов на проверке',
      many: '$count продавцов на проверке',
      few: '$count продавца на проверке',
      one: '$count продавец на проверке',
      zero: 'Нет продавцов на проверке',
    );
    return '$_temp0';
  }

  @override
  String get homeSearchPill => 'Поиск';

  @override
  String get homeSearchHint => 'Поиск продуктов питания, рынков...';

  @override
  String get homeSearchRecentTitle => 'Недавно искали';

  @override
  String get homeSearchRecentClear => 'Чисто.';

  @override
  String get homeSearchSuggestTitle => 'Предложения';

  @override
  String get homeSearchSectionCategories => 'Категории';

  @override
  String get homeSearchSectionMerchants => 'Магазины и услуги';

  @override
  String get homeSearchRemoveRecent => 'Удалить из истории';

  @override
  String get homeLocationCollapse => 'Скрыть местоположение';

  @override
  String get homeLocationShow => 'Покажите свое местоположение';

  @override
  String get homeSuggestRestaurants => 'Рестораны рядом с вами';

  @override
  String get homeSuggestSupermarkets => 'супермаркеты';

  @override
  String get homeSuggestFruitVeg => 'Фрукты и овощи';

  @override
  String homeAreYouIn(String village) {
    return 'Вы находитесь в $village?';
  }

  @override
  String get homeAreaSaved => 'Ваша территория спасена';

  @override
  String get homeChange => 'Перемены';

  @override
  String get homeChooseAnotherArea => 'Выберите другую область';

  @override
  String get homeDismiss => 'Увольнение';

  @override
  String get homeCloseSearch => 'Близкий поиск';

  @override
  String get homeYourLocation => 'Ваше местоположение';

  @override
  String get homeSearchSeeAll => 'Смотреть все результаты';

  @override
  String get orderChatWithStore => 'Чат с магазином';

  @override
  String get orderChatWithDriver => 'Чат с водителем';

  @override
  String get orderChatClosedMerchant =>
      'Магазин закрыл этот чат. Вы все еще можете прочитать его.';

  @override
  String get orderChatClosedDriver =>
      'Водитель закрыл этот чат. Вы все еще можете прочитать его.';

  @override
  String get orderChatClosedAdmin =>
      'Поддержка закрыла этот чат. Вы все еще можете прочитать его.';

  @override
  String get orderChatClosedRated =>
      'Чат закрылся: заказ был доставлен и оценен.';

  @override
  String get orderChatClosedAuto => 'Чат автоматически закрывается через день.';

  @override
  String get orderChatClosedCancelled =>
      'Чат закрылся, потому что заказ был отменен.';

  @override
  String get orderChatRate => 'Оцените этот чат';

  @override
  String get orderChatRatedThanks => 'Спасибо за ваш рейтинг.';

  @override
  String get orderChatComplain => 'Сообщить о проблеме';

  @override
  String get orderChatComplainSent => 'Ваш отчет был отправлен команде.';

  @override
  String get orderChatCategoryConduct => 'Неподобающее поведение в чате';

  @override
  String get orderChatCategoryNotAsExpected =>
      'Порядок не такой, как ожидалось';

  @override
  String get orderChatErrNotActive =>
      'Чат открывается, как только магазин подтвердит ваш заказ.';

  @override
  String get orderChatErrClosed => 'Этот чат закрыт.';

  @override
  String get orderChatErrForbidden =>
      'Вам не разрешается использовать этот чат.';

  @override
  String get orderChatErrNoDriver => 'Водитель пока не назначен на этот заказ.';

  @override
  String get orderChatErrAlreadyClosed => 'Этот чат уже закрыт.';

  @override
  String get orderChatErrAlreadyComplained => 'Вы уже сообщили об этом чате.';

  @override
  String get orderChatErrInvalidCategory =>
      'Пожалуйста, выберите действительный тип отчета.';

  @override
  String get orderChatErrInvalidRating => 'Выберите от 1 до 5 звезд.';

  @override
  String get orderChatErrNotRateable =>
      'Вы можете оценить чат после доставки заказа.';

  @override
  String get orderChatCloseConfirm =>
      'Закройте этот чат? Никакие новые сообщения не могут быть отправлены, но все еще могут прочитать их.';

  @override
  String get checkoutPinHint =>
      'Штырь для доставки остается в точке карты. Используйте кнопку «Карта», чтобы переместить ее.';

  @override
  String get quickRateTitle => 'Каков был ваш последний заказ?';

  @override
  String get quickRateLater => 'Не сейчас.';

  @override
  String quickRateStarLabel(int n) {
    return '$n 5 звезд';
  }

  @override
  String get orderChatClose => 'Закрытый чат';

  @override
  String get orderChatWithCustomer => 'Чат с клиентом';

  @override
  String get earningsToday => 'Сегодня';

  @override
  String get dailyTargetSet => 'Установите цель';

  @override
  String get dailyTargetEditButton => 'Редактировать цель';

  @override
  String get dailyTargetEdit => 'Ежедневная цель';

  @override
  String get dailyTargetReached => 'Цель достигнута. Отличная работа!';

  @override
  String dailyTargetProgress(String earned, String target) {
    return '$earned $target';
  }

  @override
  String get problemRadarTitle => 'Проблемы с радаром';

  @override
  String get problemRadarOwnerOnly =>
      'Этот экран предназначен только для владельца.';

  @override
  String get problemRadarAllClear => 'Все чисто.';

  @override
  String get problemRadarOverallGreen => 'Все выглядит прекрасно.';

  @override
  String get problemRadarOverallAmber => 'Требует внимания';

  @override
  String get problemRadarOverallRed => 'Что-то сломалось';

  @override
  String get problemRadarLevelGreen => 'Хорошо.';

  @override
  String get problemRadarLevelAmber => 'Смотри.';

  @override
  String get problemRadarLevelRed => 'Проблема';

  @override
  String get problemRadarWindow15 => '15 мин.';

  @override
  String get problemRadarWindow60 => '1 час';

  @override
  String get problemRadarWindow1440 => '24 часа';

  @override
  String get problemRadarFilterAll => 'Все';

  @override
  String get problemRadarClassCode => 'Код';

  @override
  String get problemRadarClassOps => 'Операции';

  @override
  String get problemRadarClassUx => 'Дизайн';

  @override
  String problemRadarWhere(String where) {
    return 'Где: $where';
  }

  @override
  String get problemRadarSuggested => 'Предлагаемые меры';

  @override
  String problemRadarTrend(String delta) {
    return '$delta против предыдущего периода';
  }

  @override
  String get problemRadarDetailsTitle => 'Подробности';

  @override
  String problemRadarAgeMinutes(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n минут',
      many: '$n минут',
      few: '$n минуты',
      one: '$n минута',
    );
    return '$_temp0';
  }

  @override
  String problemRadarAgeHours(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n часов',
      many: '$n часов',
      few: '$n часа',
      one: '$n час',
    );
    return '$_temp0';
  }

  @override
  String problemRadarAgeDays(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n дней',
      many: '$n дней',
      few: '$n дня',
      one: '$n день',
    );
    return '$_temp0';
  }

  @override
  String get problemRadarStatusPending => 'В ожидании';

  @override
  String get problemRadarStatusConfirmed => 'Подтверждено';

  @override
  String get problemRadarStatusPreparing => 'Подготовка';

  @override
  String get problemRadarStatusReady => 'Готовы';

  @override
  String get problemRadarStatusDelivering => 'По дороге';

  @override
  String get problemRadarStatusDelivered => 'доставленный';

  @override
  String get problemRadarStatusFailed => 'Не удалось';

  @override
  String get problemRadarStatusSent => 'отправленный';

  @override
  String get problemRadarStatusLocked => 'Запертый';

  @override
  String get problemRadarStatusExpired => 'просроченный';

  @override
  String get problemRadarStatusWithinAllowance => 'В пределах пособия';

  @override
  String get problemRadarStatusOverAllowance => 'Сверх надбавки';

  @override
  String get problemRadarWhereMerchantConfirm =>
      'Заказы: ожидание подтверждения продавца';

  @override
  String get problemRadarWhereDispatch => 'Диспетчер: поиск водителя';

  @override
  String get problemRadarWhereRedispatch => 'Отправка: отправка снова';

  @override
  String get problemRadarWherePreparing => 'Заказы: подготовка';

  @override
  String get problemRadarWhereInTransit => 'Доставка: в пути';

  @override
  String get problemRadarWhereCashCollection =>
      'Доставка: сбор денежных средств';

  @override
  String get problemRadarWhereTopupReview => 'Кошелек: Top-up обзор';

  @override
  String get problemRadarWhereDriverDelay => 'Доставка: задержка водителя';

  @override
  String get problemRadarWherePush => 'Уведомления: push';

  @override
  String get problemRadarWherePayment => 'Checkout: Оплата';

  @override
  String get problemRadarWhereVerifyOtp => 'Логин: проверка кода';

  @override
  String get problemRadarWhereOtpSent => 'Логин: отправленный код';

  @override
  String get problemRadarNoRows => 'Для этого сигнала нечего показывать.';

  @override
  String problemRadarRef(String ref) {
    return '#$ref';
  }

  @override
  String get problemRadarRules => 'Правила и пороги';

  @override
  String get problemRadarThresholdAmber => 'Янтарь из';

  @override
  String get problemRadarThresholdRed => 'Красный от';

  @override
  String get problemRadarRuleEnabled => 'Покажите этот сигнал';

  @override
  String get problemRadarClassLabel => 'Класс';

  @override
  String get problemRadarActionEn => 'Предложенное действие (английский)';

  @override
  String get problemRadarActionAr => 'Предложенные действия (арабский)';

  @override
  String get problemRadarSaved => 'Спасенный';

  @override
  String get problemRadarInvalidThreshold =>
      'Красный должен быть по крайней мере янтарной величиной.';

  @override
  String get problemRadarSignalOrderPendingUnconfirmed =>
      'Заказы, ожидающие продавца';

  @override
  String get problemRadarSignalOrderReadyNoDriver =>
      'Готовые заказы без водителя';

  @override
  String get problemRadarSignalOrderDispatchFailed => 'Диспетчер провалился';

  @override
  String get problemRadarSignalOrderPrepLate => 'Поздняя подготовка';

  @override
  String get problemRadarSignalOrderDeliveryLate => 'Поздние поставки';

  @override
  String get problemRadarSignalMerchantUnanswered => 'Продавцы не отвечают';

  @override
  String get problemRadarSignalCashNotCollected =>
      'Денежные средства не собраны';

  @override
  String get problemRadarSignalTopupPendingLong => 'Топ-апы ждут обзора';

  @override
  String get problemRadarSignalDriverDelays => 'Сообщения о задержке водителя';

  @override
  String get problemRadarSignalPushFailed => 'Неудачные уведомления';

  @override
  String get problemRadarSignalPaymentFailed => 'Неудачные платежи';

  @override
  String get problemRadarSignalOtpLockouts => 'Телефоны заблокированы из OTP';

  @override
  String get problemRadarSignalOtpExpiredUnverified =>
      'Коды истекли неиспользованными';

  @override
  String get orderAgain => 'Повторить заказ снова';

  @override
  String get orderAgainClosed =>
      'Этот магазин сейчас закрыт. Попробуйте еще раз, когда он откроется.';

  @override
  String get orderAgainNoneAvailable => 'Эти предметы сейчас недоступны.';

  @override
  String orderAgainSomeUnavailable(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count товаров не добавлены: они недоступны или требуют выбора на своих страницах.',
      many:
          '$count товаров не добавлены: они недоступны или требуют выбора на своих страницах.',
      few:
          '$count товара не добавлены: они недоступны или требуют выбора на своих страницах.',
      one:
          '$count товар не добавлен: он недоступен или требует выбора на своей странице.',
    );
    return '$_temp0';
  }

  @override
  String get directTitle => 'Прямая передача';

  @override
  String get directMethods => 'Методы оплаты клиентов';

  @override
  String get directEnable => 'Принимать прямые переводы';

  @override
  String get directExplain =>
      'Клиенты оплачивают ваш магазин напрямую. Вы должны платформе полную плату за доставку, уплаченную ежемесячно после подтверждения владельца. Это не детали баланса.';

  @override
  String get directAdd => 'Добавить способ оплаты';

  @override
  String get directPayee => 'Получение номера или адреса InstaPay';

  @override
  String get directLabel => 'Ярлык (факультативно)';

  @override
  String get directWallet => 'Мобильный кошелек';

  @override
  String get directInsta => 'InstaPay';

  @override
  String get directEmpty => 'Платежных методов пока нет';

  @override
  String get directEmptyHelp =>
      'Добавьте до 3 способов, а затем включите прямые передачи, когда платформа сделает их доступными.';

  @override
  String get directError =>
      'Это действие не могло быть завершено. Освежьтесь и попробуйте еще раз.';

  @override
  String get directNotLive =>
      'Прямых трансферов пока нет. Ваши способы оплаты сохраняются.';

  @override
  String get directNeedMethod => 'Сначала добавьте способ оплаты.';

  @override
  String get directInvalid =>
      'Проверь детали. Используйте 3-80 латинских букв, цифр, пробелов или @. _ + - для получения адреса.';

  @override
  String get directLimit => 'Вы можете сэкономить до 3 способов оплаты.';

  @override
  String get directRate => 'Слишком много изменений. Попробуй позже.';

  @override
  String get directDuplicate => 'Этот способ оплаты уже сохранен.';

  @override
  String get directSaved => 'Спасенный';

  @override
  String get directRemove => 'Удалить способ оплаты?';

  @override
  String get directRemoveHelp =>
      'Существующие заказы сохраняют свои первоначальные данные.';

  @override
  String get directDues => 'Плата за доставку причитается';

  @override
  String get directDuesHelp =>
      'Полная плата за доставку завершенных заказов на прямые переводы. Маркировка платежа не урегулирует его до тех пор, пока владелец не подтвердит. Последние 200 записей.';

  @override
  String get directDuesEmpty => 'Сборов за доставку к оплате пока нет';

  @override
  String get directDueOpen => 'Оплата взноса';

  @override
  String get directDueMarked => 'В ожидании подтверждения владельца';

  @override
  String get directDueSettled => 'Рассчитано';

  @override
  String get directDueWaived => 'освобожденный';

  @override
  String get directDisputed => 'Обзор собственника';

  @override
  String get directDueDate => 'Срок давности';

  @override
  String get directMarkDue => 'Я заплатил за платформу.';

  @override
  String get directMarkDueConfirm =>
      'Подтвердите это только после оплаты платформы. Владелец проверит передачу.';

  @override
  String get directAwaitQuote => 'В ожидании платы за доставку';

  @override
  String get directAwaitDriver => 'В ожидании, когда водитель примет';

  @override
  String get directAcceptTotal => 'Принимайте плату за доставку и общую сумму';

  @override
  String get directPay => 'Трансфер в магазин';

  @override
  String get directMarkPaid => 'Я перечислил всю сумму';

  @override
  String get directMarkPaidHelp =>
      'Подтвердите это только после того, как перевод преуспеет в вашем платежном приложении. Это не делает трансфер для вас.';

  @override
  String get directPaidMarked =>
      'Сообщение о передаче. В ожидании, когда магазин подтвердит получение.';

  @override
  String get directConfirmed => 'Магазин подтвердил получение';

  @override
  String get directClosed => 'Закрыт без подтвержденной оплаты';

  @override
  String get directCancelledPaid =>
      'Распоряжение отменено. Если вы перечислили какую-либо сумму, обратитесь в магазин за прямым возвратом.';

  @override
  String get directFee => 'Плата за доставку';

  @override
  String get directPropose => 'Предложить плату за доставку';

  @override
  String get directReceived => 'Я получил полную сумму';

  @override
  String get directNotReceived => 'Оплата не получена';

  @override
  String get directNotReceivedHelp =>
      'Это открывает спор для собственника. Он не применяет штраф.';

  @override
  String get directQuoteExpiry => 'Предложение истекает';

  @override
  String get directConfirmDeadline => 'Крайний срок получения подтверждения';

  @override
  String get directExpired =>
      'Предложение истекло или изменилось. Освежьтесь, прежде чем продолжить.';

  @override
  String get directDecline => 'Снижает предложение';

  @override
  String get directAcceptFee => 'Принять плату за доставку';

  @override
  String get directInactive => 'Нет потока прямых переводов для этого заказа';

  @override
  String get directUnknown =>
      'Статус оплаты недоступен. Освежьтесь, прежде чем предпринимать действия.';

  @override
  String get directNoOffers => 'Никаких прямых переводов в ожидании';

  @override
  String get directDriverQueue => 'Плата за доставку в магазине';

  @override
  String get directReceivedHelp =>
      'Подтвердите это только после того, как полный перевод появится в вашем собственном аккаунте. Отчет клиента не является доказательством получения.';

  @override
  String get directAcceptHelp =>
      'Это блокирует отображаемую плату за доставку и общую сумму. Передача только после принятия.';

  @override
  String get directDriverHelp =>
      'Принятие фиксирует эту плату за доставку. Продавец должен платформе полную плату за доставку по заказам на прямые переводы.';

  @override
  String get directFeeInvalid =>
      'Введите неотрицательное количество до 2 десятичных знаков. Сервер проверяет лимиты владельца.';

  @override
  String get directWaiting => 'В ожидании следующего шага';

  @override
  String get directCancelled =>
      'Прямая передача была закрыта, потому что заказ был отменен.';

  @override
  String get directFeeBounds =>
      'Плата за доставку находится вне пределов владельца. Попросите поддержки для разрешенного диапазона.';

  @override
  String get directNoDriver =>
      'Водитель должен быть назначен, прежде чем предлагать плату.';

  @override
  String get directLimitsMissing =>
      'Владелец еще не установил лимиты платы за доставку.';

  @override
  String directExpiresIn(String time) {
    return 'Истекает через $time мин';
  }

  @override
  String directDeadlineIn(String time) {
    return 'Подтвержденная квитанция в $time h';
  }

  @override
  String get directTimeExpired => 'Исчезла. Обновление для последнего статуса.';

  @override
  String get directDriverOffer => 'Магазин предлагает эту плату за доставку';

  @override
  String get directDuesShort => 'Сборы к оплате';

  @override
  String get directCustomerExplain =>
      'Вы оплачиваете магазин непосредственно после принятия платы за доставку и общей суммы. Никакие деньги не переводятся автоматически.';

  @override
  String get directOffersShort => 'Предложения по доставке';

  @override
  String get podTitle => 'Доказательство доставки';

  @override
  String get podNoCode => 'Не можете использовать код доставки?';

  @override
  String get podPhoto => 'Сделайте фотографию доставки';

  @override
  String get podPhotoHint =>
      'Сфотографируйте посылку в пункте доставки. Избегайте лиц, удостоверений личности и личных документов.';

  @override
  String get podReason => 'Почему не используется код?';

  @override
  String get podAbsent => 'Клиент отсутствует';

  @override
  String get podCodeFailed => 'Код не работает';

  @override
  String get podOther => 'Другая причина';

  @override
  String get podReasonText => 'Краткое объяснение';

  @override
  String get podFlag =>
      'Это завершение будет помечено для рассмотрения. Сбор денежных средств остается отдельным шагом.';

  @override
  String get podSubmit => 'В комплекте с фото';

  @override
  String get podRetryPhoto => 'Восстановить фото';

  @override
  String get podReady => 'Фото готово';

  @override
  String get podError =>
      'Не удалось сохранить доказательство доставки. Ваша доставка не подтверждена. Попробуй еще раз.';

  @override
  String get podInvalidPhoto =>
      'Используйте изображение JPEG, PNG или WebP менее 10 МБ.';

  @override
  String get podReasonRequired =>
      'Выберите причину или напишите 3-300 символов.';

  @override
  String get podCode => 'Завершенный с проверенным кодом';

  @override
  String get podFallback => 'Завершение фото без кода. Нужен обзор.';

  @override
  String get podUnknown => 'Проверенные доказательства не зафиксированы';

  @override
  String get podViewPhoto => 'Посмотреть фото доставки';

  @override
  String get podReadError => 'Доказательство доставки недоступно. Возвращайся.';

  @override
  String get podPhotoError =>
      'Не удалось загрузить фото. Закройте и откройте его снова.';

  @override
  String get podCustomerDone => 'Доставлено с фотографией подтверждения';

  @override
  String get podCameraDenied =>
      'Разрешите доступ к камере в настройках вашего устройства, а затем попробуйте снова.';

  @override
  String get podWrongState =>
      'Эта поставка больше не осуществляется. Возвращайся и освежись.';

  @override
  String get podNotAssigned =>
      'Эта доставка не предназначена для вас. Возвращайся и освежись.';

  @override
  String get podDisabledHint =>
      'Сфотографируйтесь и выберите причину для завершения.';

  @override
  String get adminOwnerOnly =>
      'На данный момент это может сделать только владелец аккаунта.';

  @override
  String get walletTitle => 'Комиссия';

  @override
  String get walletOwed => 'Вы обязаны платформе';

  @override
  String get walletAvailable => 'Доступный';

  @override
  String get walletAvailableUnknown => 'Недоступно пока';

  @override
  String get walletDues => 'Ты должен.';

  @override
  String walletDuesLine(String amount) {
    return 'Вы должны $amount';
  }

  @override
  String get walletDuesUnknown => 'Не окончательный пока';

  @override
  String get walletCompensations => 'Компенсации';

  @override
  String get walletPrepaidCredit => 'Предоплаченный кредит';

  @override
  String get walletCredit => 'Ваш кредит';

  @override
  String get walletSettled => 'Долгов нет';

  @override
  String get walletStateGrace =>
      'Оплатите в течение льготного периода, чтобы продолжать принимать заказы.';

  @override
  String get walletStateWarning =>
      'Ваш магазин скоро закроется, если вы не закроете его.';

  @override
  String get walletStateLocked =>
      'Ваш магазин закрыт для новых заказов, пока вы не пополните его. Заказы, которые уже находятся в процессе выполнения, будут завершены.';

  @override
  String walletGraceEnds(String date) {
    return 'Оплата до $date';
  }

  @override
  String walletDebtCap(String amount) {
    return 'Автоматическое закрытие задолженностей $amount';
  }

  @override
  String get walletTopupAction => 'Я послала сверху.';

  @override
  String get walletTopupHelp =>
      'Отправьте сумму на платформу, а затем сообщите нам сумму и ссылку на ваш перевод. Платформа проверяет его и кредитует вашу учетную запись.';

  @override
  String get walletTopupHelpNoDestination =>
      'Уже отправили сверху? Сообщите нам сумму и ссылку на ваш перевод здесь. Платформа проверяет его и кредитует вашу учетную запись. Отправляйте новые пополнения только после того, как появятся платежные реквизиты.';

  @override
  String get walletTopupAmount => 'Сумма';

  @override
  String get walletTopupRef => 'Передача ссылки';

  @override
  String get walletTopupSent =>
      'Запрос сверху отправлен. Он будет зачислен после проверки.';

  @override
  String get walletTopupPending => 'В ожидании рецензии';

  @override
  String get walletTopupApproved => 'Зачисленный';

  @override
  String get walletTopupRejected => 'отклонено';

  @override
  String get commissionTopupsTitle => 'Комиссионное пополнение';

  @override
  String get commissionTopupsEmpty => 'Никаких комиссионных здесь';

  @override
  String get commissionTopupApproveTitle => 'Утвердить пополнение';

  @override
  String get commissionTopupRejectTitle => 'Отклонить пополнение';

  @override
  String commissionTopupRequestedLine(Object amount, Object symbol) {
    return 'Запрошенный: $amount $symbol';
  }

  @override
  String get commissionTopupCreditedAmount => 'Кредитованная сумма';

  @override
  String get commissionTopupReason => 'Причина';

  @override
  String get commissionTopupReasonHint =>
      'Требуется при меньшем кредите или отказе';

  @override
  String get commissionTopupReasonRequired =>
      'Добавьте причину, когда вы меньше кредитуете или отклоняете';

  @override
  String commissionTopupReasonLine(Object reason) {
    return 'Примечание: $reason';
  }

  @override
  String get commissionTopupReplyAttach =>
      'Прикрепить скриншот ответа (необязательно)';

  @override
  String get commissionTopupReplyChange => 'Изменить скриншот ответа';

  @override
  String commissionTopupCreditedOf(
    Object credited,
    Object requested,
    Object symbol,
  ) {
    return 'Кредит $credited $requested $symbol';
  }

  @override
  String commissionTopupPriorClaims(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Тот же номер уже использовался в $count ранее проверенных запросах',
      many:
          'Тот же номер уже использовался в $count ранее проверенных запросах',
      few: 'Тот же номер уже использовался в $count ранее проверенных запросах',
      one: 'Тот же номер уже использовался в $count ранее проверенном запросе',
    );
    return '$_temp0';
  }

  @override
  String get commissionTopupProofView => 'Просмотр доказательств';

  @override
  String get commissionTopupProofTitle => 'Доказательство';

  @override
  String get commissionTopupCreditScale =>
      'Используйте не более 2 десятичных знаков.';

  @override
  String get commissionTopupCreditTooHigh =>
      'Кредит не может быть больше запрашиваемой суммы.';

  @override
  String get commissionTopupErrInvalidAmount =>
      'Эта сумма не действительна. Проверьте это и попробуйте еще раз.';

  @override
  String get commissionTopupErrReasonRequired => 'Сначала добавьте причину.';

  @override
  String get commissionTopupErrInvalidProof =>
      'Скриншот ответа не может быть проверен. Прикрепите еще раз.';

  @override
  String get commissionTopupErrForbidden =>
      'Вы не можете просмотреть этот запрос.';

  @override
  String get commissionTopupReplyView => 'Посмотреть ответ';

  @override
  String get commissionTopupSaved => 'Отзывы спасены';

  @override
  String get commissionTopupConfirmTitle => 'Подтвердить обзор';

  @override
  String commissionTopupConfirmShop(Object name) {
    return 'Магазин: $name';
  }

  @override
  String commissionTopupConfirmRef(Object reference) {
    return 'Источник: $reference';
  }

  @override
  String commissionTopupConfirmRequested(Object requested, Object symbol) {
    return 'Запрошенный: $requested $symbol';
  }

  @override
  String commissionTopupConfirmCredit(Object credited, Object symbol) {
    return 'Кредит в магазин: $credited $symbol';
  }

  @override
  String commissionTopupConfirmCreditLower(Object credited, Object symbol) {
    return 'Кредит в магазин: $credited $symbol (менее запрошенного)';
  }

  @override
  String get commissionTopupConfirmRejectNote =>
      'Это пополнение будет отвергнуто';

  @override
  String get commissionTopupProofFailed =>
      'Не смог открыть доказательство. Попробуй еще раз.';

  @override
  String commissionTopupFailed(Object code) {
    return 'Неудачный обзор ($code)';
  }

  @override
  String get walletTopupsTitle => 'Запросы сверху';

  @override
  String walletTopupCreditedOf(Object credited, Object requested) {
    return 'Кредит $credited запрашиваемого $requested';
  }

  @override
  String walletTopupReason(Object reason) {
    return 'Примечание: $reason';
  }

  @override
  String get walletTopupViewReply => 'Посмотреть ответ';

  @override
  String get walletTopupReplyUnavailable => 'Не удалось открыть ответ';

  @override
  String get walletLedgerTitle => 'История аккаунтов';

  @override
  String get walletLedgerEmpty => 'Пока нет записей';

  @override
  String get walletKindTopup => 'Сверху';

  @override
  String get walletKindCommission => 'Заказная комиссия';

  @override
  String get walletKindDelivery => 'Доставка комиссионных';

  @override
  String get walletKindReversal => 'Комиссия вернулась';

  @override
  String get walletKindAdjust => 'Корректировка';

  @override
  String get walletLocked =>
      'Ваш магазин заблокирован, потому что комиссионный аккаунт просрочен.';

  @override
  String get walletDebt =>
      'Очистите свой комиссионный аккаунт, прежде чем менять его.';

  @override
  String get handoffConfirm => 'Я сдала плату за доставку';

  @override
  String get handoffConfirmDriver => 'Я получил плату за доставку';

  @override
  String get handoffConfirmBody =>
      'Подтверждают только тогда, когда деньги переходят из рук в руки.';

  @override
  String get handoffComplain => 'Сообщить о проблеме';

  @override
  String get handoffReasonHint => 'Что пошло не так?';

  @override
  String get handoffDone => 'Спасенный';

  @override
  String get handoffComplaintSent => 'Отчет, отправленный на платформу.';

  @override
  String get handoffUnderReview =>
      'Отправлено сообщение. Платформа его пересматривает.';

  @override
  String get handoffWaitingOther =>
      'Ты подтвердила. В ожидании подтверждения с другой стороны.';

  @override
  String get handoffAwaitDriver =>
      'В ожидании вас: подтвердите, как только продавец заплатил вам плату за доставку.';

  @override
  String get handoffAwaitMerchant =>
      'Ждем вас: подтвердите, как только вы заплатили водителю плату за доставку.';

  @override
  String get handoffLoadFailed =>
      'Не удалось загрузить подтверждение оплаты доставки.';

  @override
  String get handoffErrNotFound => 'Эта запись о доставке не была найдена.';

  @override
  String get handoffErrState =>
      'Эта плата за доставку уже изменилась. Показаны последние состояния.';

  @override
  String get handoffReasonShort => 'Не менее 3 персонажей.';

  @override
  String handoffShopLabel(String shop) {
    return 'Магазин: $shop';
  }

  @override
  String get handoffScopeUnknown =>
      'Подтверждения стоимости доставки обновляются. Возвращайся через минуту.';

  @override
  String get walletAmountInvalid =>
      'Введите сумму выше нуля, например 200 или 150,50.';

  @override
  String get walletErrPending =>
      'У вас уже есть несколько запросов на пополнение. Сначала дождитесь обзора.';

  @override
  String get walletErrProof => 'Приложенное доказательство недействительно.';

  @override
  String get walletErrNoMerchant =>
      'К этому аккаунту не привязан ни один магазин.';

  @override
  String get walletAccountInstapay => 'InstaPay';

  @override
  String get walletAccountVodafone => 'Vodafone наличные';

  @override
  String get walletAccountsUnavailable =>
      'Детали оплаты недоступны. Отдохните.';

  @override
  String get walletErrKeyStore =>
      'Не удалось безопасно сохранить этот запрос на этом устройстве, поэтому ничего не было отправлено. Освободите хранилище и попробуйте еще раз.';

  @override
  String get walletPayeeCopy => 'Копия';

  @override
  String get walletPayeeCopied => 'Копирован';

  @override
  String get walletGraceNeutral =>
      'Оплатите сумму, которую вы должны держать свой магазин открытым.';

  @override
  String get merchantRemoved => 'Продавец убрали';

  @override
  String get complaintDelete => 'Исключить жалобу';

  @override
  String get complaintDeleteConfirmTitle => 'Удалить эту жалобу?';

  @override
  String get complaintDeleteConfirmBody =>
      'Жалоба и ее уведомления будут удалены навсегда. Связанный чат или санкция остаются, но больше не связаны с ним.';

  @override
  String get complaintDeleted => 'Жалоба удалена';

  @override
  String get complaintDeleteFailed =>
      'Не удалось удалить жалобу. Пожалуйста, попробуйте еще раз.';

  @override
  String get complaintStatusSaved => 'Обновленный статус';

  @override
  String get complaintNoteAdded => 'Добавлено примечание';

  @override
  String get complaintDeleteNoPermission =>
      'У вас нет разрешения на удаление этой жалобы.';

  @override
  String get complaintDecisionLabel => 'Решение для клиента';

  @override
  String get complaintDecisionHint =>
      'Клиент видит этот текст. Внутренние заметки администратора остаются частными.';

  @override
  String get complaintResolutionNote => 'Резолюция';

  @override
  String get complaintUnderReview => 'В ходе обзора';

  @override
  String get myRolesTitle => 'Ваши аккаунты';

  @override
  String get myRolesExplain =>
      'Вы можете использовать Delwaqty более чем одним способом с одним и тем же логином. Чтобы переключиться, откройте другое приложение Delwaqty и войдите с той же учетной записью.';

  @override
  String get myRolesSignInWith => 'Зарегистрируйтесь:';

  @override
  String get myRolesMainAccount => 'Это ваш основной аккаунт';

  @override
  String myRolesOpenApp(String app) {
    return 'Откройте приложение $app';
  }

  @override
  String get myRolesAppCustomer => 'Delwaqty';

  @override
  String get myRolesAppDriver => 'Delwaqty Доставка';

  @override
  String get myRolesAppProvider => 'Продавец Delwaqty';

  @override
  String myRolesOpenAppStore(String app) {
    return 'Откройте приложение $app. Ваша приборная панель магазина там.';
  }

  @override
  String get permMemberView => 'См. членов';

  @override
  String get permMemberViewTimeline => 'Увидеть историю члена';

  @override
  String get permMemberViewComplaints => 'Посмотреть жалобы одного из членов';

  @override
  String get permMemberViewDocuments => 'Посмотреть документы члена';

  @override
  String get permMemberViewLocation => 'Увидеть местоположение члена';

  @override
  String get permMemberViewChatHistory => 'Читать чат участника';

  @override
  String get permMemberWarn => 'Предупредить членов';

  @override
  String get permMemberRestrict => 'Ограничение членов';

  @override
  String get permMemberSuspend => 'Приостановить членство';

  @override
  String get permMemberModerate => 'Запросы членов ревизора';

  @override
  String get permMemberBan => 'Запретить';

  @override
  String get permMemberDelete => 'Исключить членов';

  @override
  String get permOrderView => 'См. заказы';

  @override
  String get permOrderManage => 'Управлять заказами';

  @override
  String get permOrderDispatch => 'Отправляйте заказы водителям';

  @override
  String get permOrderCancel => 'Отменить заказы';

  @override
  String get permMerchantView => 'Посмотреть Продавцы';

  @override
  String get permMerchantEdit => 'Редактировать продавцов';

  @override
  String get permMerchantApprove => 'Утвердить продавцов';

  @override
  String get permMerchantSuspend => 'Приостановить продавцов';

  @override
  String get permPharmacyLicenseApprove => 'Утвердить аптечные лицензии';

  @override
  String get permDriverView => 'Посмотреть водителей';

  @override
  String get permDriverApprove => 'Утвердить водителей';

  @override
  String get permDriverVerify => 'Проверить водителей';

  @override
  String get permDriverSuspend => 'Приостановить водителей';

  @override
  String get permOfferCreate => 'Создавать предложения';

  @override
  String get permOfferReview => 'Обзорные предложения';

  @override
  String get permOfferApprove => 'Утвердить предложения';

  @override
  String get permOfferPublish => 'Опубликовать предложения';

  @override
  String get permFinancialView => 'Посмотреть Денежные экраны';

  @override
  String get permFinancialSettlementApprove => 'Утверждать расчёты';

  @override
  String get permFinancialTopupApprove => 'Утвердить топ-апы';

  @override
  String get permFinancialWalletManage => 'Управлять кошельками';

  @override
  String get permFinancialCollect => 'Собирайте наличные';

  @override
  String get permPlatformRevenue => 'Доходы от платформы';

  @override
  String get permEscalationView => 'Посмотреть Эскалация дел';

  @override
  String get permEscalationResolve => 'Разрешение обострившихся дел';

  @override
  String get permEmergencyView => 'Смотреть Экстренные ситуации';

  @override
  String get permEmergencyAudio => 'Слушайте аварийное аудио';

  @override
  String get permAdminCreate => 'Создать Admins';

  @override
  String get permAdminAssign => 'Назначать администраторов';

  @override
  String get permAdminRoleAssign => 'Меняйте роли администратора';

  @override
  String get permAdminRegionAssign => 'Установите области администратора';

  @override
  String get permAdminSupervisorAssign =>
      'Установите, кому администратор сообщает';

  @override
  String get permAdminSuspend => 'Приостановить работу администраторов';

  @override
  String get permAnalyticsView => 'См. отчеты';

  @override
  String get permAuditLogView => 'Посмотреть журнал активности';

  @override
  String get permSettingsView => 'Посмотреть настройки';

  @override
  String get permSettingsEdit => 'Изменить настройки';

  @override
  String get permVerificationGrant => 'Дайте проверенный значок';

  @override
  String get permGroupMembers => 'Члены';

  @override
  String get permGroupOrders => 'Заказы';

  @override
  String get permGroupMerchants => 'Продавцы';

  @override
  String get permGroupDrivers => 'Водители';

  @override
  String get permGroupOffers => 'Предложения';

  @override
  String get permGroupFinance => 'Деньги';

  @override
  String get permGroupSupport => 'Поддержка и чрезвычайные ситуации';

  @override
  String get permGroupAdmins => 'Админы';

  @override
  String get permGroupPlatform => 'Отчеты и настройки';

  @override
  String permGroupCount(int granted, int total) {
    return '$granted $total on';
  }

  @override
  String get permOwnerOnlyHint =>
      'Некоторые разрешения (деньги, запреты, удаление, админ-менеджмент и другие) могут быть изменены только владельцем учетной записи.';

  @override
  String get permNeedAreaFirst =>
      'Сначала выберите эту область администратора, а затем попробуйте снова.';

  @override
  String get permNothingToRevoke =>
      'Вы не можете удалить это разрешение. Владелец установил его, или он находится за пределами вашего района.';

  @override
  String get permNotHeld =>
      'Вы можете давать только те разрешения, которые у вас есть.';

  @override
  String get permAreaOutOfScope =>
      'Эта область находится за пределами вашей области.';

  @override
  String get permNotYourAdmin => 'Этот администратор не под вами.';

  @override
  String permPartialFail(int count, String names) {
    return 'Роль была сохранена, но изменения разрешения $count не прошли: $names.';
  }

  @override
  String permGroupCountLocked(int granted, int total, int locked) {
    return '$granted $total на · только владелец $locked';
  }

  @override
  String get permStateOn => 'Включено';

  @override
  String get permStateOff => 'Выкл.';

  @override
  String get permStateOwnerOnly => 'Только владелец';

  @override
  String get permLockedReason =>
      'Изменить такое разрешение может только владелец аккаунта.';

  @override
  String get permSearchEmpty =>
      'Никакое разрешение не совпадает с вашим поиском.';

  @override
  String get permConfirmTitle => 'Дайте это разрешение?';

  @override
  String permConfirmBody(String name) {
    return '«$name» предоставляет доступ к деньгам или к управлению другими администраторами. Ты уверен?';
  }

  @override
  String get permConfirmYes => 'Да, дай сюда.';

  @override
  String permGroupAllLocked(int locked) {
    return 'Владелец $locked';
  }

  @override
  String get permDifferentScope =>
      'Это разрешение уже существует для этого администратора в другой области. Сначала удалите его там.';

  @override
  String get permStateOnOwnerOnly => 'Вкл. · только владелец';

  @override
  String get idVerificationTitle => 'Проверка удостоверений личности';

  @override
  String get idVerificationNone => 'Не представлено';

  @override
  String get idVerificationNoneSubtitle =>
      'Сфотографируйте свой ID и отправьте его';

  @override
  String get idVerificationPending => 'В ходе обзора';

  @override
  String get idVerificationPendingSubtitle => 'Мы пересматриваем ваш запрос';

  @override
  String get idVerificationVerified => 'проверенный';

  @override
  String get idVerificationVerifiedSubtitle => 'Ваш аккаунт проверен';

  @override
  String get idVerificationRejected => 'отклонено';

  @override
  String idVerificationRejectedReason(String reason) {
    return 'Отклонено: $reason';
  }

  @override
  String get idVerificationSheetIntro =>
      'Сделайте фотографию вашего национального удостоверения личности, и ваша учетная запись будет проверена.';

  @override
  String get idVerificationPickPhoto => 'Фотография ID';

  @override
  String get idVerificationRetakePhoto => 'Переснять фото';

  @override
  String get idVerificationPrivacy =>
      'Только команда администратора может видеть фотографию.';

  @override
  String get idVerificationSubmit => 'Отправить запрос';

  @override
  String get idVerificationSuccessTitle => 'Полученный запрос';

  @override
  String get idVerificationSuccessBody =>
      'Мы рассмотрим фотографию и скоро вернемся к вам.';

  @override
  String get idVerificationAlreadyPending =>
      'У вас уже есть запрос на рассмотрение';

  @override
  String get idVerificationAlreadyVerified => 'Ваш аккаунт уже проверен';

  @override
  String get idVerificationSubmitFailed =>
      'Запрос не был выполнен. Попробуйте еще раз.';

  @override
  String get idVerificationUnsupportedType =>
      'Этот тип файла не поддерживается. Выберите фотографию';

  @override
  String get idVerificationTooLarge =>
      'Файл слишком большой. Должно быть 10 Мб или меньше.';

  @override
  String get workRequestsTabApplications => 'Приложения';

  @override
  String get workRequestsTabIdVerifications =>
      'Проверка удостоверений личности';

  @override
  String get idVerificationsEmpty => 'Никаких проверочных запросов здесь';

  @override
  String get idVerificationRejectReasonHint => 'Напишите причину отказа здесь';

  @override
  String get idVerificationReasonShownToCustomer =>
      'Покупатель увидит эту причину.';

  @override
  String get driverNotOperational =>
      'Ваша учетная запись не может осуществлять доставку прямо сейчас. Контактная поддержка.';

  @override
  String get rolesMatrixTitle => 'Роли и разрешения';

  @override
  String get rolesMatrixIntro =>
      'Владелец имеет все разрешения. Другие администраторы держат набор по умолчанию для своего уровня в своем регионе и филиале, а также независимо от того, что предоставляет владелец или их руководитель. Дефолты различаются по уровню: сельский администратор получает заказы в своей деревне, центр или мухафаза админ операционного набора, поэтому столбец по умолчанию является тем, который для вашего уровня. Отказ владельца удаляет разрешение даже тогда, когда его дал бы дефолт, а грант не очищает от отказа. Сервер выполняет все это; эта страница только показывает это.';

  @override
  String get rolesMatrixColPermission => 'Разрешение';

  @override
  String get rolesMatrixColOwner => 'Владелец';

  @override
  String get rolesMatrixColAdmin => 'Дефолт для вашего уровня';

  @override
  String get rolesMatrixColGrant => 'Кто может его предоставить';

  @override
  String get rolesMatrixColYouHold => 'Держись.';

  @override
  String get rolesMatrixYouHoldYes => 'Да.';

  @override
  String get rolesMatrixYouHoldNo => 'Нет.';

  @override
  String get rolesMatrixYouHoldFailed =>
      'Ваши собственные разрешения не могут быть прочитаны, поэтому колонка, показывающая, что вы держите, скрыта.';

  @override
  String get permissionReachMemberChanged =>
      'Член изменился, пока это было открыто, так что ничего не изменилось. Откройте его снова для члена, которого вы хотели.';

  @override
  String get permissionReachReplaceEverywhere =>
      'В настоящее время это разрешение применяется везде. Добавление региона заменяет это: администратор держит его только в этом регионе, а не везде.';

  @override
  String get permissionReachReplaceFailedRestored =>
      'Грант региона не удался, поэтому всюду грант был отложен. Ничего не изменилось.';

  @override
  String get permissionReachReplaceFailedLost =>
      'Грант региона не удался, и всюду грант не удалось вернуть. Этот администратор потерял разрешение; дайте его снова.';

  @override
  String get permissionReachChanged =>
      'Эти гранты изменились, пока вы подтверждали, так что ничего не было удалено. Проверьте список и подтвердите еще раз.';

  @override
  String get rolesMatrixYes => 'Да.';

  @override
  String get rolesMatrixIfGranted => 'Только если предоставлено';

  @override
  String get rolesMatrixOwnerOnly => 'Владелец только';

  @override
  String get rolesMatrixOwnerOrSupervisor => 'Владелец или руководитель';

  @override
  String get rolesMatrixLoadFailed =>
      'Не удалось загрузить таблицу разрешений. Попробуй еще раз.';

  @override
  String get extraRolesTitle => 'Дополнительные роли приложения';

  @override
  String get extraRoleMerchant => 'продавец';

  @override
  String get extraRoleDriver => 'водитель';

  @override
  String get extraRoleDelivery => 'Курьер доставки';

  @override
  String get extraRoleProvider => 'Продавец (услуги)';

  @override
  String get extraRoleRemoveTitle => 'Удалить эту роль?';

  @override
  String get extraRoleRemoveBody =>
      'Участник больше не сможет переключиться на это приложение.';

  @override
  String get extraRoleAdded => 'Роль добавлена';

  @override
  String get extraRoleRemoved => 'Роль удалена';

  @override
  String get extraRoleRemoveConfirm => 'Удалить';

  @override
  String get permAdminCreateNotGranted =>
      'Вам нужно, чтобы владелец сначала дал вам разрешение на создание администраторов.';

  @override
  String get capEditorOpen => 'Роли и возможности';

  @override
  String get capEditorTitle => 'Роли и возможности';

  @override
  String get capEditorRolesTitle => 'Роли';

  @override
  String get capEditorCapsTitle => 'Возможности';

  @override
  String get capEditorDefaultNote =>
      'Возможности, которые поставляются с ролью администратора по умолчанию, показаны как включенные и не могут быть выключены здесь.';

  @override
  String get capEditorNotAdmin =>
      'Этот член еще не администратор. Сначала сделайте их администратором, а затем предоставьте им возможности.';

  @override
  String get capEditorNoAccess =>
      'Вы не можете видеть возможности этого члена.';

  @override
  String get capEditorLoadFailedTitle => 'Не смог загрузить возможности';

  @override
  String get capEditorLoadFailedBody =>
      'Проверьте свою связь и попробуйте еще раз.';

  @override
  String capEditorScopeArea(String area) {
    return 'Изменения касаются: $area';
  }

  @override
  String get capEditorScopeAll => 'Изменения происходят везде';

  @override
  String capEditorSave(int count) {
    return 'Сохранить изменения ($count)';
  }

  @override
  String get capEditorSaveNone => 'Никаких изменений';

  @override
  String get capEditorDiscard => 'выбрасывать';

  @override
  String get capEditorSaved => 'Обновленные возможности';

  @override
  String capEditorPartial(int failed, int total) {
    return 'В изменениях $failed от $total отказались. Остальные были спасены.';
  }

  @override
  String capEditorPending(int count) {
    return '$count не спасли';
  }

  @override
  String get capEditorLeaveTitle => 'Уехать, не спасая?';

  @override
  String get capEditorLeaveBody =>
      'Ваши несохраненные изменения будут потеряны.';

  @override
  String get capEditorLeaveYes => 'Оставить';

  @override
  String get capEditorStateDefault => 'По умолчанию';

  @override
  String get storeShareTitle => 'Поделитесь магазином';

  @override
  String get storeShareScan =>
      'Сканируйте код, чтобы открыть магазин в Delwaqty';

  @override
  String get storeShareCopyLink => 'Ссылка для копирования';

  @override
  String get storeShareCopied => 'Ссылка взята';

  @override
  String get acceptDeliveries => 'Принимать поставки';

  @override
  String get acceptingDeliveries => 'Вы принимаете новые поставки';

  @override
  String get notAcceptingDeliveries => 'Вы не принимаете новые поставки';

  @override
  String get driverApplicationTitle => 'Приложение для водителей';

  @override
  String get plateOnRegistration => 'Пластинка о регистрации';

  @override
  String get plateOnProfile => 'Табличка в профиле';

  @override
  String get plateMismatch =>
      'Тарелка на профиле не соответствует регистрационной фотографии';

  @override
  String get duplicateIdentityBanner => 'Возможен дублирующий курьер';

  @override
  String get duplicatePhoneMatches =>
      'У другого курьера такой же номер телефона.';

  @override
  String get duplicateNationalIdMatches =>
      'У другого курьера такой же национальный паспорт.';

  @override
  String get identityReviewTitle => 'Идентификация';

  @override
  String get nationalIdHint => '14 цифр, набранных с фотографии';

  @override
  String get nationalIdInvalid =>
      'Национальный идентификатор должен быть 14 цифр';

  @override
  String get nationalIdRequired =>
      'Запись национального идентификационного номера перед утверждением';

  @override
  String get identityDocumentMissing =>
      'Нет документа, удостоверяющего личность в файле';

  @override
  String get duplicateNationalId =>
      'Это национальное удостоверение уже принадлежит другому курьеру';

  @override
  String get duplicateIdentity =>
      'У другого курьера уже есть этот телефон или национальное удостоверение личности';

  @override
  String get identityOnFile => 'Документ, удостоверяющий личность';

  @override
  String get identityGraceUntil => 'Идентичность до тех пор, пока';

  @override
  String get identitySuspended =>
      'Новые предложения прекращаются до тех пор, пока личность не будет утверждена.';

  @override
  String get backgroundCheckTitle => 'Справочная проверка';

  @override
  String get backgroundCheckNotChecked => 'Не проверено';

  @override
  String get backgroundCheckInProgress => 'В процессе';

  @override
  String get backgroundCheckClean => 'Проверено - чисто';

  @override
  String get backgroundCheckNotClean => 'Проверено - не ясно';

  @override
  String get backgroundCheckRecord => 'Проверка данных';

  @override
  String get backgroundCheckStatus => 'Результат';

  @override
  String get backgroundCheckNote => 'Замечание';

  @override
  String get backgroundNoteMissing =>
      'Требуется примечание для проверки биографии';

  @override
  String get rejectReasonMissing => 'Требуется причина для отклонения';

  @override
  String get insuranceExpires => 'Истекает';

  @override
  String get insuranceExpired => 'Страхование истекло';

  @override
  String get readyToApproveHint => 'В заявке отсутствуют необходимые документы';

  @override
  String get activeVehicleRequired => 'Требуется активный автомобиль';

  @override
  String get driverNotFound => 'Курьер не найден';

  @override
  String get noPermission => 'У вас нет разрешения на это';

  @override
  String get backgroundStatusInvalid =>
      'Выберите действительный результат проверки фона';

  @override
  String get notRecorded => 'Не записано';

  @override
  String get rereviewRequired => 'Требуется повторное рассмотрение';

  @override
  String get expiryRequired =>
      'Установить срок действия документа до его утверждения';

  @override
  String get plateShared => 'Эта тарелка также на другой капитанской машине.';

  @override
  String get documentExpiryMissing => 'Никаких сроков давности';

  @override
  String get offersOnHold =>
      'Добавить номер телефона или обновить документ, чтобы включить предложения обратно';

  @override
  String get addPhoneNumber => 'Добавить номер телефона';

  @override
  String get renewDocument => 'Обновленный документ';

  @override
  String get setExpiryDate => 'Установить срок годности';

  @override
  String get missingDocuments => 'Пропавшие документы';

  @override
  String homeMoreCategories(int count) {
    return '+$count';
  }

  @override
  String get customerRefusedAction => 'Клиент отказался от доставки';

  @override
  String get customerRefusedTitle => 'Клиент отказался от доставки';

  @override
  String get customerRefusedBody =>
      'Клиент не будет принимать заказ. Плата за доставку остается с ними, остальное возвращается, и платформа платит вам плату за доставку.';

  @override
  String get customerRefusedNoteHint =>
      'Примечание (необязательно, до 300 символов)';

  @override
  String get customerRefusedRecorded =>
      'Записано. Плата за доставку засчитывается за вас, и платформа платит ее.';

  @override
  String get customerRefusedAlready =>
      'Об этом отказе уже сообщалось. Больше ничего не было сделано.';

  @override
  String get customerRefusedFeeHeld =>
      'Сообщаю. Ваша плата за доставку удерживается до принятия решения, поэтому она еще не засчитана для вас.';

  @override
  String get customerRefusedDeliveryProven =>
      'Клиент сканировал код доставки, поэтому заказ считается доставленным. Об отказе не сообщается.';

  @override
  String get customerRefusedFailed =>
      'Не удалось зафиксировать отказ. Попробуй еще раз.';

  @override
  String get insInsuranceIsStoppedRightNow =>
      'Страхование прекращается прямо сейчас.';

  @override
  String get insTheAmountIsNotValid => 'Сумма не действительна.';

  @override
  String get insAddTheTransferScreenshotFirst =>
      'Сначала добавьте скриншот передачи.';

  @override
  String get insTheTransferImageWasNot =>
      'Трансферное изображение не было принято. Загрузите его снова.';

  @override
  String get insTheAmountIsBelowThe => 'Сумма ниже минимальной страховки.';

  @override
  String get insYouHaveTooManyTop =>
      'У вас слишком много запросов на пополнение все еще находится на рассмотрении. Подождите, пока они закончат.';

  @override
  String get insThereIsNoFreeBalance => 'Свободного баланса не существует.';

  @override
  String get insYouAlreadyHaveASettlement =>
      'У вас уже есть запрос на расчёт на рассмотрении.';

  @override
  String get insEnterTheAccountNumberThe =>
      'Введите номер аккаунта, на который должны пойти деньги.';

  @override
  String get insTheTimeYouPickedHas => 'Время, которое вы выбрали, уже прошло.';

  @override
  String get insTheHalfHourForEditing =>
      'Полчаса на редактирование закончились.';

  @override
  String get insThisOrderHasNoCaptain => 'У этого заказа пока нет курьера.';

  @override
  String get insThisOrderIsInsideA =>
      'Этот заказ находится внутри партии. Примите его с экрана партии.';

  @override
  String get insNotAMerchant => 'Этот аккаунт не принадлежит продавцу.';

  @override
  String get insNotACaptain => 'Этот аккаунт не принадлежит курьеру.';

  @override
  String get insTheOrderChangedRefreshThe => 'Заказ изменился. Обновите экран.';

  @override
  String get insSomethingWentWrongTryAgain =>
      'Что-то пошло не так. Попробуй еще раз.';

  @override
  String get insCaptain => 'Курьер';

  @override
  String get insMerchant => 'продавец';

  @override
  String get insCancel => 'отменять';

  @override
  String get insConfirm => 'Подтвердите';

  @override
  String get insInsuranceManagement => 'Управление страхованием';

  @override
  String get insTryAgain => 'Попробуйте еще раз.';

  @override
  String get insInsuranceIsOn => 'Страхование продолжается';

  @override
  String get insStoppedBalancesStillOut =>
      'Страхование прекращается (балансы по-прежнему могут быть сняты путем расчетов)';

  @override
  String insCaptainsMoneyEgpMerchantsMoney(String p1, String p2) {
    return 'Деньги курьеров: $p1 EGP · Деньги продавцов: $p2 EGP';
  }

  @override
  String get insTopUpRequests => 'Запросы сверху';

  @override
  String get insOnlyTheOwnerCanApprove =>
      'Одобрить топ-апы может только владелец.';

  @override
  String insPartyLine(String p1, String p2, String p3) {
    return '$p1 $p2 · $p3 EGP';
  }

  @override
  String insReferenceNumber(String p1) {
    return 'Справочный номер: $p1';
  }

  @override
  String get insTopUpApproved => 'Верхний утвержден.';

  @override
  String get insRejectTopUp => 'Отклонить пополнение';

  @override
  String get insReason => 'Причина';

  @override
  String get insTopUpRejected => 'Пополнение отклонено.';

  @override
  String get insSettlementRequests => 'Запросы на расчёт';

  @override
  String insAccountRequestedTime(String p1, String p2) {
    return 'Источник: $p1\nЗапрошенное время: $p2';
  }

  @override
  String get insApproveSettlement => 'Утвердить расчёт';

  @override
  String get insTransferTimeForExampleToday =>
      'Перенос времени (например: сегодня после полуденной молитвы)';

  @override
  String get insSettlementApproved => 'Расчёт утверждён.';

  @override
  String get insPostponeSettlement => 'Отложить расчёт';

  @override
  String get insReasonForPostponing => 'Причины отсрочки';

  @override
  String get insSettlementPostponed => 'Расчёт отложен.';

  @override
  String get insTransfersWaiting => 'Трансферы в ожидании';

  @override
  String insAccountPromisedTime(String p1, String p2) {
    return 'Источник: $p1\nОбещанное время: $p2';
  }

  @override
  String get insTransferRecorded => 'Трансфер записан.';

  @override
  String get insRejectTransfer => 'Отклонить передачу';

  @override
  String get insTransferRejected => 'Передача отклонена.';

  @override
  String get insOrdersWithoutFullCover14 =>
      'Заказы без полного покрытия (14 дней)';

  @override
  String insOrdersShortByEgp(String p1, String p2) {
    return 'Заказы $p1 · короткие $p2 EGP';
  }

  @override
  String get insCaptainInsurance => 'Капитанская страховка';

  @override
  String get insShopInsurance => 'Магазин страхования';

  @override
  String get insInsurance => 'Страхование';

  @override
  String insBalanceEgp(String p1) {
    return 'Баланс $p1 EGP';
  }

  @override
  String insStoppedYourBalanceIsEgp(String p1) {
    return 'Остановился. Ваш баланс - $p1 EGP, и вы можете снять его.';
  }

  @override
  String insMoneyEgp(String p1) {
    return '$p1 EGP';
  }

  @override
  String get insTopUp => 'Сверху';

  @override
  String get insWithdrawal => 'Снятие';

  @override
  String get insHeldForAnOrder => 'Проводится по заказу';

  @override
  String get insHoldReleased => 'Холд выпустили';

  @override
  String get insGuaranteePaidToTheMerchant => 'Гарантия, выплаченная торговцу';

  @override
  String get insRefundToACustomer => 'Возврат клиенту';

  @override
  String get insSettlement => 'Расчёт';

  @override
  String get insUnderReview => 'В ходе обзора';

  @override
  String get insApproved => 'Утвержденный';

  @override
  String get insRejected => 'отклонено';

  @override
  String get insTransferred => 'переданный';

  @override
  String get insPostponed => 'Отложенный';

  @override
  String get insEnterAValidAmount => 'Введите действительную сумму.';

  @override
  String get insAttachTheTransferImageFirst =>
      'Сначала прикрепите передаточное изображение.';

  @override
  String get insTheTopUpRequestWas =>
      'Запрос сверху был отправлен. После пересмотра баланс увеличивается.';

  @override
  String get insSettlementRequestTitle => 'Запрос на расчёт';

  @override
  String insAmountLine(String p1) {
    return 'Количество: $p1';
  }

  @override
  String get insAccountNumberForTheTransfer => 'Номер аккаунта для передачи';

  @override
  String get insNow => 'Теперь';

  @override
  String get insTomorrow => 'Завтра';

  @override
  String get insAnotherDay => 'Еще один день';

  @override
  String get insContinue => 'Продолжать';

  @override
  String get insConfirmTheNumber => 'Подтвердите номер';

  @override
  String insTheMoneyWillBeSent(String p1) {
    return 'Деньги будут отправлены именно на этот номер:\n$p1\nЭто правильно?';
  }

  @override
  String get insFinalConfirmation => 'окончательное подтверждение';

  @override
  String insYouAreAskingToSettle(String p1) {
    return 'Вы запрашиваете расчёт $p1. После перевода у вас есть льготный период для повторного пополнения, иначе аккаунт остановится.';
  }

  @override
  String get insTheSettlementRequestWasSent =>
      'Запрос на расчёт отправлен. Номер можно изменить в течение получаса.';

  @override
  String get insNo => 'Нет.';

  @override
  String get insYes => 'Да.';

  @override
  String get insEditAccountNumber => 'Редактировать номер аккаунта';

  @override
  String get insSave => 'Спасти';

  @override
  String get insTheNumberWasUpdated => 'Номер был обновлен.';

  @override
  String get insThisServiceIsNotAvailable =>
      'На данный момент эта услуга не доступна.';

  @override
  String get insStoppedBanner =>
      'Страхование прекращается прямо сейчас. Ваши деньги в безопасности, и вы можете запросить урегулирование, чтобы снять его. Там нет пополнения или нового покрытия, пока он не запустится снова.';

  @override
  String get insInsuranceBalance => 'Страховой баланс';

  @override
  String insHeldForActiveOrders(String p1) {
    return 'Действующие заказы: $p1';
  }

  @override
  String insFreeForNewOrders(String p1) {
    return 'Бесплатно для новых заказов: $p1';
  }

  @override
  String insMinimum(String p1) {
    return 'Минимум: $p1';
  }

  @override
  String get insBelowMinimumCaptain =>
      'Ваш баланс ниже минимального. Вверх, чтобы принимать денежные заказы.';

  @override
  String get insBelowMinimumMerchant =>
      'Ваш баланс ниже минимального. Наверху, чтобы продолжать страховку.';

  @override
  String get insAfterTheLastSettlementThe =>
      'После последнего расчёта льготный период пополнения истёк. Пополните до минимума.';

  @override
  String get insTopUpInsurance => 'Сверху страховка';

  @override
  String get insInstapay => 'InstaPay';

  @override
  String get insVodafoneCash => 'Vodafone наличные';

  @override
  String get insSendTheAmountToOne =>
      'Отправьте сумму на одну из этих учетных записей и загрузите скриншот перевода. Баланс повышается после того, как владелец его пересматривает.';

  @override
  String get insAmountEgp => 'Сумма (EGP)';

  @override
  String get insReferenceNumberOptional => 'Справочный номер (факультативно)';

  @override
  String get insAddTheTransferScreenshot => 'Добавить трансферный скриншот';

  @override
  String insScreenshotAdded(String p1) {
    return 'Скриншот добавлен: $p1';
  }

  @override
  String get insSendTheTopUpRequest => 'Отправить запрос top-up';

  @override
  String get insWithdrawBalance => 'Баланс вывода средств';

  @override
  String get insYouCanRequestASettlement =>
      'Вы можете запросить расчёт свободного баланса. Владелец рассматривает его и назначает время перевода.';

  @override
  String get insRequestASettlement => 'Запросить расчёт';

  @override
  String insSettlementRequestAmount(String p1) {
    return 'Запрос на расчёт $p1';
  }

  @override
  String get insEditTheNumber => 'Редактировать номер';

  @override
  String get insTransfers => 'Переводы';

  @override
  String get insOrdersDeliveredToYouWithout =>
      'Заказы, доставленные вам без полного покрытия';

  @override
  String insShortBy(String p1) {
    return 'Исполнитель: $p1';
  }

  @override
  String insFromGoodsValue(String p1, String p2) {
    return '$p1 · $p2';
  }

  @override
  String get insActivity => 'Деятельность';

  @override
  String get insNoActivityYet => 'Никакой активности.';

  @override
  String get insAcceptedTheShortfallIsOn =>
      'Принято. Недостаток на вас, если курьер доставит меньше.';

  @override
  String get insCaptainCoverIncomplete =>
      'Страховка курьера не покрывает весь заказ';

  @override
  String insCoverLine(String p1, String p2, String p3) {
    return 'Охватывает $p1 $p2 EGP. Скриншоты $p3 EGP.';
  }

  @override
  String get insYouAcceptedThisDifference => 'Вы приняли эту разницу.';

  @override
  String get insAcceptAndCarryTheDifference =>
      'Принимайте и переносите разницу';

  @override
  String pswitchTurnOnQuestion(String p1) {
    return 'Включите $p1?';
  }

  @override
  String pswitchStopQuestion(String p1) {
    return 'Остановить $p1?';
  }

  @override
  String get pswitchReasonRequired => 'Причина (обязательно)';

  @override
  String get pswitchTurnOnAction => 'Включай';

  @override
  String get pswitchStopAction => 'Стоп!';

  @override
  String pswitchCaptainsHoldEgp(String p1, String p2) {
    return 'Курьеры $p1 удерживают $p2 EGP';
  }

  @override
  String pswitchMerchantsHoldEgp(String p1, String p2) {
    return 'Продавцы $p1 владеют $p2 EGP';
  }

  @override
  String get pswitchPeopleStillHoldMoneyInside =>
      'Люди все еще держат деньги внутри этой службы.';

  @override
  String pswitchIfYouStopItTheir(String p1) {
    return '$p1\n\nЕсли вы остановите его: их кошелёк исчезнет из приложения, пополнения и нового покрытия не будет. Их деньги не тронуты, каждый из них по-прежнему может открыть кошелёк, запросить расчёт и вывести баланс.\n\nПродолжить остановку?';
  }

  @override
  String get pswitchNoKeepItRunning => 'Нет, продолжай в том же духе.';

  @override
  String pswitchStopNamed(String p1) {
    return 'Остановить $p1';
  }

  @override
  String pswitchTurnedOnDone(String p1) {
    return '$p1 перевернулся';
  }

  @override
  String pswitchStoppedDone(String p1) {
    return '$p1 остановился';
  }

  @override
  String get pswitchNothingChangedTryAgain =>
      'Ничего не изменилось. Попробуй еще раз.';

  @override
  String pswitchLastChange(String p1, String p2) {
    return 'Последнее изменение: $p1, $p2';
  }

  @override
  String get pswitchPlatformSwitches => 'Переключатели платформы';

  @override
  String get pswitchRefresh => 'освежить';

  @override
  String get pswitchCouldNotLoadTheSwitches =>
      'Не удалось загрузить переключатели';

  @override
  String get pswitchOn => 'Включено';

  @override
  String get pswitchStopped => 'Остановлено';

  @override
  String pswitchWhenOn(String p1) {
    return 'Когда: $p1';
  }

  @override
  String pswitchWhenStopped(String p1) {
    return 'Когда остановились: $p1';
  }

  @override
  String pswitchMoneyHeldRightNowEgp(String p1, String p2) {
    return 'Деньги хранятся сейчас: $p1 EGP на аккаунтах $p2';
  }

  @override
  String get denialCardTitle => 'Отказано в разрешениях';

  @override
  String get denialCardEmpty =>
      'В разрешении этого администратора не отказано.';

  @override
  String get denialDeny => 'Отказать в разрешении';

  @override
  String get denialDenyTitle => 'Отказать в разрешении';

  @override
  String get denialDenied => 'Разрешение отказано.';

  @override
  String get denialLift => 'подъемник';

  @override
  String get denialLiftTitle => 'Поднять отрицание';

  @override
  String denialLiftBody(String permission) {
    return 'Отказ $permission от этого администратора будет снят. Продолжай?';
  }

  @override
  String get denialLifted => 'Отрицание снято.';

  @override
  String get denialReasonLabel => 'Причина';

  @override
  String get denialReasonHelper =>
      'Напишите, почему, чтобы решение было понято позже.';

  @override
  String get denialPermissionLabel => 'Разрешение';

  @override
  String get denialReplaced =>
      'Более новый отказ существует для того же разрешения. Просмотрите его и поднимите снова.';

  @override
  String get denialNotIdentified =>
      'Отрицание, которое вы поднимаете, не идентифицировано. Откройте экран еще раз.';

  @override
  String get denialOwnerCannotBeDenied =>
      'В разрешении собственнику отказать нельзя.';

  @override
  String get denialUnknownPermission => 'Этого разрешения не существует.';

  @override
  String get appointmentCardTitle => 'Права назначения';

  @override
  String get appointmentCardEmpty =>
      'У этого администратора нет прав на назначение.';

  @override
  String get appointmentGrant => 'Предоставить право';

  @override
  String get appointmentGrantTitle => 'Предоставить право на назначение';

  @override
  String get appointmentGranted => 'Право предоставлено.';

  @override
  String get appointmentRevokePathMissing =>
      'Этот сервер еще не может записаться на прием, поэтому его предоставление будет необратимым. Сначала обновите сервер.';

  @override
  String get appointmentRevoke => 'отозвать';

  @override
  String get appointmentRevokeTitle => 'Отменить право на назначение';

  @override
  String appointmentRevokeBody(String permission, String region) {
    return 'Право на $permission для $region будет отозвано у этого администратора. Продолжай?';
  }

  @override
  String get appointmentRevoked => 'Право отменено.';

  @override
  String get appointmentAllRegions => 'Каждый регион';

  @override
  String get appointmentUnknownRegion => 'Неизвестный регион';

  @override
  String get appointmentGrantChanged =>
      'Этот грант был заменен с тех пор, как вы его открыли. Список был обновлен; проверьте его, прежде чем снова отозвать.';

  @override
  String get ownerCheckFailed =>
      'Не удалось проверить, является ли это аккаунтом владельца.';

  @override
  String get appointmentChooseRegion => 'Выберите регион';

  @override
  String get appointmentRightLabel => 'Правильно.';

  @override
  String get appointmentNoSuchRight => 'Это право уже ушло.';

  @override
  String get posCustomersTitle => 'Клиенты и долги';

  @override
  String get posCustomersEmpty => 'Клиентов пока нет. Добавьте первый ниже.';

  @override
  String get posCustomersSearchHint => 'Поиск по имени или телефону';

  @override
  String get posCustomerNew => 'Новый клиент';

  @override
  String get posCustomerSaved => 'Клиент спасен';

  @override
  String get posCustomerOwes => 'присяга';

  @override
  String get posCustomerTotalOutstanding => 'Полный выдающийся';

  @override
  String get posDebtLedgerTitle => 'Деятельность по аккаунтам';

  @override
  String get posDebtEmpty => 'На этом аккаунте пока нет активности';

  @override
  String get posDebtCharge => 'В кредит';

  @override
  String get posDebtPayment => 'Оплата';

  @override
  String get posDebtReversal => 'разворот';

  @override
  String get posCustomerErrorGeneric =>
      'Не удалось загрузить клиентов. Попробуй еще раз.';

  @override
  String get posCustomerErrorSave =>
      'Не удалось спасти клиента. Попробуй еще раз.';

  @override
  String get posCustomerErrorNoShop =>
      'Ни один магазин не связан с вашим аккаунтом.';

  @override
  String get posCustomerErrorForbidden =>
      'Экран для клиентов и долгов предназначен для владельца магазина.';

  @override
  String payoutErrorOverRequestLimit(String amount) {
    return 'Запрос на выплату может быть максимум $amount.';
  }

  @override
  String payoutErrorOverDailyLimit(String limit, String remaining) {
    return 'Сегодняшние выплаты пройдут $limit. Сегодня у вас остался $remaining.';
  }

  @override
  String adminPayoutCapsLine(String perRequest, String perDay) {
    return 'Лимит: $perRequest за запрос, $perDay за сутки.';
  }

  @override
  String get supplyReceiptsTotalLabel => 'Всего получено';

  @override
  String get supplyReceiptsTotalNote =>
      'Вычисленные из квитанций во время чтения, а не сохраненный баланс';

  @override
  String get supplyReceiptsRangeToday => 'Сегодня';

  @override
  String get supplyReceiptsRangeMonth => 'В этом месяце';

  @override
  String get supplyReceiptsRangeAll => 'Все';

  @override
  String get supplyReceiptsFresh => 'До настоящего времени';

  @override
  String get supplyReceiptsStale => 'Устаревший';

  @override
  String supplyReceiptsLastSync(String when) {
    return 'Синхронизация: $when';
  }

  @override
  String get supplyReceiptsSection => 'Квитанции';

  @override
  String supplyReceiptsCount(int count) {
    return 'Квитанции $count';
  }

  @override
  String get supplyReceiptsEmptyTitle => 'Никаких квитанций в этот период';

  @override
  String get supplyReceiptsEmptyBody =>
      'Денег в этот период пока не поступало. Это не означает, что продаж не было — только то, что квитанция еще не была зарегистрирована.';

  @override
  String supplyReceiptsOrderRef(String ref) {
    return 'Оригинал #$ref';
  }

  @override
  String supplyReceiptsInvoiceRef(String ref) {
    return 'Счет #$ref';
  }

  @override
  String get supplyReceiptsNoReference => 'Нет ссылки';

  @override
  String supplyReceiptsReference(String ref) {
    return 'Источник: $ref';
  }

  @override
  String get supplyReceiptsWithCaptain => 'Все еще с курьером';

  @override
  String get supplyReceiptsCaptainTotal => 'Все еще с курьером';

  @override
  String get supplyReceiptsWithCaptainNote =>
      'Доставка еще не оплачена курьеру. Подтвердите, как только вы заплатите.';

  @override
  String get supplyReceiptsDriverHeading =>
      'Плата за доставку все еще из-за вас';

  @override
  String get supplyReceiptsDriverNote =>
      'Плата за доставку, которую вы еще не заплатили в магазине. Подтвердите, как только получите их.';

  @override
  String get supplyReceiptsMethodVodafoneCash => 'Vodafone наличные';

  @override
  String get supplyReceiptsTotalMixed =>
      'Этот период имеет более одной валюты, поэтому нет единой суммы.';

  @override
  String get supplyReceiptsRangeFailed =>
      'Не смог прочесть квитанции этого периода. Это не то же самое, что не приехать.';

  @override
  String get supplyReceiptsRefreshFailed =>
      'Последнее обновление провалилось. То, что вы видите, является последним успешным чтением.';

  @override
  String get supplyReceiptsAmountUnspecified => 'Не указано';

  @override
  String get supplyReceiptsPayerCounter => 'Кассир';

  @override
  String supplyReceiptsCaptainName(String name) {
    return 'Курьер $name';
  }

  @override
  String get adminPayoutCapsUnknown =>
      'Ограничение выплат читать не удалось, поэтому лимит на это утверждение неизвестен.';

  @override
  String get reversalReasonRequired => 'Обратная причина (обязательно)';

  @override
  String get reversalReasonHint =>
      'Что изменилось после отказа? Это зафиксировано в ходе аудита.';

  @override
  String get remittanceExtNoPendingRequest =>
      'Отсутствует ожидающий запрос на продление этого обязательства. Показаны последние состояния.';

  @override
  String get remittanceExtOverdueRefusal =>
      'Крайний срок уже пройден, поэтому продление уже невозможно. Отправьте деньги в магазин как можно скорее.';

  @override
  String get remittanceExtAlreadyRequestedToday =>
      'Вы уже запросили продление сегодня. Один запрос в день.';

  @override
  String get remittanceExtNotFound =>
      'Это обязательство не было найдено или не является вашим. Показаны последние состояния.';

  @override
  String get remittanceExtInvalidState =>
      'Это обязательство закрыто или уже изменено. Показаны последние состояния.';

  @override
  String get remittanceExtNotMerchant =>
      'Только владелец магазина может предоставить продление.';

  @override
  String get remittanceExtNotDriver =>
      'Продление может запросить только аккаунт курьера.';

  @override
  String get remittanceExtUnauthenticated => 'Зарегистрируйтесь и повторите.';

  @override
  String get remittanceExtFailed =>
      'Что-то пошло не так и просьба не была выполнена. Возвращайся.';

  @override
  String remittanceDueOverdue(String due) {
    return 'Был должен $due и просрочен';
  }

  @override
  String remittanceDueBy(String due) {
    return 'Скачать $due';
  }

  @override
  String remittanceDueByMinutes(String due, int minutes) {
    return 'Сдать $due · $minutes минут осталось';
  }

  @override
  String get remittanceExtGrantConfirmTitle => 'Предоставить еще один час?';

  @override
  String get remittanceExtRequestConfirmTitle =>
      'Попросите у магазина еще один час?';

  @override
  String get remittanceExtGrantConfirmBody =>
      'Курьер получает один лишний час на срок передачи денег. Новый срок покажется здесь после того, как вы его предоставите.';

  @override
  String get remittanceExtRequestConfirmBody =>
      'Магазин принимает решение, и крайний срок не проходит без его согласования. Один запрос в день, и только до истечения срока.';

  @override
  String get remittanceExtGranted => 'Продлен на один час. Новый срок ниже.';

  @override
  String get remittanceExtRequestSent =>
      'Запрос отправлен в магазин. Крайний срок остается таким, как есть, пока он не будет утвержден.';

  @override
  String get remittanceObligationsLoadFailed =>
      'Не удалось загрузить обязательства по передаче денежных средств.';

  @override
  String get remittanceCashWithCaptain => 'Наличные с курьером';

  @override
  String get remittanceCashToHandShop =>
      'Денежные средства, чтобы передать в магазин';

  @override
  String get remittanceCashMerchantHint =>
      'Курьер отдает деньги в течение двух часов. Если он попросит еще один час, вы предоставите его здесь до истечения срока.';

  @override
  String get remittanceCashDriverHint =>
      'Отдайте наличные в магазин в течение двух часов. Если вам нужен еще один час, спросите в магазине до истечения срока.';

  @override
  String remittanceCaptainName(String name) {
    return 'Исполнитель: $name';
  }

  @override
  String remittanceShopName(String name) {
    return 'Магазин: $name';
  }

  @override
  String get remittanceOverdueMerchant =>
      'Срок истек, поэтому продление невозможно. Курьер не получит никакой новой работы, пока не передаст деньги.';

  @override
  String get remittanceOverdueDriver =>
      'Срок истек, поэтому продление невозможно. Отдайте деньги в магазин, чтобы снова взять работу.';

  @override
  String get remittanceExtNotRequested =>
      'Курьер не просил о продлении этого обязательства.';

  @override
  String get remittanceExtWaitingShop =>
      'Продление заказа, ожидание магазина. Крайний срок остается таким, как есть, пока он не будет утвержден.';

  @override
  String get remittanceExtCaptainAsked =>
      'Курьер попросил еще один час на этот срок.';

  @override
  String get remittanceExtGrantButton => 'Предоставить еще один час';

  @override
  String get remittanceExtRequestButton => 'Попросите у магазина еще один час';

  @override
  String get remittanceQrTitle => 'Отдайте наличные торговцу';

  @override
  String get remittanceScanHint =>
      'Сканируйте QR, который продавец показывает после подсчета наличных, или введите код. Это сканирование - то, что закрывает ваши обязательства.';

  @override
  String get remittanceEnterCode => 'Код денежных переводов';

  @override
  String get remittanceSuccess =>
      'Денежные средства переданы, а обязательство закрыто.';

  @override
  String get remittanceTokenInvalid =>
      'Этот код недействителен. Попросите продавца показать новый QR.';

  @override
  String get remittanceTokenExpired =>
      'Срок действия QR истек. Попросите продавца показать новый.';

  @override
  String get remittanceNoObligations =>
      'Нет никаких открытых денежных обязательств, чтобы урегулировать прямо сейчас.';

  @override
  String get remittanceAmountTooHigh =>
      'Это больше, чем открытое обязательство. Расскажи про продавца.';

  @override
  String get remittanceNotDriver =>
      'Этот аккаунт не является аккаунтом курьера.';

  @override
  String get remittanceMerchantTitle => 'Получить наличные от курьера';

  @override
  String get remittanceAmountHint =>
      'Подсчитайте деньги, которые курьер передал, введите фактическую сумму, а затем покажите ему QR для сканирования.';

  @override
  String get remittanceCreateQr => 'Создать денежный перевод QR';

  @override
  String get remittanceQrValidHint =>
      'QR действителен в течение 10 минут и одноразовый.';

  @override
  String get pickupQrTitle => 'Пикап QR для магазина';

  @override
  String get pickupQrShow => 'Показать пикап QR в магазине';

  @override
  String get pickupQrCreate => 'Создать пикап QR';

  @override
  String get pickupQrHint =>
      'Покажите этот QR в магазине. Кассир или продавец из приложения продавца сканирует его, и доставка начинается.';

  @override
  String get pickupQrValidHint =>
      'QR действителен в течение 5 минут и одноразовый.';

  @override
  String get pickupQrNotReady => 'Заказ еще не готов к пикапу.';

  @override
  String get pickupQrNotYours => 'Эта доставка не предназначена для вас.';

  @override
  String get pickupQrNoRide => 'Активная доставка не начинается прямо сейчас.';

  @override
  String get pickupQrSuspended =>
      'Ваша учетная запись приостановлена прямо сейчас, поэтому эта доставка не может начаться.';

  @override
  String get pickupQrUseCashierScan =>
      'В этом магазине доставка начинается, когда магазин сканирует ваш пикап QR, в кассе или из приложения продавца. Покажите QR магазину.';

  @override
  String get pickupQrOrderNotFound => 'Заказ на эту доставку не был найден.';

  @override
  String pickupQrExpiresIn(String time) {
    return 'QR истекает в $time';
  }

  @override
  String get pickupQrExpired =>
      'Срок действия QR истек. Создайте новый и покажите его в магазине.';

  @override
  String get pickupQrStarted => 'Доставка началась.';

  @override
  String get merchantScanCaptainQr => 'Сканирование курьера QR';

  @override
  String get merchantScanCaptainQrTitle => 'Сканирование пикапа курьера QR';

  @override
  String get merchantScanCaptainQrAim =>
      'Наведите камеру на QR на телефон курьера.';

  @override
  String get merchantScanCaptainQrManual => 'Код в соответствии с QR курьера';

  @override
  String get merchantPickupStarted =>
      'Доставка началась. Заказ выдан на доставку.';

  @override
  String get merchantPickupNotFound =>
      'Этот заказ не является одним из заказов вашего магазина. Обновите список и попробуйте еще раз.';

  @override
  String get merchantPickupNotAllowed =>
      'Этот аккаунт не может передавать заказы капитанам в этом магазине.';

  @override
  String get merchantPickupTokenInvalid =>
      'Этот QR не действителен. Попросите курьера показать новый QR и сканировать его снова.';

  @override
  String get merchantPickupTokenUsed =>
      'Этот QR уже использовался. Обновите список, чтобы увидеть статус заказа.';

  @override
  String get merchantPickupTokenExpired =>
      'Срок действия QR истек. Попросите курьера показать новый и отсканировать его немедленно.';

  @override
  String get merchantPickupTokenOrderMismatch =>
      'Это QR для другого заказа. Откройте правильный заказ и сканируйте QR его курьера.';

  @override
  String get merchantPickupCaptainMismatch =>
      'Курьер, показывающий этот QR, не является курьером, назначенным на этот заказ.';

  @override
  String get merchantPickupRideNotReady =>
      'Поездка курьера не может начаться прямо сейчас. Подождите, пока приедет курьер, а потом снова сканируйте.';

  @override
  String get merchantPickupOrderNotReady =>
      'Заказ пока не готов к отъезду. Начните готовить его сначала, затем сканируйте QR курьера.';

  @override
  String get merchantPickupPriceNotAgreed =>
      'Курьер до сих пор не принял цену доставки. Дождитесь принятия, затем сканируйте.';

  @override
  String get merchantPickupCaptainSuspended =>
      'Аккаунт этого курьера приостановлен, поэтому доставка не может начаться. Заказ остается с вами.';

  @override
  String get merchantPickupUseCashier =>
      'Этот магазин начинает поставки в кассе. Вместо этого сканируйте QR курьера по кассовой программе.';

  @override
  String get pharmacyLicenseTitle => 'Фармацевтическая лицензия';

  @override
  String get pharmacyLicenseOpen => 'Фармацевтическая лицензия';

  @override
  String get pharmacyLicenseIntro =>
      'Только аптека с утвержденным лицензионным доказательством может продавать лекарство или использовать кассу для него. Предоставьте свое доказательство лицензии здесь; одобрение открывает ворота, и отказ говорит вам, почему.';

  @override
  String get pharmacyLicenseStatusNone => 'Доказательства пока не представлены';

  @override
  String get pharmacyLicenseStatusSubmitted => 'В ходе обзора';

  @override
  String get pharmacyLicenseStatusApproved => 'Утвержденный';

  @override
  String get pharmacyLicenseStatusRevoked => 'отозванный';

  @override
  String get pharmacyLicenseStatusRejected =>
      'Отклонено — представить новое доказательство';

  @override
  String get pharmacyLicenseStatusExpired =>
      'Исчезнувший — представить новое доказательство';

  @override
  String get pharmacyLicenseStatusInactive =>
      'Одобрение не вступает в силу прямо сейчас - представьте новое доказательство';

  @override
  String get pharmacyLicenseNumber => 'Номер лицензии';

  @override
  String pharmacyLicenseNumberValue(String number) {
    return 'Номер лицензии: $number';
  }

  @override
  String pharmacyLicenseExpiresOn(String date) {
    return 'Истекает $date';
  }

  @override
  String pharmacyLicenseReason(String reason) {
    return 'Причина: $reason';
  }

  @override
  String get pharmacyLicensePickProof =>
      'Выберите файл доказательства лицензии';

  @override
  String get pharmacyLicensePickProofFirst =>
      'Введите номер лицензии и выберите файл доказательства первым';

  @override
  String get pharmacyLicenseSubmit => 'Представление для обзора';

  @override
  String get pharmacyLicenseSubmitted =>
      'Доказательство, представленное на рассмотрение';

  @override
  String get pharmacyLicenseSubmitConfirmTitle => 'Обзор перед отправкой';

  @override
  String pharmacyLicenseSubmitConfirmFile(String file) {
    return 'Источник: $file';
  }

  @override
  String get pharmacyLicenseSubmitConfirmBody =>
      'Они будут направлены на рецензирование. Конечно?';

  @override
  String get pharmacyLicenseViewProof => 'Просмотр доказательств';

  @override
  String get pharmacyLicenseInvalidNumber => 'Номер лицензии слишком короткий.';

  @override
  String get pharmacyLicenseInvalidDocument =>
      'Доказательный файл не может быть принят';

  @override
  String get pharmacyLicenseProofTypeNotAllowed =>
      'Этот файл не принимается — доказательством должен быть PDF или изображение (JPG, PNG или WebP).';

  @override
  String get pharmacyLicenseProofTooBig =>
      'Файл больше 10 МБ — выберите файл меньшего размера';

  @override
  String get pharmacyLicenseNotAllowed =>
      'Только владелец магазина может предоставить доказательства.';

  @override
  String get pharmacyLicenseFailed =>
      'Что-то пошло не так. Попробуйте еще раз.';

  @override
  String get pharmacyLicenseAdminTitle => 'Фармацевтические лицензии';

  @override
  String get pharmacyLicenseAdminNone => 'Ничего в этой очереди';

  @override
  String get pharmacyLicenseAdminApprove => 'одобрять';

  @override
  String get pharmacyLicenseAdminReject => 'Отклонить';

  @override
  String get pharmacyLicenseAdminRevoke => 'отозвать';

  @override
  String get pharmacyLicenseAdminReason => 'Причина';

  @override
  String get pharmacyLicenseAdminReasonOptional => 'Причина (факультативно)';

  @override
  String get pharmacyLicenseAdminExpiryOptional =>
      'Дата истечения срока действия (факультативно)';

  @override
  String get pharmacyLicenseAdminDone => 'Сделано';

  @override
  String get pharmacyLicenseAdminNotAllowed =>
      'Вы не можете выбрать доказательство этого магазина';

  @override
  String get pharmacyLicenseAdminReasonRequired => 'Требуется причина';

  @override
  String get pharmacyLicenseAdminInvalidExpiry => 'Дата истечения уже прошла';

  @override
  String get pharmacyLicenseAdminAlreadyDecided =>
      'Это доказательство уже было решено';

  @override
  String get pharmacyLicenseAdminNotSubmitted =>
      'Никаких доказательств этого магазина не ждет.';

  @override
  String get pharmacyLicenseAdminNotApproved => 'Данная лицензия не утверждена';

  @override
  String get pharmacyLicenseAdminFailed =>
      'Что-то пошло не так. Попробуйте еще раз.';

  @override
  String get pharmacyLicenseAdminVersionChanged =>
      'Доказательство изменилось после того, как вы его увидели — просмотрите его еще раз, прежде чем принимать решение.';

  @override
  String get typePharmacy => 'аптека';

  @override
  String get typeJuiceShop => 'Магазин соков';

  @override
  String get typeFood => 'Приготовленная пища';

  @override
  String get typeGeneral => 'Общий магазин';

  @override
  String get shopTypeRequestsTitle => 'Запросы типа магазина';

  @override
  String get shopTypeRequestsSubtitle =>
      'Продавцы, которые писали свою деятельность от руки, ожидая решения типа';

  @override
  String get shopTypeCurrentType => 'Текущий тип:';

  @override
  String get shopTypeRequestedActivity => 'Запрошенная деятельность';

  @override
  String shopTypeRequestedNameValue(String name) {
    return 'Запрашиваемая деятельность: $name';
  }

  @override
  String shopTypeSubmittedAt(String date) {
    return 'Представлено $date';
  }

  @override
  String shopTypeReviewedAt(String date) {
    return 'Отзывы о $date';
  }

  @override
  String shopTypeApprovedType(String type) {
    return 'Утвержденный тип: $type';
  }

  @override
  String shopTypeReviewNote(String note) {
    return 'Примечание к обзору: $note';
  }

  @override
  String get shopTypeApproveTitle => 'Утвердить тип магазина';

  @override
  String get shopTypeRejectTitle => 'Отклонить просьбу';

  @override
  String get shopTypeSearchType => 'Типы поисковых магазинов';

  @override
  String get shopTypeNoTypeMatches =>
      'Ни один тип магазина не соответствует вашему поиску';

  @override
  String get shopTypeNoteOptional => 'Примечание (факультативно)';

  @override
  String get shopTypePickTypeRequired =>
      'Выберите тип магазина, чтобы продолжить';

  @override
  String get shopTypeConfirmApprove => 'Подтвердить утверждение';

  @override
  String get shopTypeConfirmReject => 'Подтвердить отказ';

  @override
  String get shopTypeApprovedDone => 'Запрос утвержден';

  @override
  String get shopTypeRejectedDone => 'Запрос отклонен';

  @override
  String get shopTypeEmptyPending => 'Нет ожидающих запросов типа магазина';

  @override
  String get shopTypeEmptyApproved =>
      'Утвержденных заявок на тип магазина пока нет';

  @override
  String get shopTypeEmptyRejected =>
      'Отклоненных запросов по типу магазина пока нет';

  @override
  String get shopTypeUnavailableTitle => 'Недоступно пока';

  @override
  String get shopTypeUnavailableBody =>
      'Запросы типа магазина еще не включены. Попробуй позже.';

  @override
  String get shopTypeLoadFailed => 'Невозможно загрузить запросы типа магазина';

  @override
  String get shopTypeLoadMore => 'Загрузить больше';

  @override
  String get shopTypeNotCashierType =>
      'Этот тип нельзя использовать с кассиром. Выберите другой тип.';

  @override
  String get shopTypeAlreadyDecided =>
      'Эта просьба была уже решена и исключена из списка.';

  @override
  String get shopTypeNotFound =>
      'Этот запрос больше не существует и был удален из списка.';

  @override
  String get shopTypeMerchantNotFound =>
      'Торговца больше не существует, поэтому эта просьба была удалена из списка.';

  @override
  String get shopTypeDecideFailed =>
      'Не смог спасти решение. Попробуй еще раз.';

  @override
  String get merchantPenaltiesTitle => 'Штрафы за отмену приезда курьера';

  @override
  String get merchantPenaltiesSubtitle =>
      'Штрафы за заказы были отменены после прибытия курьера. Подтвердить или возразить до истечения срока.';

  @override
  String get merchantPenaltiesEntryHint =>
      'Просмотр штрафов и подтверждение или возражение до истечения срока';

  @override
  String get merchantPenaltiesEmpty => 'Никаких штрафов';

  @override
  String get merchantPenaltiesEmptyHint =>
      'У вас нет штрафов за отмену приезда курьера.';

  @override
  String get mpStatePendingAck => 'В ожидании вашего подтверждения';

  @override
  String get mpStateDisputed =>
      'Ваше возражение находится на рассмотрении администратора';

  @override
  String get mpStateEscalated =>
      'Под административным контролем после истечения срока подтверждения';

  @override
  String get mpStateOutstanding => 'Выдающийся — еще не собран';

  @override
  String get mpStateExecuted => 'казнен';

  @override
  String get mpStateCollected => 'собранный';

  @override
  String get mpStateRejected => 'отклонено';

  @override
  String get mpStateWaived => 'освобожденный';

  @override
  String get mpAckButton => 'Подтвердить штраф';

  @override
  String get mpObjectButton => 'Объект';

  @override
  String get mpAckConfirmTitle => 'Подтвердить этот штраф?';

  @override
  String get mpAckConfirmBody =>
      'Подтверждение выполняет штраф из вашего кошелька. Вы можете возразить, если вы не согласны.';

  @override
  String get mpObjectTitle => 'Возражать против этого штрафа';

  @override
  String get mpObjectNoteHint =>
      'Почему вы возражаете? (передаётся администратору на проверку)';

  @override
  String get mpObjectSubmit => 'Отправить возражение';

  @override
  String mpDeadlineRemaining(Object hours, Object minutes) {
    return '${hours}h ${minutes}m остался подтверждать или возражать';
  }

  @override
  String get mpDeadlinePassed => 'Срок подтверждения пройден';

  @override
  String mpOrderLabel(Object order) {
    return 'Заказ $order';
  }

  @override
  String get mpRecordedAt => 'Записанный';

  @override
  String get mpReasonLabel => 'Причина';

  @override
  String get mpCodeExecuted => 'Штраф был исполнен';

  @override
  String get mpCodeDisputed =>
      'Ваше возражение было отправлено на рассмотрение администратора';

  @override
  String get mpCodeEscalatedObjectionRecorded =>
      'Ваше возражение было зафиксировано и будет рассмотрено в связи с эскалацией';

  @override
  String get mpCodeInAdminReview =>
      'Этот штраф находится на рассмотрении администратора';

  @override
  String get mpCodeNotPending => 'Этот штраф сейчас не ждет решения';

  @override
  String get mpCodeGenericError =>
      'Что-то пошло не так. Пожалуйста, попробуйте еще раз.';

  @override
  String get adminMerchantPenaltiesTitle => 'Прекрасный обзор Merchant';

  @override
  String get adminMpFilterDisputed => 'Возражения';

  @override
  String get adminMpFilterEscalated => 'Эскалированный';

  @override
  String get adminMpFilterAll => 'Все';

  @override
  String get adminMpEmpty => 'Нечего пересматривать';

  @override
  String get adminMpEmptyHint =>
      'Никакие торговые штрафы не соответствуют этому фильтру.';

  @override
  String get adminMpAccept => 'Сохранить штраф';

  @override
  String get adminMpReject => 'Отклонить штраф';

  @override
  String get adminMpDecisionNoteHint => 'Примечание к решению (факультативно)';

  @override
  String get adminMpDecisionDone => 'Решение спасено';

  @override
  String get adminMpDecisionFailed => 'Решение не удалось спасти';

  @override
  String get adminMpTotalAmount => 'Полный штраф';

  @override
  String get adminMpCaptainShare => 'Капитанская доля';

  @override
  String get adminMpPlatformShare => 'Доля платформы';

  @override
  String get adminMpObjectionNote => 'Протестная записка';

  @override
  String get adminMpEscalationEvidence => 'Доказательства эскалации';

  @override
  String get adminMpAckDeadline => 'крайний срок AK';

  @override
  String get adminMpObjectedAt => 'Возражать против';

  @override
  String get adminMpEscalatedAt => 'Эскалация в';

  @override
  String get adminMpAckTimeoutLabel => 'Срок подтверждения продавца (часы)';

  @override
  String adminMpAckTimeoutCurrent(Object hours) {
    return 'Текущий срок: часы $hours';
  }

  @override
  String get adminMpAckTimeoutUnknown => 'Текущий срок не установлен';

  @override
  String get adminMpAckTimeoutHint => 'Часы, например. 48';

  @override
  String get adminMpAckTimeoutSave => 'Сохранить крайний срок';

  @override
  String adminMpAckTimeoutSaved(Object hours) {
    return 'Срок хранения: $hours часов';
  }

  @override
  String get adminMpAckTimeoutInvalid =>
      'Введите действительное количество часов';

  @override
  String get captainCompensationsTitle => 'Отмена компенсаций';

  @override
  String get captainCompensationsEmpty =>
      'Компенсаций пока нет. Когда продавец отменяет после вашего прибытия, ваша компенсация появляется здесь.';

  @override
  String get capStatePendingAck => 'В ожидании торгового подтверждения';

  @override
  String get capStateDisputed => 'В рамках административного обзора';

  @override
  String get capStateEscalated =>
      'Под административным контролем после истечения торгового срока';

  @override
  String get capStateOutstanding => 'Подтверждено — в ожидании сбора';

  @override
  String get capStateExecuted => 'казнен';

  @override
  String get capStateRejected => 'отклонено';

  @override
  String get capStateWaived => 'Продавец отказался';

  @override
  String get adminMpMerchant => 'продавец';

  @override
  String get adminMpAcceptedDistance => 'Принятое расстояние';

  @override
  String get adminMpArrivalDistance => 'Расстояние прибытия при отмене';

  @override
  String get adminMpEvidenceOrder => 'Заказ';

  @override
  String get adminMpEvidenceAmount => 'Полная мера наказания';

  @override
  String get adminMpEvidenceCaptainShare => 'Капитанская доля';

  @override
  String get adminMpEvidencePlatformShare => 'Доля платформы';

  @override
  String get adminMpEvidenceReason => 'Причина отмены';

  @override
  String get adminMpEvidenceCreatedAt => 'Наказание, зарегистрированное в';

  @override
  String get adminMpEvidenceDeadline => 'крайний срок AK';

  @override
  String get adminMpEvidenceReminderAt => 'Напоминание, посланное на';

  @override
  String get adminMpEvidenceEscalatedAt => 'Эскалация в';

  @override
  String get adminMpEvidenceNotifications =>
      'Уведомления, отправленные торговцу';

  @override
  String adminMpEvidenceDistanceKm(String value) {
    return '$value км.';
  }

  @override
  String adminMpEvidenceDistanceM(String value) {
    return '$value м';
  }

  @override
  String get adminHandoffFollowups => 'Последующие меры по прекращению огня';

  @override
  String get handoffFollowupsEmpty => 'Ничто не нуждается в последующем';

  @override
  String get handoffFollowupsEmptyBody =>
      'Жалоба или передача одной стороны, подтвержденная, а другой оставленной более чем на 24 часа, появляется здесь.';

  @override
  String get handoffFollowupOrder => 'Заказ';

  @override
  String get handoffFollowupResolve => 'Завершить последующие действия';

  @override
  String get handoffFollowupResolveHint => 'Примечание (факультативно)';

  @override
  String get handoffFollowupResolved => 'Последующие меры закрыты';

  @override
  String get handoffStatePending => 'В ожидании обеих сторон';

  @override
  String get handoffStateMerchantConfirmed =>
      'Магазин подтвердил, ожидая курьера';

  @override
  String get handoffStateDriverConfirmed =>
      'Курьер подтвердил, что ждет магазин';

  @override
  String get handoffStateComplaint => 'Жалоба подана';

  @override
  String get handoffComplaintFromDriver => 'Жалоба, поданная курьером';

  @override
  String get handoffComplaintFromMerchant => 'Жалоба, поданная магазином';

  @override
  String get handoffStateBothConfirmed => 'Оба подтвердились';

  @override
  String get handoffStateResolved => 'Закрытый';

  @override
  String get languagePhoneOption => 'Язык телефона';

  @override
  String get languageFirstRunTitle => 'Выберите свой язык';

  @override
  String get authSignInCancelled => 'Регистрация была отменена.';

  @override
  String get locationLatitudeLabel => 'Местонахождение (Lat)';

  @override
  String get locationLongitudeLabel => 'Расположение (Lng)';

  @override
  String get unitKilo => 'Килограмм';

  @override
  String unitKilos(int count) {
    return '$count кг';
  }

  @override
  String get unitKiloAndQuarter => 'Килограмм с четвертью';

  @override
  String get unitKiloAndHalf => 'Полтора килограмма';

  @override
  String get unitThreeQuarterKilo => 'Три четверти килограмма';

  @override
  String unitGrams(int count) {
    return '$count г';
  }

  @override
  String unitForAmount(String amount) {
    return 'На $amount EGP';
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
  String get unitLiter => 'Литр';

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
