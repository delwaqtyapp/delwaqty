// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Polish (`pl`).
class AppLocalizationsPl extends AppLocalizations {
  AppLocalizationsPl([String locale = 'pl']) : super(locale);

  @override
  String get noSavedAddressesMessage =>
      'Zapisz swój dom, pracy lub dowolnego miejsca, aby zamówić szybciej następnym razem.';

  @override
  String get accuracyApproximate =>
      'Twoja lokalizacja jest zbliżona. Dostosuj zawleczkę na mapie, jeśli będzie trzeba.';

  @override
  String get appTitle => 'Delwaqty';

  @override
  String get home => 'Strona główna';

  @override
  String get hello => 'Halo?';

  @override
  String helloName(String name) {
    return 'Cześć, $name 👋';
  }

  @override
  String get goodEvening => 'Dobry wieczór.';

  @override
  String get fastestWayToOrder => 'Najszybszy sposób zamawiania';

  @override
  String get places => 'miejsca';

  @override
  String get freeDeliveryPromoSub => 'Na zamówienie ponad 200 EGP';

  @override
  String get offersPromoSub => 'Wyłączne oferty na wybranych sklepach';

  @override
  String get welcome => 'Witamy';

  @override
  String get login => 'Zaloguj się';

  @override
  String get signIn => 'Zaloguj się';

  @override
  String get emailOrPhone => 'E @-@ mail lub telefon';

  @override
  String get emailOrUsername => 'Email lub nazwa użytkownika';

  @override
  String get rememberMe => 'Pamiętaj o mnie';

  @override
  String get or => 'lub';

  @override
  String get logout => 'Wyloguj się';

  @override
  String get confirmLogout => 'Na pewno chcesz się wylogować?';

  @override
  String get register => 'Rejestracja';

  @override
  String get createAccount => 'Utwórz konto';

  @override
  String get fillDetailsToStart => 'Wypełnij swoje dane, aby rozpocząć';

  @override
  String get preferencesTitle => 'Ustawienia';

  @override
  String get customizeExperience => 'Dostosuj swoje doświadczenie';

  @override
  String get receiveUpdatesOffers => 'Otrzymuj aktualizacje i oferty';

  @override
  String get findNearbyServices => 'Znajdź pobliskie usługi';

  @override
  String get reviewAndConfirm => 'Przegląd Potwierdzenie';

  @override
  String get reviewSummaryHint =>
      'Upewnij się, że wszystko jest poprawne przed utworzeniem konta';

  @override
  String get accountTypeLabel => 'Rodzaj rachunku';

  @override
  String get documentsAttached => 'Załączone dokumenty';

  @override
  String get noDocumentsRequired => 'Brak wymaganych dokumentów';

  @override
  String get email => 'E-mail';

  @override
  String get location => 'Lokalizacja';

  @override
  String get password => 'Hasło';

  @override
  String get forgotPassword => 'Zapomniałeś hasła?';

  @override
  String get resetPassword => 'Zmień hasło';

  @override
  String get settings => 'Ustawienia';

  @override
  String get openSettings => 'Otwórz ustawienia';

  @override
  String get profile => 'Profil';

  @override
  String get language => 'Język';

  @override
  String get theme => 'Motyw';

  @override
  String get darkMode => 'Tryb ciemny';

  @override
  String get lightMode => 'Tryb oświetlenia';

  @override
  String get systemMode => 'System';

  @override
  String get save => 'Zapisz';

  @override
  String get merchantDeliveryPolicyTitle => 'Warunki dostawy';

  @override
  String get merchantDeliveryPolicySaved => 'Zaktualizowane warunki dostawy';

  @override
  String get merchantDeliveryPolicyFailed =>
      'Nie można zaktualizować warunków dostawy';

  @override
  String merchantDeliveryPolicyOpenGroup(int otherStoreCount) {
    return 'Ten sklep należy do otwartej grupy realizacji zamówienia. Inne sklepy w grupie: $otherStoreCount. Poczekaj na jej zakończenie przed zmianą typu dostawy albo skontaktuj się z pomocą, jeśli nadal jest otwarta.';
  }

  @override
  String merchantDeliveryPolicyOpenGroupsWithOthers(int groupCount) {
    return 'Ten sklep jest w $groupCount otwartych grupach realizacji zamówienia i uczestniczą w nich inne sklepy. Poczekaj na ich zakończenie przed zmianą typu dostawy albo skontaktuj się z pomocą, jeśli nadal są otwarte.';
  }

  @override
  String merchantDeliveryPolicyOpenGroupsOwnStore(int groupCount) {
    return 'Ten sklep jest w $groupCount otwartych grupach realizacji zamówienia, które obejmują tylko ten sklep. Poczekaj na ich zakończenie przed zmianą typu dostawy albo skontaktuj się z pomocą, jeśli nadal są otwarte.';
  }

  @override
  String merchantDeliveryPolicyRange(String min, String max) {
    return 'Wpisz $min do $max';
  }

  @override
  String get merchantDeliveryPolicyMinutes => 'min.';

  @override
  String get merchantDeliveryPolicyReasonOptional => 'Opcjonalnie';

  @override
  String get cancel => 'Anuluj';

  @override
  String get delete => 'Usuń';

  @override
  String get edit => 'Edytuj';

  @override
  String get submit => 'Wyślij';

  @override
  String get loading => 'Ładowanie...';

  @override
  String get error => 'Błąd';

  @override
  String get success => 'Sukces';

  @override
  String get noData => 'Brak danych';

  @override
  String get retry => 'Spróbuj ponownie';

  @override
  String get confirm => 'Potwierdź';

  @override
  String get yes => 'Tak';

  @override
  String get no => 'Nie';

  @override
  String get ok => 'OK';

  @override
  String get appName => 'Delwaqty';

  @override
  String get share => 'Udostępnij';

  @override
  String get appNameAr => 'دلوقتي';

  @override
  String get splashTagline => 'Każda potrzeba. Jedna aplikacja.';

  @override
  String get splashTaglineAlt => 'Every need. One app.';

  @override
  String get egyptStatementLead => 'Egipt.';

  @override
  String get egyptStatementBody => 'Zawsze posuwa świat naprzód.';

  @override
  String get egyptStatementLeadAlt => 'Egypt.';

  @override
  String get egyptStatementBodyAlt => 'Always moving the world forward.';

  @override
  String get madeInEgypt => 'Wyprodukowane w Egipcie';

  @override
  String get madeInEgyptAlt => 'Made in Egypt 🇪🇬';

  @override
  String get splashLoading => 'Przygotowując swoje doświadczenia...';

  @override
  String get onboardingNext => 'Następny';

  @override
  String get onboardingSkip => 'Pomiń';

  @override
  String get onboardingDone => 'Zacznij';

  @override
  String get onboardingTitle1 =>
      'Wszystkie twoje potrzeby... w jednej aplikacji';

  @override
  String get onboardingDesc1 =>
      'Zamów jedzenie, książki i sklep online ze sklepów w pobliżu Ciebie. Wszystko czego potrzebujesz, prosto w twoje palce.';

  @override
  String get onboardingTitle2 => 'Zamówienie żywności';

  @override
  String get onboardingDesc2 =>
      'Przeglądaj restauracje, poznaj menu, dostosuj swój posiłek, i dostać go dostarczony szybko do drzwi.';

  @override
  String get onboardingTitle3 => 'Usługi w zakresie rezerwacji książek';

  @override
  String get onboardingDesc3 =>
      'Sprzątanie, elektryka, hydraulika, naprawa AC, zaufani profesjonaliści w sekundach.';

  @override
  String get onboardingTitle4 => 'Śledź swój porządek';

  @override
  String get onboardingDesc4 =>
      'Prawdziwe śledzenie czasu, mapa na żywo, maszynista ETA i natychmiastowe powiadomienia dla każdego zamawiającego.';

  @override
  String get onboardingTitle5 => 'Uruchom teraz';

  @override
  String get onboardingDesc5 =>
      'Wszystko kręci się wokół Delwaqty. Twoja super aplikacja do codziennego życia.';

  @override
  String get welcomeTitle => 'Witamy w Delwaqty';

  @override
  String get welcomeSubtitle => 'Zamawiaj. Kupuj. Wszystko w Delwaqty.';

  @override
  String get welcomeLoginButton => 'Mam już konto.';

  @override
  String get welcomeRegisterButton => 'Utwórz nowe konto';

  @override
  String get welcomeGuestButton => 'Kontynuuj jako gość';

  @override
  String get fullName => 'Pełna nazwa';

  @override
  String get confirmPassword => 'Potwierdź hasło';

  @override
  String get alreadyHaveAccount => 'Masz już konto?';

  @override
  String get dontHaveAccount => 'Nie masz konta?';

  @override
  String get resetEmailSent =>
      'Twoje hasło zostało zmienione. Możesz się teraz zapisać.';

  @override
  String get resetEmailHint =>
      'Wpisz swój numer telefonu i zweryfikuj go przez WhatsApp, a następnie wybierz nowe hasło.';

  @override
  String get backToLogin => 'Powrót do logowania';

  @override
  String get noConnection => 'Brak połączenia z Internetem';

  @override
  String get connectionRestored => 'Odnowione połączenie internetowe';

  @override
  String get continueAsGuest => 'Kontynuuj jako gość';

  @override
  String get getStarted => 'Zacznij';

  @override
  String get appearance => 'Wygląd';

  @override
  String get notifications => 'Powiadomienia';

  @override
  String get rewards => 'Nagrody';

  @override
  String get rewardsHint => 'Nagrody urodzinowe i rocznicowe';

  @override
  String get noRewards => 'Jeszcze nie ma nagrody.';

  @override
  String get noRewardsMessage =>
      'Nagrody przyznawane są w dniu twoich urodzin i rocznicy.';

  @override
  String get rewardBirthday => 'Nagroda urodzinowa';

  @override
  String get rewardAnniversary => 'Nagroda rocznicowa';

  @override
  String rewardPeriodBirthday(int year) {
    return 'Prezent urodzinowy dla $year';
  }

  @override
  String rewardPeriodAnniversary(int years) {
    return 'Z nami dla $years lata';
  }

  @override
  String get rewardStatusGranted => 'Udzielone';

  @override
  String get rewardStatusClaimed => 'Odebrane';

  @override
  String get rewardStatusExpired => 'Wygasłe';

  @override
  String get benefitNone => 'Dziękuję.';

  @override
  String get benefitCoupon => 'Kupon';

  @override
  String get benefitPromoCode => 'Kod promo';

  @override
  String get benefitOffer => 'Oferta';

  @override
  String get benefitCodeCopy => 'Kod promo';

  @override
  String get benefitFreeDelivery => 'Bezpłatna dostawa';

  @override
  String get back => 'Wstecz';

  @override
  String get requiredField => 'Wymagane';

  @override
  String get search => 'Szukaj';

  @override
  String get searchHint => 'Poszukaj...';

  @override
  String get searchNoResults => 'Brak wyników';

  @override
  String get searchNoResultsMessage =>
      'Spróbuj innego terminu wyszukiwania lub przeglądanie atrybutów.';

  @override
  String get sortBy => 'Sortuj według';

  @override
  String get sortByDistance => 'Odległość';

  @override
  String get sortByRating => 'Ocena';

  @override
  String get sortByPrice => 'Cena';

  @override
  String get popular => 'Popularne';

  @override
  String get restaurants => 'Restauracje';

  @override
  String get grocery => 'Artykuły spożywcze';

  @override
  String get supermarket => 'Supermarket';

  @override
  String get fruits => 'Owoce i warzywa';

  @override
  String get meat => 'Drób mięsny';

  @override
  String get seafood => 'Owoce morza';

  @override
  String get bakery => 'Piekarnia';

  @override
  String get sweets => 'Sweets Superior Desserts';

  @override
  String get flowers => 'Kwiaty Wigilia prezenty';

  @override
  String get clothing => 'Odzież';

  @override
  String get shoes => 'Buty';

  @override
  String get electronics => 'Elektronika';

  @override
  String get mobile => 'Telefony komórkowe';

  @override
  String get furniture => 'Meble';

  @override
  String get fashion => 'Moda';

  @override
  String get appliances => 'Urządzenia domowe';

  @override
  String get homeServices => 'Strona główna Usługi';

  @override
  String get cafe => 'Kawiarnie Napoje gazowane';

  @override
  String get petShop => 'Sklepy dla zwierząt domowych';

  @override
  String get fitness => 'Fitness i siłownie';

  @override
  String get gas => 'Stacje gazowe';

  @override
  String get carwash => 'Myjnia samochodowa';

  @override
  String get delivery => 'Dostawa';

  @override
  String get offers => 'Oferty';

  @override
  String get recommended => 'Zalecane';

  @override
  String get nearby => 'Niedaleko';

  @override
  String get recentOrders => 'Ostatnie zamówienia';

  @override
  String get viewAll => 'Zobacz wszystko';

  @override
  String get mainCategories => 'Główne kategorie';

  @override
  String get discoverNearby => 'Odkryj wokół';

  @override
  String get homeHeadline => 'Delwaqty.. Wszystko, czego potrzebujesz';

  @override
  String get homeHeadlineSub => 'Restauracje • sklepy • usługi.. i więcej';

  @override
  String get discoverBest => 'Odkryj najlepsze';

  @override
  String get nearbySubtitle => 'Najlepsze opcje w pobliżu lokalizacji';

  @override
  String get closest => 'Najbliższy';

  @override
  String get topRated => 'Górna ocena';

  @override
  String get egyptStatementTitle => 'Egipt';

  @override
  String get egyptStatementTagline => 'Zawsze przesuwa świat do przodu.';

  @override
  String get greetingSubtitle =>
      'Zawsze z tobą... wszystkie potrzeby w jednym miejscu';

  @override
  String get addToCart => 'Dodaj do koszyka';

  @override
  String get cart => 'Koszyk';

  @override
  String get checkout => 'Do kasy';

  @override
  String get placeOrder => 'Zamówienie miejsca';

  @override
  String get orderPlaced => 'Zamów miejsce!';

  @override
  String get orderTracking => 'Śledzenie zamówień';

  @override
  String get orderHistory => 'Historia zamówień';

  @override
  String get myOrders => 'Moje zamówienia';

  @override
  String get deliveryAddress => 'Adres dostawy';

  @override
  String get paymentMethod => 'Metoda płatności';

  @override
  String get orderSummary => 'Streszczenie zamówienia';

  @override
  String get subtotal => 'Razem';

  @override
  String get deliveryFee => 'Opłata za dostawę';

  @override
  String get tax => 'Podatek';

  @override
  String get total => 'Razem';

  @override
  String get estimatedTime => 'Szacowany czas';

  @override
  String get estimatedArrival => 'Szacunkowy przyjazd';

  @override
  String get minutes => 'min.';

  @override
  String get orderStatus => 'Status zamówienia';

  @override
  String get deliveryStatus => 'Status dostawy';

  @override
  String get driverAssignedPending => 'Kierowca zostanie wkrótce przydzielony';

  @override
  String get driverSearchRetried => 'Poszukiwanie kierowcy ponownie';

  @override
  String get dispatchStuckMessage =>
      'Żaden kierowca jeszcze nie zaakceptował. Upewnij się, że masz połączenie internetowe i spróbuj ponownie.';

  @override
  String get deliveryAddressNotFound =>
      'Nie udało się znaleźć tych adresów. Proszę podać bardziej szczegółowe adresatów. pl';

  @override
  String get loginRequired => 'Najpierw się zaloguj';

  @override
  String get thisDevice => 'To urządzenie';

  @override
  String get accountDeletionInfo =>
      'Zostałeś wylogowany. Jeśli usunięcie konta się nie powiedzie, napisz do nas na delwaqty.app@gmail.com';

  @override
  String get emptyCart => 'Twój koszyk jest pusty';

  @override
  String get emptyCartMessage =>
      'Dodaj przedmioty z restauracji i sklepów, aby rozpocząć.';

  @override
  String get clearCart => 'Wyczyść koszyk';

  @override
  String get browseMerchants => 'Przeglądaj kupców';

  @override
  String get proceedToCheckout => 'Proszę przystąpić do odprawy';

  @override
  String get noOrders => 'Nie ma jeszcze zamówień';

  @override
  String get noOrdersMessage => 'Tutaj pojawi się historia Twoich zamówień.';

  @override
  String get categoriesTitle => 'Kategorie';

  @override
  String get workingHours => 'Godziny pracy';

  @override
  String get deliveryTime => 'Czas dostawy';

  @override
  String get rating => 'Ocena';

  @override
  String get reviews => 'Opinie';

  @override
  String get menu => 'Menu';

  @override
  String get details => 'Szczegóły';

  @override
  String get gallery => 'Galeria';

  @override
  String get offersTab => 'Oferty';

  @override
  String get branches => 'Oddziały';

  @override
  String get addBranch => 'Dodaj oddział';

  @override
  String get branchName => 'Nazwa oddziału';

  @override
  String get phone => 'Telefon';

  @override
  String get address => 'Adres';

  @override
  String get selectBranch => 'Wybierz gałąź';

  @override
  String get applyCoupon => 'Zastosuj kupon';

  @override
  String get couponCode => 'Kod kuponu';

  @override
  String get removeCoupon => 'Usuń kupon';

  @override
  String get couponApplied => 'Kupon zaapelował!';

  @override
  String get couponInvalid => 'Nieprawidłowy kod kuponu';

  @override
  String get quantity => 'Ilość';

  @override
  String get specialInstructions => 'Specjalne instrukcje';

  @override
  String get specialInstructionsHint => 'Jakieś alergie lub preferencje?';

  @override
  String get orderConfirmed => 'Zamówienie potwierdzone';

  @override
  String get orderConfirmedMessage =>
      'Twoje zamówienie zostało potwierdzone, a kupiec się przygotowuje.';

  @override
  String get preparing => 'Przygotowanie';

  @override
  String get ready => 'Gotowe';

  @override
  String get outForDelivery => 'Przesyłka';

  @override
  String get delivered => 'Dostarczone';

  @override
  String get cancelled => 'Anulowane';

  @override
  String get rateOrder => 'Zlecenie rate';

  @override
  String get reorder => 'Przekierowanie';

  @override
  String get callDriver => 'Zawołaj kierowcę';

  @override
  String get chatDriver => 'Dyskusja z kierowcą';

  @override
  String get shareLocation => 'Udostępnij lokalizację';

  @override
  String get thankYou => 'Dziękuję!';

  @override
  String get orderSuccessMessage =>
      'Twoje zamówienie zostało złożone. Możesz je śledzić na bieżąco.';

  @override
  String get backToHome => 'Powrót do domu';

  @override
  String get trackYourOrder => 'Śledź swój porządek';

  @override
  String get itemAddedToCart => 'Pozycja dodana do koszyka';

  @override
  String get viewCart => 'Wyświetl koszyk';

  @override
  String get selectDeliveryAddress => 'Adres dostawy';

  @override
  String get addNewAddress => 'Dodaj nowy adres';

  @override
  String get addressLabel => 'Etykieta (np. Dom)';

  @override
  String get addressLocationRequired =>
      'Wybierz lokalizację na mapie, aby zapisać ten adres.';

  @override
  String get addressSaved => 'Adres zapisany.';

  @override
  String get savedAddresses => 'Zapisane adresy';

  @override
  String get myAddresses => 'Moje adresy';

  @override
  String get addAddress => 'Dodaj adres';

  @override
  String get addressLabelHint => 'Nazwa (Dom, Praca...)';

  @override
  String get setAsDefaultAddress => 'Ustaw jako domyślny';

  @override
  String get defaultAddressBadge => 'Domyślne';

  @override
  String get deleteAddressConfirm => 'Usuń ten zapisany adres?';

  @override
  String get addressDeleted => 'Adres usunięty';

  @override
  String get addressUpdated => 'Aktualizacja adresu';

  @override
  String get noSavedAddresses => 'Nie zapisano jeszcze adresów';

  @override
  String get addressLine1 => 'Linia adresowa 1';

  @override
  String get addressLine2 => 'Linia adresowa 2';

  @override
  String get city => 'Miasto';

  @override
  String get postalCode => 'Kod pocztowy';

  @override
  String get cashOnDelivery => 'Płatność przy odbiorze';

  @override
  String get cashOnDeliveryHint =>
      'Zgromadzone przez kuriera w momencie dostawy';

  @override
  String get totalIncludesDelivery => 'Ogółem, dostawa wliczone';

  @override
  String get creditCard => 'Karta kredytowa';

  @override
  String get digitalWallet => 'Portfel cyfrowy';

  @override
  String get selectPaymentMethod => 'Wybierz metodę płatności';

  @override
  String get apply => 'Zastosuj';

  @override
  String get orderDetails => 'Szczegóły zamówienia';

  @override
  String get orderTimeline => 'Terminy zamówień';

  @override
  String itemCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count produktów',
      many: '$count produktów',
      few: '$count produkty',
      one: '$count produkt',
      zero: 'Brak produktów',
    );
    return '$_temp0';
  }

  @override
  String get itemCountOther => 'pozycje';

  @override
  String get egp => 'EGP';

  @override
  String get provTabCashier => 'Kasjer';

  @override
  String get provTabMenu => 'Menu';

  @override
  String get provManageMenu => 'Zarządzanie menu';

  @override
  String get provTabItems => 'Pozycje';

  @override
  String get provManageItems => 'Zarządzanie przedmiotami';

  @override
  String get provTabTableBookings => 'Rezerwacje stołów';

  @override
  String get provTabJobs => 'Miejsca pracy';

  @override
  String get provServiceRequests => 'Żądania serwisowe';

  @override
  String get provTabLessonRequests => 'Wnioski o lekcję';

  @override
  String get provTabAppointments => 'Mianowanie';

  @override
  String get provTabMyServices => 'Moje usługi';

  @override
  String get provTabMyLessons => 'Moje lekcje';

  @override
  String get provMyServicesPrices => 'Moje usługi, ceny';

  @override
  String get provMyLessonsPrices => 'Moje lekcje, ceny';

  @override
  String get provPricesAdminManaged =>
      'Ceny są ustalane przez zespół administracyjny. Skontaktuj się z obsługą, aby je zmienić.';

  @override
  String get provEmptyServices =>
      'Żadne usługi nie są jeszcze zarejestrowane na Twoim koncie.';

  @override
  String get provEmptyLessons =>
      'Na Twoim koncie nie ma jeszcze żadnych lekcji.';

  @override
  String get provHourlyRate => 'Stawka godzinowa';

  @override
  String get provFixedPrice => 'Cena stała';

  @override
  String get provPriceNotSet => 'Cena nie ustalona jeszcze przez admin';

  @override
  String get searchRestaurants => 'Szukaj w restauracjach...';

  @override
  String get searchProducts => 'Szukaj produktów...';

  @override
  String get filters => 'Filtry';

  @override
  String get openNow => 'Otwarte teraz';

  @override
  String get priceRange => 'Przedział cenowy';

  @override
  String get freeDelivery => 'Dostawa bezpłatna';

  @override
  String get minOrder => 'Min.';

  @override
  String addMoreToReachMinOrder(String amount, String currency) {
    return 'Dodaj $amount $currency więcej, aby osiągnąć minimalne zamówienie';
  }

  @override
  String get highestRated => 'Najwyższa ocena';

  @override
  String get discount => 'Rabat';

  @override
  String get enterCouponCode => 'Wprowadź kod kuponu';

  @override
  String get resolved => 'Rozwiązane';

  @override
  String get pending => 'Oczekiwanie';

  @override
  String get confirmed => 'Potwierdzone';

  @override
  String get pickedUp => 'Wybrane';

  @override
  String get inTransit => 'W Tranzycie';

  @override
  String get onboardingTitle6 => 'Sklep online';

  @override
  String get onboardingDesc6 =>
      'Od artykułów spożywczych do elektroniki, moda do mebli sklep z setek sklepów i uzyskać szybki dostawka.';

  @override
  String get loginWithGoogle => 'Kontynuuj z Google';

  @override
  String get loginWithApple => 'Kontynuuj z Apple';

  @override
  String get loginWithFacebook => 'Kontynuuj z Facebookiem';

  @override
  String get loginWithPhone => 'Kontynuuj z telefonem';

  @override
  String get orContinueWith => 'Albo kontynuuj';

  @override
  String get agreementPrefix => 'Kontynuując, zgadzasz się na nasze ';

  @override
  String get termsOfService => 'Warunki świadczenia usług';

  @override
  String get and => ' oraz ';

  @override
  String get privacyPolicy => 'Polityka prywatności';

  @override
  String get superAppTagline => 'Twoja codzienna super aplikacja';

  @override
  String get allServicesInOneApp => 'Wszystkie usługi w jednej aplikacji';

  @override
  String get fastDelivery => 'Szybka dostawa';

  @override
  String get fastDeliveryDesc => 'Zamówienia dostarczamy w kilka minut.';

  @override
  String get trustedMerchants => 'Zaufani sprzedawcy';

  @override
  String get trustedMerchantsDesc => 'Tylko sprawdzone i ocenione sklepy';

  @override
  String get liveTracking => 'Śledzenie na żywo';

  @override
  String get liveTrackingDesc => 'Śledź zamówienia w czasie rzeczywistym';

  @override
  String get guestMode => 'Tryb gości';

  @override
  String get guestModeHint =>
      'Zaloguj się, aby uzyskać dostęp do zamówień, ulubionych i profili.';

  @override
  String get noResults => 'Brak wyników';

  @override
  String get errorLoading =>
      'Coś poszło nie tak. Proszę spróbować jeszcze raz.';

  @override
  String get nearbyEmptyHint =>
      'Żaden kupca nie znalazł się w pobliżu. Spróbuj rozszerzyć poszukiwania.';

  @override
  String get nearbyServiceEmptyHint =>
      'Brak usługodawców w pobliżu. Spróbuj rozszerzyć wyszukiwanie.';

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
      'Niewiele miejsc w pobliżu, więc to są najbliższe miejsca.';

  @override
  String get checkYourEmail => 'Sprawdź swój e @-@ mail';

  @override
  String emailConfirmationSent(Object email) {
    return 'Wysłaliśmy link potwierdzający na $email. Sprawdź skrzynkę odbiorczą i kliknij link, aby aktywować konto.';
  }

  @override
  String get goToLogin => 'Idź do logowania';

  @override
  String get admin => 'Admin';

  @override
  String get discover => 'Odkryj';

  @override
  String get searchMerchantsProducts => 'Wyszukiwarki, produkty...';

  @override
  String get all => 'Wszystkie';

  @override
  String get featured => 'Promowane';

  @override
  String get allMerchants => 'Wszyscy sprzedawcy';

  @override
  String get noMerchantsFound => 'Nie znaleziono kupców';

  @override
  String get open => 'Otwórz';

  @override
  String get closed => 'Zamknięte';

  @override
  String get markAllRead => 'Zaznacz wszystkie odczytane';

  @override
  String get noNotifications => 'Brak powiadomień';

  @override
  String get noNotificationsMessage =>
      'Wszyscy jesteście złapani! Pojawią się tu nowe powiadomienia.';

  @override
  String get totalUsers => 'Użytkownicy ogółem';

  @override
  String get totalMerchants => 'Sprzedawcy';

  @override
  String get totalOrders => 'Zamówienia ogółem';

  @override
  String get revenue => 'Dochody';

  @override
  String get activeDrivers => 'Aktywne sterowniki';

  @override
  String get recentActivity => 'Ostatnie działanie';

  @override
  String get noDataAvailable => 'Brak danych';

  @override
  String get noRecentActivity => 'Brak aktywności w ostatnim czasie';

  @override
  String get errorLoadingMetrics => 'Błąd podczas wczytywania mierników';

  @override
  String get errorLoadingActivity => 'Błąd podczas wczytywania';

  @override
  String get userManagement => 'Zarządzanie użytkownikami';

  @override
  String get searchUsers => 'Szukaj użytkowników...';

  @override
  String get addUser => 'Dodaj użytkownika Admin';

  @override
  String get noUsersFound => 'Nie znaleziono użytkowników';

  @override
  String get activate => 'Aktywuj';

  @override
  String get suspend => 'Zawieszenie';

  @override
  String get role => 'Rola';

  @override
  String get create => 'Utwórz';

  @override
  String get orderManagement => 'Zarządzanie zamówieniami';

  @override
  String get searchOrders => 'Porządek wyszukiwania...';

  @override
  String get filterOrders => 'Zamówienia filtrów';

  @override
  String get noOrdersFound => 'Nie znaleziono zamówień';

  @override
  String get noOrdersFoundHint => 'Pojawią się tu nowe zamówienia.';

  @override
  String get markInTransit => 'Oznakowanie w tranzycie';

  @override
  String get markDelivered => 'Znak dostarczony';

  @override
  String get cancelOrder => 'Anuluj zamówienie';

  @override
  String get merchantManagement => 'Zarządzanie kupcem';

  @override
  String get searchMerchantsAdmin => 'Przeszukajcie kupców...';

  @override
  String get noMerchantsAdmin => 'Nie znaleziono kupców';

  @override
  String get filter => 'Filtr';

  @override
  String get verify => 'Zweryfikuj';

  @override
  String get setPending => 'Ustaw oczekujące';

  @override
  String get platformSettings => 'Ustawienia platformy';

  @override
  String get generalSettings => 'Ustawienia ogólne';

  @override
  String get supportEmail => 'Wsparcie e @-@ mail';

  @override
  String get maxDriversPerZone => 'Max sterowniki na strefę';

  @override
  String get defaultDeliveryRadiusKm =>
      'Domyślny maksymalny promień dostawy (km)';

  @override
  String get maintenanceMode => 'Tryb utrzymania';

  @override
  String get maintenanceModeDesc => 'Tymczasowo wyłączyć aplikację';

  @override
  String get saveSettings => 'Zapisz ustawienia';

  @override
  String get settingsSaved => 'Ustawienia zapisane';

  @override
  String get settingsFailed => 'Nie udało się zapisać ustawień';

  @override
  String get account => 'Konto';

  @override
  String get privacySecurity => 'Bezpieczeństwo prywatności';

  @override
  String get helpCenter => 'Centrum pomocy';

  @override
  String get about => 'O aplikacji';

  @override
  String get version => 'Wersja 1.0.0';

  @override
  String get legal => 'Prawne';

  @override
  String get verified => 'Zweryfikowane';

  @override
  String get riyadhSaudiArabia => 'Riyadh, Arabia Saudyjska';

  @override
  String get searchingForLocation => 'Szukając lokalizacji...';

  @override
  String get locationUnavailable => 'Lokalizacja niedostępna';

  @override
  String get dineIn => 'Na miejscu';

  @override
  String get takeaway => 'Na wynos';

  @override
  String get reserveATable => 'Rezerwa na tabelę';

  @override
  String get noBranches => 'Brak oddziałów';

  @override
  String get primaryBranch => 'Główne';

  @override
  String get distanceAway => 'stąd';

  @override
  String get km => 'km';

  @override
  String get prepTime => 'Czas przygotowania';

  @override
  String avgPrepTime(Object minutes) {
    return 'Avg. Przewodniczący $minutes min.';
  }

  @override
  String opensAt(Object time) {
    return 'Otwiera się na $time';
  }

  @override
  String closesAt(Object time) {
    return 'Zamknięcia $time';
  }

  @override
  String get closedToday => 'Zamknięte dzisiaj.';

  @override
  String get openToday => 'Otwarte dzisiaj';

  @override
  String get selectDate => 'Wybierz datę';

  @override
  String get selectTime => 'Wybierz czas';

  @override
  String get partySize => 'Rozmiar strony';

  @override
  String get guests => 'goście';

  @override
  String get availableSlots => 'Dostępne szczeliny';

  @override
  String get noSlotsAvailable =>
      'Brak czasu na start lub lądowanie dla tej daty';

  @override
  String get confirmReservation => 'Potwierdź rezerwację';

  @override
  String get reservationConfirmed => 'Reservation Reservement Reserved!';

  @override
  String get reservationPending => 'Rezerwacja w oczekiwaniu';

  @override
  String get reservationCancelled => 'Rezerwacja anulowana';

  @override
  String get cancelReservation => 'Anuluj rezerwację';

  @override
  String get modifyReservation => 'Zmień rezerwację';

  @override
  String get specialRequests => 'Wnioski specjalne';

  @override
  String get specialRequestsHint =>
      'Jakieś potrzeby dietetyczne lub preferencje siedzenia?';

  @override
  String get duration => 'Czas trwania';

  @override
  String minutesValue(Object value) {
    return '$value min.';
  }

  @override
  String get myReservations => 'Moje rezerwacje';

  @override
  String get noReservations => 'Nie ma jeszcze zastrzeżeń.';

  @override
  String get noReservationsMessage =>
      'Zarezerwuj stolik w swojej ulubionej restauracji.';

  @override
  String get upcomingReservations => 'Uaktualnianie';

  @override
  String get pastReservations => 'Przeszłość';

  @override
  String get activeOffers => 'Aktywne oferty';

  @override
  String get noOffersAvailable => 'Brak ofert';

  @override
  String validUntil(Object date) {
    return 'Ważne do $date';
  }

  @override
  String minOrderRequired(Object amount, Object currency) {
    return 'Min. zamówienie $amount $currency';
  }

  @override
  String get useOffer => 'Oferta użycia';

  @override
  String get offerExpired => 'Oferta wygasła';

  @override
  String get automaticOffers => 'Oferty stosowane automatycznie';

  @override
  String percentageOff(Object value) {
    return '$value% zniżki';
  }

  @override
  String fixedOff(Object amount, Object currency) {
    return '$amount $currency rabatu';
  }

  @override
  String get deliveryZones => 'Strefy dostaw';

  @override
  String get deliveryAvailableFeeAtCheckout =>
      'Dostawa jest dostępna dla tego sklepu Wpłata za dostawę i czas są wyświetlane w kasie';

  @override
  String get deliversTo => 'Dostawy do';

  @override
  String zoneDeliveryFee(Object currency, Object fee) {
    return 'Dostawa: $fee $currency';
  }

  @override
  String zoneMinOrder(Object amount, Object currency) {
    return 'Min. zamówienie: $amount $currency';
  }

  @override
  String estimatedDeliveryTime(Object minutes) {
    return '~$minutes min.';
  }

  @override
  String get chooseOptions => 'Wybierz opcje';

  @override
  String get requiredOption => 'Wymagane';

  @override
  String get optionalOption => 'Opcjonalnie';

  @override
  String get selectOne => 'Wybierz jeden';

  @override
  String selectUpTo(Object count) {
    return 'Zaznacz $count';
  }

  @override
  String additionalCost(Object amount, Object currency) {
    return '+$amount $currency';
  }

  @override
  String get searchMenu => 'Menu wyszukiwania...';

  @override
  String get noProductsInCategory => 'Brak pozycji w tej kategorii';

  @override
  String get popularItems => 'Popularne elementy';

  @override
  String get mostRequested => 'Najczęściej wymagane';

  @override
  String get allCategories => 'Wszystkie';

  @override
  String get outOfStock => 'Z zapasów';

  @override
  String get inStock => 'W stanie zapasów';

  @override
  String get writeReview => 'Napisz recenzję';

  @override
  String get ratingBreakdown => 'Podział ratingu';

  @override
  String ratingBreakdownIncludesProducts(Object count) {
    return 'Obejmuje oceny restauracji i produktów ($count)';
  }

  @override
  String basedOnReviews(Object count) {
    return 'Na podstawie $count przeglądy';
  }

  @override
  String get noReviewsYet => 'Brak jeszcze opinii';

  @override
  String get noComment => 'Bez komentarza';

  @override
  String get beTheFirst => 'Bądź pierwszym, który to przejrzy!';

  @override
  String get yourRating => 'Twoja ocena';

  @override
  String get yourReview => 'Twoja recenzja';

  @override
  String get submitReview => 'Prześlij przegląd';

  @override
  String get reviewAlreadySubmitted => 'Już oceniłeś to zamówienie.';

  @override
  String get reviewSubmitted => 'Przekazane! Dziękuję.';

  @override
  String get reviewNeedsDeliveredOrder =>
      'Możesz ocenić ten sklep po otrzymaniu pierwszego zamówienia z.';

  @override
  String get reviewAlreadyRatedStore => 'Już oceniłeś ten magazyn.';

  @override
  String get serviceReviewNeedsCompletedBooking =>
      'Możesz ocenić tę usługę po zakończeniu pierwszej rezerwacji.';

  @override
  String get selectBranchFirst => 'Proszę najpierw wybrać gałąź';

  @override
  String get today => 'Dzisiaj';

  @override
  String get tomorrow => 'Jutro';

  @override
  String get fullMenu => 'Menu pełne';

  @override
  String get viewFullMenu => 'Wyświetl pełne menu';

  @override
  String get allOffers => 'Wszystkie oferty';

  @override
  String get allReviews => 'Wszystkie recenzje';

  @override
  String get contactInfo => 'Informacje kontaktowe';

  @override
  String get directions => 'Kierunki';

  @override
  String get shareRestaurant => 'Podziel się restauracją';

  @override
  String get reportRestaurant => 'Sprawozdanie';

  @override
  String get merchantDashboard => 'Panel sprzedawcy';

  @override
  String get overview => 'Przegląd';

  @override
  String get days => 'dni';

  @override
  String get analytics => 'Analiza';

  @override
  String get quickActions => 'Szybkie działania';

  @override
  String get todayOrders => 'Zamówienia Todays';

  @override
  String get viewOrders => 'Wyświetl zamówienia';

  @override
  String get manageProducts => 'Zarządzanie produktami';

  @override
  String get createOffer => 'Utwórz ofertę';

  @override
  String get manageOffers => 'Zarządzaj ofertami';

  @override
  String get yourOffers => 'Twoje oferty';

  @override
  String get addOffer => 'Dodaj ofertę';

  @override
  String get editOffer => 'Edytuj ofertę';

  @override
  String get deleteOffer => 'Usuń ofertę';

  @override
  String get offerTitle => 'Nazwa oferty';

  @override
  String get enterOfferTitle => 'Wpisz tytuł oferty';

  @override
  String get offerDescription => 'Opis (opcjonalnie)';

  @override
  String get enterOfferDescription => 'Wprowadź opis oferty';

  @override
  String get discountType => 'Rodzaj rabatu';

  @override
  String get percentage => 'Procent';

  @override
  String get fixedAmount => 'Kwota stała';

  @override
  String get discountValue => 'Wartość dyskontowa';

  @override
  String get enterDiscountValue => 'Wprowadź wartość rabatu';

  @override
  String get minimumOrder => 'Min. nie wiem. zamówienie';

  @override
  String get enterMinimumOrder => 'Wprowadź minimalną kwotę zamówienia';

  @override
  String get maximumDiscount => 'Maksymalny rabat (opcjonalnie)';

  @override
  String get enterMaximumDiscount => 'Wprowadź maksymalną zniżkę';

  @override
  String get startDate => 'Data rozpoczęcia';

  @override
  String get endDate => 'Data końcowa';

  @override
  String get activateOffer => 'Aktywuj ofertę';

  @override
  String get deactivateOffer => 'Dezaktywuj ofertę';

  @override
  String get confirmDeleteOffer => 'Jesteś pewien, że chcesz usunąć tę ofertę?';

  @override
  String get offerCreated => 'Oferta utworzona pomyślnie';

  @override
  String get offerUpdated => 'Oferta zaktualizowana pomyślnie';

  @override
  String get offerDeleted => 'Oferta usunięta pomyślnie';

  @override
  String get noOffersYet => 'Brak ofert';

  @override
  String get noOffersMessage =>
      'Stwórz swoją pierwszą ofertę, aby przyciągnąć klientów';

  @override
  String get searchOffers => 'Szukaj ofert…';

  @override
  String get orders => 'Zamówienia';

  @override
  String get accepted => 'Akceptowane';

  @override
  String get customer => 'Klient';

  @override
  String get accept => 'Akceptuj';

  @override
  String get reject => 'Odrzuć';

  @override
  String get startPreparing => 'Zacznij przygotowania.';

  @override
  String get markReady => 'Zaznacz gotowy';

  @override
  String get editProduct => 'Edytuj produkt';

  @override
  String get addProduct => 'Dodaj produkt';

  @override
  String get productPrice => 'Cena';

  @override
  String get comparePrice => 'Stara cena (porównawcza)';

  @override
  String get productDescription => 'Opis';

  @override
  String get productCategory => 'Kategoria';

  @override
  String get productStock => 'Ilość zapasów';

  @override
  String get productAvailable => 'Dostępne dla klientów';

  @override
  String get productImageUrl => 'URL obrazu (opcjonalnie)';

  @override
  String get saveProduct => 'Zapisz produkt';

  @override
  String get productSaved => 'Produkt zapisany';

  @override
  String get productSaveFailed => 'Zapisz awarię, spróbuj ponownie';

  @override
  String get saveChanges => 'Zapisz zmiany';

  @override
  String get invalidImageUrl => 'Nieprawidłowy adres URL obrazka';

  @override
  String get addProductImage => 'Dodaj obraz produktu';

  @override
  String get productName => 'Nazwa produktu';

  @override
  String get enterProductName => 'Wpisz nazwę produktu';

  @override
  String get fieldRequired => 'To pole jest wymagane';

  @override
  String get description => 'Opis';

  @override
  String get enterDescription => 'Wprowadź opis';

  @override
  String get price => 'Cena';

  @override
  String get invalidPrice => 'Proszę podać poprawną cenę';

  @override
  String get category => 'Kategoria';

  @override
  String get enterCategory => 'Wprowadź kategorię';

  @override
  String get imageUrl => 'URL obrazka';

  @override
  String get available => 'Dostępne';

  @override
  String get unavailable => 'Niedostępne';

  @override
  String get productAvailableHint =>
      'Włączenie / wyłączenie dostępności produktu';

  @override
  String get featuredProductHint => 'Pokaż ten produkt na stronie głównej';

  @override
  String get productUpdated => 'Produkt zaktualizowany pomyślnie';

  @override
  String get productCreated => 'Produkt wytworzony pomyślnie';

  @override
  String get noProductsFound => 'Nie znaleziono produktów';

  @override
  String get noResultsFound => 'Brak wyników';

  @override
  String get deleteProduct => 'Usuń produkt';

  @override
  String get areYouSureYouWantToDelete => 'Czy na pewno chcesz usunąć';

  @override
  String get areYouSureYouWantToLogout => 'Na pewno chcesz się wylogować?';

  @override
  String get productDeleted => 'Produkt usunięty';

  @override
  String get reservationDetails =>
      'Szczegółowe informacje dotyczące rezerwacji';

  @override
  String partyOf(Object count) {
    return 'Strona $count';
  }

  @override
  String atTime(Object time) {
    return 'o $time';
  }

  @override
  String onDate(Object date) {
    return 'dnia $date';
  }

  @override
  String table(Object number) {
    return 'Tabela $number';
  }

  @override
  String get seatInfo => 'Uszczelnienie informacji';

  @override
  String get noItems => 'Brak elementów';

  @override
  String get addItem => 'Dodaj element';

  @override
  String get removeItem => 'Usuń';

  @override
  String maxQuantity(Object quantity) {
    return 'Maks. $quantity';
  }

  @override
  String minQuantity(Object quantity) {
    return 'Min. $quantity';
  }

  @override
  String get monday => 'Poniedziałek';

  @override
  String get tuesday => 'Wtorek';

  @override
  String get wednesday => 'Środa';

  @override
  String get thursday => 'Czwartek';

  @override
  String get friday => 'Piątek';

  @override
  String get saturday => 'Sobota';

  @override
  String get sunday => 'Niedziela';

  @override
  String get tryDifferentDate => 'Spróbuj innej daty lub wielkości partii.';

  @override
  String get perGuest => 'za gościa';

  @override
  String get myFavorites => 'Moje ulubione';

  @override
  String get favoriteMerchants => 'Sprzedawcy';

  @override
  String get favoriteProviders => 'Sprzedawcy (usługi)';

  @override
  String get favoriteProducts => 'Produkty';

  @override
  String get noFavorites => 'Jeszcze żadnych ulubionych.';

  @override
  String get noFavoritesMessage =>
      'Stuknij ikonę serca przy dowolnym sklepie lub produkcie, aby zapisać go tutaj.';

  @override
  String get noFavoriteProvidersMessage =>
      'Dotknij każdego kupca, żeby go tu uratować.';

  @override
  String get noFavoriteMerchantsMessage =>
      'Dotknij serca w każdym sklepie, aby zapisać go tutaj.';

  @override
  String get noFavoriteProductsMessage =>
      'Dotknij serca na każdym produkcie, aby zapisać go tutaj.';

  @override
  String get addedToFavorites => 'Dodano do ulubionych';

  @override
  String get removedFromFavorites => 'Usunięty z ulubionych';

  @override
  String get favoritesTab => 'Ulubione';

  @override
  String get noGalleryImages => 'Jeszcze nie ma zdjęć z galerii.';

  @override
  String get addOns => 'Dodatki';

  @override
  String get orderCompletedTitle => 'Zamów miejsce!';

  @override
  String get orderCompletedMessage =>
      'Twoje zamówienie zostało złożone. Możesz je śledzić na bieżąco.';

  @override
  String estimatedArrivalTime(Object minutes) {
    return 'Szacunkowy przylot: $minutes min.';
  }

  @override
  String get glassCardLabel => 'Karta szklana';

  @override
  String get skeletonLoading => 'Ładowanie...';

  @override
  String get menuCategories => 'Kategorie';

  @override
  String get popularFirst => 'Popularny pierwszy';

  @override
  String get priceLowToHigh => 'Cena: od niskiej do wysokiej';

  @override
  String get priceHighToLow => 'Cena: od wysokiego do niskiego';

  @override
  String get filterByCategory => 'Filtr według kategorii';

  @override
  String itemAddedToCartSuccess(Object name) {
    return '$name dodany do koszyka';
  }

  @override
  String get viewFullMenuHint => 'Przeglądaj całe menu';

  @override
  String get restaurantGallery => 'Galeria restauracji';

  @override
  String get shareThisRestaurant => 'Podziel się tą restauracją z przyjaciółmi';

  @override
  String get reportIssue => 'Zgłoś wydanie';

  @override
  String get callRestaurant => 'Zadzwoń do restauracji';

  @override
  String get wallet => 'Portfel';

  @override
  String get availableBalance => 'Dostępne saldo';

  @override
  String get topUp => 'Doładuj';

  @override
  String get transactions => 'Transakcje';

  @override
  String get recentTransactions => 'Niedawne transakcje';

  @override
  String get noTransactions => 'Brak transakcji';

  @override
  String get topUpToGetStarted => 'Dopełnij portfel, aby zacząć';

  @override
  String get walletNoActivity => 'Twój portfel nie jest jeszcze aktywny.';

  @override
  String get selectAmount => 'Wybierz kwotę';

  @override
  String get bankTransfer => 'Przelew bankowy';

  @override
  String get confirmTopUp => 'Potwierdź górną część';

  @override
  String get loginToViewWallet =>
      'Proszę zalogować się, aby zobaczyć swój portfel';

  @override
  String get loginToViewFavorites =>
      'Proszę zalogować się, aby zobaczyć swoje ulubione';

  @override
  String get loginToViewReservations =>
      'Proszę zalogować się, aby zobaczyć swoje rezerwacje';

  @override
  String get loginToViewServiceBookings =>
      'Proszę zalogować się, aby zobaczyć swoje rezerwacje usług';

  @override
  String get loginToViewOrders =>
      'Proszę zalogować się, aby zobaczyć swoje zamówienia';

  @override
  String get loginToViewAddresses =>
      'Proszę zalogować się, aby zobaczyć swoje zapisane adresy';

  @override
  String get driverDashboard => 'Panel kuriera';

  @override
  String get deliveryAccess => 'Twój dostęp';

  @override
  String get deliveryAccessSubtitle => 'Profil operacyjny dostawy';

  @override
  String get accessManagedInAdmin =>
      'Zarządzanie rolą i pozwoleniami odbywa się w Delwaqty Podawać.';

  @override
  String get ownerFullControl =>
      'Właściciel - pełna kontrola operacyjna dostawy.';

  @override
  String get accessRole => 'Obecna rola';

  @override
  String get accessStatus => 'Stan';

  @override
  String get accessUnavailable => 'Szczegóły dostępu są teraz niedostępne.';

  @override
  String get online => 'Online';

  @override
  String get offline => 'Offline';

  @override
  String get totalDeliveries => 'Dostawy ogółem';

  @override
  String get earnings => 'Zyski';

  @override
  String get vehicleInfo => 'Informacje o pojeździe';

  @override
  String get availableDeliveries => 'Dostępne dostawy';

  @override
  String get todayRevenue => 'Dochody Todays';

  @override
  String get pendingOrders => 'Zamówienia oczekujące';

  @override
  String get inProgress => 'W toku';

  @override
  String fieldRequiredWithName(Object field) {
    return '$field jest wymagane';
  }

  @override
  String get emailRequired => 'Email jest wymagany';

  @override
  String get emailInvalid => 'Wpisz poprawny adres e @-@ mail';

  @override
  String get phoneRequired => 'Wymagany jest numer telefonu';

  @override
  String get phoneInvalid => 'Wprowadź poprawny numer telefonu';

  @override
  String get passwordRequired => 'Wymagane jest hasło';

  @override
  String get passwordTooShort => 'Hasło musi mieć co najmniej 8 znaków';

  @override
  String fieldMustBeAtLeast(Object field, Object min) {
    return '$field musi być co najmniej $min znaki';
  }

  @override
  String fieldMustBeAtMost(Object field, Object max) {
    return '$field musi być co najwyżej $max znaki';
  }

  @override
  String get passwordsDoNotMatch => 'Hasła nie pasują';

  @override
  String get security => 'Bezpieczeństwo';

  @override
  String get privacy => 'Prywatność';

  @override
  String get changePassword => 'Zmień hasło';

  @override
  String get loginActivity => 'Aktywność logowania';

  @override
  String get dataPrivacy => 'Dane: Prywatność';

  @override
  String get locationSharing => 'Udostępnianie lokalizacji';

  @override
  String get notificationPreferences => 'Preferencje dotyczące powiadomień';

  @override
  String get sharePhoneWithCaptain => 'Podziel się moim numerem z kurierem';

  @override
  String get sharePhoneWithCaptainSubtitle =>
      'Off by default. Włącz go, żeby pokazać swój numer kurierowi i sklepowi, kiedy będzie zamówienie.';

  @override
  String get phoneShareTitle => 'Podzielisz się swoim numerem z kurierem?';

  @override
  String get phoneShareBody =>
      'Kurier może zadzwonić, jeśli nie znajdą adresatów. Dzielimy ją tylko na to zamówienie.';

  @override
  String get phoneShareAction => 'Podziel się moim numerem';

  @override
  String get phoneShareNotNow => 'Nie teraz.';

  @override
  String get phoneShareDone =>
      'Twój numer został udostępniony kurierowi dla tego zamówienia.';

  @override
  String get captainSharePhoneSetting => 'Podziel się moim numerem z klientem';

  @override
  String get captainSharePhoneSettingSubtitle =>
      'Off by default. Włącz go, aby pokazać swój numer klientowi podczas dostawy.';

  @override
  String get captainPhoneShareTitle => 'Podziel się swoim numerem z klientem?';

  @override
  String get captainPhoneShareBody =>
      'Mogą do ciebie zadzwonić, jeśli nie znajdą pickupu. Dzielimy ją tylko na to zamówienie.';

  @override
  String get captainPhoneShareDone =>
      'Twój numer jest udostępniany klientowi w tym zleceniu.';

  @override
  String get currentLocation => 'Bieżąca lokalizacja';

  @override
  String get whereTo => 'Gdzie?';

  @override
  String get work => 'Pracy';

  @override
  String get economy => 'Gospodarka';

  @override
  String get comfort => 'Komfort';

  @override
  String get premium => 'Premia';

  @override
  String get rateDriverPrompt => 'Jak twój kierowca?';

  @override
  String get addFeedback => 'Dodaj swoją opinię…';

  @override
  String get submitRating => 'Prześlij rating';

  @override
  String get pickup => 'Odbiór osobisty';

  @override
  String get dropoff => 'Dostawa pod adres';

  @override
  String get distance => 'Odległość';

  @override
  String get time => 'Czas';

  @override
  String get type => 'Rodzaj';

  @override
  String get close => 'Zamknij';

  @override
  String get driverArriving => 'Przyjeżdża kierowca.';

  @override
  String get arrived => 'Przybył';

  @override
  String get driverEnRoute => 'Kierowca jest w drodze';

  @override
  String get cancelReasonWrongAddress => 'Niewłaściwy adres wprowadzony';

  @override
  String get cancelReasonChangedMind => 'Zmieniłem zdanie.';

  @override
  String get cancelReasonDriverDelay => 'Kierowca trwa zbyt długo.';

  @override
  String get cancelReasonOther => 'Inny powód';

  @override
  String get cheapest => 'Najtańsze';

  @override
  String get medium => 'Samochód średniej wielkości';

  @override
  String get luxury => 'Luksusowy samochód';

  @override
  String get enterDestination => 'Wpisz adres docelowy';

  @override
  String get savedPlace => 'Ocalone miejsce';

  @override
  String get setDestination => 'Ustaw cel';

  @override
  String get destination => 'Miejsce przeznaczenia';

  @override
  String get matched => 'Dopasowany sterownik';

  @override
  String get pleaseLogIn => 'Proszę zalogować się.';

  @override
  String errorWithMessage(Object message) {
    return 'Błąd: $message';
  }

  @override
  String get becomeADriver => 'Zostań kierowcą';

  @override
  String get joinFleetSubtitle => 'Dołącz do naszej floty i zacznij zarabiać';

  @override
  String get registerNow => 'Zarejestruj się teraz';

  @override
  String get notSet => 'Nieustawione';

  @override
  String get clear => 'Czysto.';

  @override
  String get dateOfBirth => 'Data urodzenia';

  @override
  String get dateOfBirthPrivacy =>
      'Twoja data urodzenia jest prywatna. Jest on używany tylko do przyznawania nagród urodzinowych i nigdy nie jest pokazywany innym użytkowników.';

  @override
  String get verificationRejectedTitle => 'Odrzucona weryfikacja';

  @override
  String get verificationRejectedMessage =>
      'Twoje dokumenty rejestracyjne zostały odrzucone. Proszę skontaktować się ze wsparciem pomocy lub spróbować zarejestrować ponownie.';

  @override
  String verificationRejectionReason(Object reason) {
    return 'Uzasadnienie: $reason';
  }

  @override
  String get verificationRejectReasonTitle => 'Powód odrzucenia';

  @override
  String get verificationRejectReasonHint =>
      'Wymagane. Zostanie to pokazane członkowi.';

  @override
  String get reapplyVerification => 'Ponowne zastosowanie';

  @override
  String get reapplyVerificationConfirmation =>
      'Złożyć ponowny wniosek z nowymi dokumentami?';

  @override
  String get reapplyVerificationSuccess =>
      'Weryfikacja ponownie zgłoszona do przeglądu';

  @override
  String get verificationReapplyFailed =>
      'Nie udało się ponownie przeprowadzić weryfikacji. Proszę spróbować jeszcze raz.';

  @override
  String get noDeliveriesAvailable => 'Brak dostaw';

  @override
  String get enterValidAmount => 'Wprowadź poprawną kwotę większą niż zero';

  @override
  String get topUpSuccessful => 'Top- up udany';

  @override
  String topUpFailed(Object error) {
    return 'Nie powiodło się: $error';
  }

  @override
  String get applePay => 'Apple Pay';

  @override
  String get noTrackingData => 'Brak danych śledzących';

  @override
  String get trackingUpdatesHint => 'Aktualizacje śledzenia pojawią się tutaj.';

  @override
  String get user => 'Użytkownik';

  @override
  String get justNow => 'Przed chwilą.';

  @override
  String get currencySymbol => 'EGP';

  @override
  String amountWithCurrency(Object amount, Object currency) {
    return '$amount $currency';
  }

  @override
  String get goOnline => 'Przejdź online';

  @override
  String get goOffline => 'Przejdź offline';

  @override
  String get youAreOnline => 'Jesteś online';

  @override
  String get youAreOffline => 'Jesteś offline';

  @override
  String get arrivedAtPickup => 'Przyjechał w pickup';

  @override
  String get waitingForPassenger => 'Czekanie na klienta';

  @override
  String get enterPickupOtp => 'Wprowadź kod odbioru';

  @override
  String get otpVerification => 'Kod weryfikacji';

  @override
  String get invalidOtp => 'Nieprawidłowy kod';

  @override
  String get todayEarnings => 'Dzisiaj';

  @override
  String get weeklyEarnings => 'Ten tydzień';

  @override
  String get monthlyEarnings => 'W tym miesiącu';

  @override
  String get withdraw => 'Wypłać';

  @override
  String get withdrawRequest => 'Wycofaj wniosek';

  @override
  String get bonuses => 'Bonusy';

  @override
  String get driverDocuments => 'Dokumenty';

  @override
  String get drivingLicense => 'Prawo jazdy';

  @override
  String get vehicleRegistration => 'Rejestracja pojazdu';

  @override
  String get identityDocument => 'Dokument tożsamości';

  @override
  String get uploadDocument => 'Wyślij dokument';

  @override
  String get verificationPending => 'Oczekiwanie';

  @override
  String get rejected => 'Odrzucone';

  @override
  String get deliveryHub => 'Hub dostawy';

  @override
  String get vehicleManagement => 'Zarządzanie pojazdem';

  @override
  String get addVehicle => 'Dodaj pojazd';

  @override
  String get vehicleModel => 'Wzór pojazdu';

  @override
  String get vehiclePlateLabel => 'Numer tablicy';

  @override
  String get vehicleColorLabel => 'Kolor';

  @override
  String get searchingForDriver => 'Szukam pobliskiego kierowcy...';

  @override
  String get driverOnTheWay => 'Kierowca jest w drodze.';

  @override
  String get driverArrived => 'Twój kierowca przyjechał.';

  @override
  String get distanceLabel => 'Odległość';

  @override
  String get minutesShort => 'min.';

  @override
  String get kmShort => 'km';

  @override
  String get savedPlaces => 'Zapisane miejsca';

  @override
  String get addHome => 'Dodaj do domu';

  @override
  String get addWork => 'Dodaj pracę';

  @override
  String get homeAddress => 'Spis treści';

  @override
  String get workAddress => 'Pracy';

  @override
  String get favoritePlaces => 'Ulubione miejsca';

  @override
  String get searchDestination => 'Gdzie?';

  @override
  String get confirmPickup => 'Potwierdź odbiór';

  @override
  String get promoCode => 'Kod promo';

  @override
  String get applyPromo => 'Zastosuj';

  @override
  String get promoApplied => 'Promo stosowane';

  @override
  String get promoInvalid => 'Nieprawidłowy kod promo';

  @override
  String get copyCode => 'Kopiuj kod';

  @override
  String get codeCopied => 'Kod przyjęty!';

  @override
  String get dataExported => 'Twoje dane zostały skopiowane do schowka';

  @override
  String get cash => 'Gotówka';

  @override
  String get card => 'Karta';

  @override
  String get rateYourDriver => 'Oceń swojego kierowcę';

  @override
  String get complaint => 'Skarga';

  @override
  String get fileComplaint => 'Złóż zażalenie';

  @override
  String get support => 'Pomoc';

  @override
  String get favoriteDrivers => 'Ulubione sterowniki';

  @override
  String daysAgo(Object count) {
    return '$count d temu';
  }

  @override
  String hoursAgo(Object count) {
    return '$count godz. temu';
  }

  @override
  String minutesAgo(Object count) {
    return '$count min temu';
  }

  @override
  String get weekdayMon => 'Pon';

  @override
  String get weekdayTue => 'Wtyczka';

  @override
  String get weekdayWed => 'Środ';

  @override
  String get weekdayThu => 'Czw';

  @override
  String get weekdayFri => 'Pt';

  @override
  String get weekdaySat => 'Sob';

  @override
  String get weekdaySun => 'Słońce';

  @override
  String get comingSoon => 'Już niedługo.';

  @override
  String get builtWithLove => 'Zbudowany z miłości przez Delwaqty zespół';

  @override
  String get dataCreditsTitle => 'Kredyty na dane';

  @override
  String get dataCreditsBody =>
      'Granice i nazwy miejsc: OCHA COD-AB Egypt (CC BY-IGO)\nNazwy miejsc: GeoNames (CC BY 4.0) i współtwórcy OpenStreetMap (ODbL)';

  @override
  String get pageNotFound => 'Nie znaleziono strony';

  @override
  String get driverFound => 'Kierowca odnaleziony!';

  @override
  String get noDriversFound =>
      'W pobliżu nie ma wolnych kierowców. Proszę spróbować jeszcze raz.';

  @override
  String get pickupCode => 'Kod odbioru';

  @override
  String get shareCodeWithDriver => 'Podziel się tym kodem z kierowcą w pickup';

  @override
  String get luggage => 'Bagaż';

  @override
  String get choosePayment => 'Metoda płatności';

  @override
  String get promoRemoved => 'Promo usunięte';

  @override
  String get confirmDestination => 'Potwierdź miejsce przeznaczenia';

  @override
  String get waitingForAcceptance =>
      'Kontaktując się z pobliskimi kierowcami...';

  @override
  String driversNearby(Object count) {
    return '$count kierowcy w pobliżu';
  }

  @override
  String get yourDriver => 'Twój kierowca';

  @override
  String get vehicleDetails => 'Szczegóły dotyczące pojazdu';

  @override
  String arrivesInMinutes(Object minutes) {
    return 'Przybywa $minutes min.';
  }

  @override
  String get loadingMap => 'Wczytywanie map...';

  @override
  String seatsAndBags(Object bags, Object seats) {
    return '$seats fotele, $bags worki';
  }

  @override
  String seatsOnly(Object seats) {
    return '$seats siedzenia';
  }

  @override
  String get documents => 'Dokumenty';

  @override
  String get performance => 'Wydajność';

  @override
  String get ratings => 'Opinie';

  @override
  String get navigate => 'Nawigacja';

  @override
  String get arrive => 'Przyjazd';

  @override
  String get incomingRequest => 'Żądanie jazdy przychodzącej';

  @override
  String get estimatedEarnings => 'Szacunkowe dochody';

  @override
  String get acceptanceRate => 'Współczynnik akceptacji';

  @override
  String get pendingWithdrawals => 'W oczekiwaniu na wycofanie';

  @override
  String get withdrawFunds => 'Wycofanie środków';

  @override
  String get requestWithdrawal => 'Wniosek o wycofanie';

  @override
  String get withdrawalRequested => 'Wniosek o wycofanie';

  @override
  String get earningsCredited => 'Zyski zaksięgowane';

  @override
  String get waitingForRides => 'Oczekiwanie na wnioski o dostawy';

  @override
  String get goOnlineToReceive => 'Idź online, aby otrzymywać wnioski o jazdę';

  @override
  String get arrivingAtPickup => 'Kierunek do pickupa';

  @override
  String get enterOtpToStart =>
      'Wprowadź kod Customerpresents, aby rozpocząć dostawę';

  @override
  String get confirmArrival => 'Przybyłem.';

  @override
  String get away => 'stąd';

  @override
  String get plateNumber => 'Numer tablicy';

  @override
  String get vehicleMake => 'Marka';

  @override
  String get phoneNumber => 'Numer telefonu';

  @override
  String get seats => 'Siedzenia';

  @override
  String get withdrawalMethod => 'Metoda wycofania';

  @override
  String get minimumFareNotMet => 'Minimalna kwota dostawy niespełniona';

  @override
  String get amountExceedsBalance => 'Kwota przekracza saldo';

  @override
  String get enterAmount => 'Wprowadź kwotę';

  @override
  String get earningsHistory => 'Historia zarobków';

  @override
  String get trip => 'Podróż';

  @override
  String get bonus => 'Bonus';

  @override
  String get withdrawalType => 'Wycofanie';

  @override
  String get adjustment => 'Dostosowanie';

  @override
  String get driverBusy => 'Masz już aktywną podróż.';

  @override
  String get done => 'Gotowe';

  @override
  String get recentSearches => 'Najnowsze';

  @override
  String get favorites => 'Ulubione';

  @override
  String get airport => 'Lotnisko';

  @override
  String get hospital => 'Szpital';

  @override
  String get shopping => 'Zakupy';

  @override
  String get more => 'Więcej';

  @override
  String get searchResults => 'Wyniki';

  @override
  String get searchOnMap => 'Ustaw na mapie';

  @override
  String get chooseOnMap => 'Wybierz na mapie';

  @override
  String get saveThisPlace => 'Ocal to miejsce.';

  @override
  String get clearAll => 'Wyczyść wszystko';

  @override
  String get networkError => 'Błąd sieci. Sprawdź połączenia.';

  @override
  String get replySent => 'Odpowiedź wysłana';

  @override
  String get updatedSuccessfully => 'Aktualizacja pomyślnie';

  @override
  String get tryAgain => 'Spróbuj jeszcze raz';

  @override
  String get addFavorite => 'Dodaj ulubione';

  @override
  String get removeFavorite => 'Usuń';

  @override
  String get placeSaved => 'Miejsce zapisane';

  @override
  String get locationServicesOff => 'Usługi lokalizacyjne wyłączone';

  @override
  String get rateLimitReached => 'Za dużo żądań, proszę poczekać chwilę.';

  @override
  String get confirmLocation => 'Potwierdź lokalizację';

  @override
  String get setOnMap => 'Ustaw na mapie';

  @override
  String get searchPlaceholderCity => 'Szukaj miejsca lub adresu';

  @override
  String get onboardingCompleted => 'Wsiadanie na pokład zakończone';

  @override
  String get onboardingTitle => 'Rejestracja dostawy';

  @override
  String get personalInfo => 'Dane osobowe';

  @override
  String get nationalId => 'Krajowy numer identyfikacyjny';

  @override
  String get profilePhoto => 'Zdjęcie profilu';

  @override
  String get uploadPhoto => 'Wyślij zdjęcie';

  @override
  String get uploadDrivingLicense => 'Wyślij licencję na jazdę';

  @override
  String get uploadVehicleRegistration => 'Prześlij rejestrację pojazdu';

  @override
  String get insurance => 'Ubezpieczenie';

  @override
  String get uploadInsurance => 'Wyślij dokument ubezpieczenia';

  @override
  String get vehicleCategory => 'Kategoria pojazdu';

  @override
  String get vehicleTukTuk => 'Tuk Tuk';

  @override
  String get vehicleTricycle => 'Cykl tricykliczny';

  @override
  String get vehicleMotorcycle => 'Motocykl';

  @override
  String get vehicleScooter => 'Skuter';

  @override
  String get vehicleElectricScooter => 'Elektryczny skuter';

  @override
  String get vehicleMiniScooter => 'Mini skuter';

  @override
  String get vehicleBicycle => 'Rower';

  @override
  String get vehicleCar => 'Samochód';

  @override
  String get vehicleVan => 'Furgonetka';

  @override
  String get vehiclePickup => 'Odbieranie';

  @override
  String get vehicleLightTransport => 'Transport lekki';

  @override
  String get vehicleYear => 'Rok pojazdu';

  @override
  String get vehicleColor => 'Kolor pojazdu';

  @override
  String get next => 'Dalej';

  @override
  String get previous => 'Poprzedni';

  @override
  String get submitRegistration => 'Zgłoś rejestrację';

  @override
  String get registrationSubmitted => 'Rejestracja przedłożona pomyślnie';

  @override
  String get registrationPendingApproval =>
      'Twoja rejestracja jest w oczekiwaniu na zgodę administratora';

  @override
  String get editVehicle => 'Edytuj pojazd';

  @override
  String get vehicleActive => 'Aktywne';

  @override
  String get vehicleInactive => 'Nieaktywne';

  @override
  String get vehicleVerified => 'Zweryfikowane';

  @override
  String get vehicleNotVerified => 'Niezweryfikowane';

  @override
  String get noVehicles => 'Nie zarejestrowano jeszcze pojazdów';

  @override
  String get documentManagement => 'Zarządzanie dokumentami';

  @override
  String get vehiclePhoto => 'Zdjęcie pojazdu';

  @override
  String get documentPending => 'W oczekiwaniu na przegląd';

  @override
  String get documentVerified => 'Zweryfikowane';

  @override
  String get documentRejected => 'Odrzucone';

  @override
  String get noDocuments => 'Nie wysłano jeszcze żadnych dokumentów';

  @override
  String get replaceDocument => 'Zastąp dokument';

  @override
  String get expiresOn => 'Wygasa';

  @override
  String get rejectionReason => 'Powód odrzucenia';

  @override
  String get walletBreakdown => 'Podział portfela';

  @override
  String get bonusBalance => 'Bonusy';

  @override
  String get incentiveBalance => 'Zachęty';

  @override
  String get totalWithdrawn => 'Całkowite wycofane';

  @override
  String get cancellationRate => 'Wskaźnik anulowania';

  @override
  String stepOf(Object current, Object total) {
    return 'Krok $current z $total';
  }

  @override
  String get tapToUpload => 'Dotknij do wysłania';

  @override
  String get uploadComingSoon => 'Funkcje wysyłania będą dostępne wkrótce';

  @override
  String get tawsila => 'Jazda';

  @override
  String get tawsilaDesc => 'Zarezerwuj swoją jazdę w każdej chwili';

  @override
  String get directDelivery => 'Dostawa bezpośrednia';

  @override
  String get whereToDeliver => 'Gdzie dostarczyć?';

  @override
  String get pickupFrom => 'Odebrać?';

  @override
  String get describeYourOrder => 'Opisz swoje zamówienie';

  @override
  String get requestDelivery => 'Dostawa wniosku';

  @override
  String get superAdmin => 'SuperAdmin';

  @override
  String get deliverTo => 'Dostarcz do';

  @override
  String get setMyLocation => 'Ustaw moją lokalizację';

  @override
  String get placeDescription => 'Opisz lokalizację lub punkt orientacyjny';

  @override
  String get placeDescriptionHint =>
      'Egzamin: Obok supermarketu, budynek 5, mieszkanie 3';

  @override
  String get customerPhone => 'Numer telefonu';

  @override
  String get customerPhoneHint => 'Twój numer telefonu dla kierowcy';

  @override
  String get saveNumber => 'Zapisz numer';

  @override
  String get numberSaved => 'Zapisany numer telefonu';

  @override
  String get shoppingList => 'Lista zakupów';

  @override
  String get itemName => 'Nazwa pozycji';

  @override
  String get itemPrice => 'Szacunkowa cena';

  @override
  String get itemQuantity => 'Ilość';

  @override
  String get approvePurchase => 'Zaproszenie na zakup';

  @override
  String get rejectPurchase => 'Odrzuć';

  @override
  String get totalCost => 'Całkowity koszt';

  @override
  String get serviceFee => 'Opłata za usługę';

  @override
  String get grandTotal => 'Suma całkowita';

  @override
  String get invoice => 'Faktura';

  @override
  String get invoiceDetails => 'Szczegóły dotyczące faktury';

  @override
  String get previousOrders => 'Moje poprzednie zamówienia';

  @override
  String get noPreviousOrders => 'Brak poprzednich zamówień';

  @override
  String get priceListReceived => 'Otrzymany cennik';

  @override
  String get priceListDescription =>
      'Proszę dokonać przeglądu kosztów i zatwierdzić';

  @override
  String get orderItems => 'Pozycje zamówienia';

  @override
  String get priceBreakdown => 'Podział cen';

  @override
  String get deliveryCostLabel => 'Dostawa';

  @override
  String get serviceFeeLabel => 'Usługa';

  @override
  String get errorLoadingData => 'Błąd podczas wczytywania danych';

  @override
  String get family => 'Rodzina';

  @override
  String get friend => 'Przyjaciel';

  @override
  String get colleague => 'Kolega';

  @override
  String get other => 'Inne';

  @override
  String get call => 'Zadzwoń';

  @override
  String get pushNotification => 'Przyj';

  @override
  String get both => 'Oba';

  @override
  String get deleteContact => 'Usuń kontakt';

  @override
  String deleteContactConfirmation(Object name) {
    return 'Usuń $name Z twoich zaufanych kontaktów?';
  }

  @override
  String get editContact => 'Edytuj kontakt';

  @override
  String get name => 'Nazwa';

  @override
  String get emailOptional => 'Adres e @-@ mail ( optional )';

  @override
  String get relationship => 'Związek';

  @override
  String get notificationMethod => 'Metoda powiadamiania';

  @override
  String get notificationsDisabled => 'Wyłączone';

  @override
  String get editLabel => 'Edycja';

  @override
  String get saveLabel => 'Zapisz';

  @override
  String get deleteLabel => 'Usuń';

  @override
  String get unitKg => 'Kg';

  @override
  String get unitPiece => 'Kawałek';

  @override
  String get unitNone => 'Brak';

  @override
  String get pieceUnitBox => 'Pole';

  @override
  String get pieceUnitCarton => 'Karton';

  @override
  String get pieceUnitLiter => 'Litr';

  @override
  String get selectUnit => 'Jednostka';

  @override
  String get weightNone => 'Brak frakcji';

  @override
  String get weightQuarter => 'Ćwierć kg';

  @override
  String get weightHalf => 'Pół kg';

  @override
  String get weightThird => 'Trzeci kg';

  @override
  String get weightThreeQuarters => 'Trzy czwarte kg';

  @override
  String get weightEighth => 'Ósma kg';

  @override
  String get weightFifth => 'Piąty kg';

  @override
  String get weightBundle => 'Paleta';

  @override
  String get gettingLocation => 'Dostaję lokalizację...';

  @override
  String get locationError => 'Nie można uzyskać lokalizacji';

  @override
  String get accuracyInsufficient =>
      'Obecna dokładność jest niewystarczająca 1 m. Przesuń się w pobliżu okna lub przejdź do otwartej przestrzeni i spróbuj ponownie.';

  @override
  String get improvingAccuracy => 'Poprawa dokładności lokalizacji...';

  @override
  String get retryLocation => 'Ponów';

  @override
  String get retryNow => 'Retry teraz';

  @override
  String get trackingNotFound =>
      'Dostawa nie została założona. Mógł zostać odwołany lub ukryty.';

  @override
  String get trackingLoadTimeout =>
      'Wciąż załadowuje przesyłkę. Sprawdź połączenie i spróbuj ponownie.';

  @override
  String get yesterday => 'Wczoraj';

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
      'Delwaqty jest wszystkie @-@ in- jeden usług i platformy dostawy. Łączymy Cię z najlepszymi restauracjami i sklepami w Twojej okolicy dla szybkiej i niezawodnej usługi.';

  @override
  String get supportEmailAddress => 'support@delwaqty.com';

  @override
  String get driverManagement => 'Zarządzanie dostawami';

  @override
  String get active => 'Aktywne';

  @override
  String get accountDeactivated => 'Dezaktywowane';

  @override
  String get searchDrivers => 'Szukaj po imieniu lub pod telefonem...';

  @override
  String get noAdminDriversFound => 'Nie znaleziono kierowców';

  @override
  String get noDriversMatch =>
      'Żadne sterowniki nie odpowiadają kryteriom wyszukiwania.';

  @override
  String get suspended => 'Zawieszone';

  @override
  String get tripsLabel => 'wycieczki';

  @override
  String get plateLabel => 'Płyta:';

  @override
  String get searching => 'Poszukiwanie';

  @override
  String get completed => 'Zakończono';

  @override
  String get seated => 'Siedzenie';

  @override
  String get assigned => 'Przyznane';

  @override
  String get deliveryManagement => 'Zarządzanie dostawami';

  @override
  String get food => 'Jedzenie';

  @override
  String get parcel => 'Paczka';

  @override
  String get package => 'Pakiet';

  @override
  String get noDeliveriesFound => 'Nie znaleziono dostaw';

  @override
  String get noDeliveriesCreated => 'Jeszcze nie stworzono żadnych dostaw.';

  @override
  String get noDeliveriesSelectedType => 'Brak dostaw z wybranym typem usługi.';

  @override
  String get deliveryNumber => 'Dostawa #';

  @override
  String get from => 'Od';

  @override
  String get to => 'Do';

  @override
  String get updateStatus => 'Aktualizuj status';

  @override
  String get markPickedUp => 'Mark podniósł';

  @override
  String get revenueOverview => 'Przegląd dochodów';

  @override
  String get revenueChart => 'Wykres dochodów';

  @override
  String get orderTrends => 'Trendy zamówień';

  @override
  String get zeroOrdersToday => '0 zamówień dzisiaj';

  @override
  String get peakHours => 'Godziny szczytu';

  @override
  String get topMerchants => 'Najlepsi sprzedawcy';

  @override
  String get noDataYet => 'Brak danych';

  @override
  String get merchantPerformancePlaceholder =>
      'Pojawią się tu dane dotyczące wydajności kupca.';

  @override
  String get driverPerformance => 'Wydajność dostawy';

  @override
  String get driverPerformancePlaceholder =>
      'Wskaźniki wydajności dostawy pojawią się tutaj.';

  @override
  String get typeSupermarket => 'Supermarket';

  @override
  String get typeFruits => 'Owoce i warzywa';

  @override
  String get typeMeat => 'Drób mięsny';

  @override
  String get typeSeafood => 'Owoce morza';

  @override
  String get typeSweets => 'Słodycze';

  @override
  String get typeClothing => 'Odzież';

  @override
  String get typeShoes => 'Buty';

  @override
  String get typeMobile => 'Telefon';

  @override
  String get typeAppliances => 'Urządzenia';

  @override
  String get typeCafe => 'Kawiarnia';

  @override
  String get typePetShop => 'Sklep dla zwierząt domowych';

  @override
  String get typeFitness => 'Fitness';

  @override
  String get typeGas => 'Gaz';

  @override
  String get typeCarwash => 'Myjnia samochodowa';

  @override
  String get typePerfumes => 'Perfumy';

  @override
  String get typeAdvertising => 'Promocja reklam';

  @override
  String get typeSpices => 'Przyprawy';

  @override
  String get typeDairy => 'Produkty mleczarskie';

  @override
  String get typeAccessories => 'Akcesoria dla kobiet';

  @override
  String get typeButcher => 'Rzeźnik';

  @override
  String get typeVegetables => 'Warzywa owocowe';

  @override
  String get tosLastUpdated => 'Ostatnia aktualizacja: 1 stycznia 2025';

  @override
  String get tosSection1Title => '1. Akceptacja warunków';

  @override
  String get tosSection1Body =>
      'Poprzez dostęp lub korzystanie z Delwaqty aplikacja i usługi, zgadzasz się być związany niniejszych Warunków Usługi. Jeśli nie zgadzasz się na te terminy, nie korzystaj z naszych usług. Zastrzegamy sobie prawo do zmiany tych terminów w każdej chwili, a dalsze korzystanie z usługi oznacza akceptację wszelkich zmian.';

  @override
  String get tosSection2Title => '2. Opis usługi';

  @override
  String get tosSection2Body =>
      'Delwaqty zapewnia platformę na żądanie łączącą użytkowników z lokalnymi restauracjami, sklepami i dostawcami dostaw żywności, zamówień i usług dostawczych. Działamy jako pośrednik między klientami a dostawcami usług i nie świadczymy bezpośrednio usług dostawczych.';

  @override
  String get tosSection3Title => '3. Konta użytkowników';

  @override
  String get tosSection3Body =>
      'Musisz utworzyć konto do użycia Delwaqty usługi. Użytkownik jest odpowiedzialny za zachowanie poufności swoich danych uwierzytelniających oraz za wszystkie działania, które mają miejsce na jego rachunku. Użytkownik wyraża zgodę na dostarczanie dokładnych i kompletnych informacji podczas rejestracji oraz na aktualizowanie informacji dotyczących swojego konta. Musisz mieć co najmniej 18 lat, aby utworzyć konto.';

  @override
  String get tosSection4Title => '4. Zamówienia Płatności';

  @override
  String get tosSection4Body =>
      'Kiedy złożysz zamówienie Delwaqty, zgadzasz się zapłacić całkowitą kwotę wykazaną w kasie, w tym cenę pozycji, opłata za dostawę, opłata za usługę i wszelkie obowiązujące podatki. Płatności są dokonywane w gotówce do kuriera dostawy na dostawy. Ceny mogą się różnić w zależności od lokalizacji, popytu i ofert promocyjnych. Refundacje podlegają naszej polityce zwrotu.';

  @override
  String get tosSection5Title => '5. Dostawa Usługi';

  @override
  String get tosSection5Body =>
      'Wnioski o dostawy i usługi są dostarczane przez niezależnych kierowców i handlowców. Delwaqty Ułatwia połączenie, ale nie odpowiada za jakość, bezpieczeństwo lub legalność świadczonych usług. Szacunkowy czas dostawy i przyjazdu są przybliżone i niezagwarantowane. Użytkownicy muszą zapewnić dokładne pickup i drop- off lokalizacji.';

  @override
  String get tosSection6Title => '6. Prywatność';

  @override
  String get tosSection6Body =>
      'Twoje użycie Delwaqty jest również zarządzany przez naszą Politykę Prywatności. Korzystając z naszych usług, wyrażasz zgodę na gromadzenie i wykorzystywanie danych osobowych zgodnie z opisem w Polityce Prywatności. Zbieramy dane niezbędne do zapewnienia i poprawy naszych usług, w tym dane dotyczące lokalizacji usług dostawczych.';

  @override
  String get tosSection7Title => '7. Ograniczenie odpowiedzialności';

  @override
  String get tosSection7Body =>
      'W maksymalnym zakresie dozwolonym przez prawo, Delwaqty nie ponosi odpowiedzialności za żadne szkody niebezpośrednie, dodatkowe, specjalne lub następcze wynikające z lub związane z korzystaniem z naszych usług. Nasza całkowita odpowiedzialność nie może przekraczać kwoty, którą zapłaciłeś za daną usługę stanowiącą podstawę roszczenia. Nie jesteśmy odpowiedzialni za opóźnienia, odwołania lub problemy jakościowe spowodowane przez dostawców z krajów trzecich.';

  @override
  String get ppLastUpdated => 'Ostatnia aktualizacja: 1 stycznia 2025';

  @override
  String get ppSection1Title => '1. Informacje, które zbieramy';

  @override
  String get ppSection1Body =>
      'Zbieramy informacje, które dostarczasz bezpośrednio, w tym nazwę, adres e @-@ mail, numer telefonu, informacje o płatnościach i adresy dostawk. adres e @-@ mail Zbieramy również informacje o urządzeniu, takie jak typ urządzenia, system operacyjny i niepowtarzalne identyfikatory urządzenia. Podczas korzystania z naszych usług automatycznie zbieramy dane lokalizacyjne i informacje dotyczące wykorzystania, takie jak historia zamówień i preferencje.';

  @override
  String get ppSection2Title => '2. Jak wykorzystujemy Twoje informacje';

  @override
  String get ppSection2Body =>
      'Wykorzystujemy Państwa informacje do dostarczania, utrzymywania i ulepszania naszych usług, transakcji procesowych, wysyłania aktualizacji zamówień i powiadomień, personalizacji swoich doświadczeń, wykrywania i zapobiegania oszustwom oraz komunikowania się z Państwem na temat promocji i aktualizacji. Możemy również używać zagregowanych i anonimowych danych do analizy i poprawy usług.';

  @override
  String get ppSection3Title => '3. Dane dotyczące lokalizacji';

  @override
  String get ppSection3Body =>
      'Delwaqty gromadzi i wykorzystuje dane o lokalizacji do świadczenia usług dostawczych. Mamy dostęp do Twojej lokalizacji na pierwszym planie, gdy zażądasz usługi i może zebrać przybliżoną lokalizację w tle dla optymalizacji usług. Możesz kontrolować dostęp do lokalizacji poprzez ustawienia urządzenia, ale wyłączenie lokalizacji może ograniczyć funkcjonalność naszych usług.';

  @override
  String get ppSection4Title => '4. Udostępnianie danych';

  @override
  String get ppSection4Body =>
      'Dzielimy się informacjami z kierowcami i handlowcami tylko tak, jak to konieczne, aby zrealizować Twoje zamówienia np., Twoje nazwisko i adres dostawy dla dostawy. Możemy dzielić się danymi z procesorami płatniczymi, dostawcami usług w chmurze i usługami analitycznymi. Nie sprzedajemy Państwa danych osobowych osobom trzecim w celach marketingowych.';

  @override
  String get ppSection5Title => '5. Bezpieczeństwo danych';

  @override
  String get ppSection5Body =>
      'Wdrażamy standardowe środki bezpieczeństwa dla przemysłu w celu ochrony Twoich informacji osobistych, w tym szyfrowania w tranzycie i w czasie odpoczynku, bezpiecznych usług i regularnych kontroli bezpieczeństwa. Podczas gdy staramy się chronić Państwa dane, żadna metoda elektronicznej transmisji lub przechowywania nie jest w 100 % bezpieczna i nie możemy zagwarantować absolutnego bezpieczeństwa.';

  @override
  String get ppSection6Title => '6. Twoje prawa';

  @override
  String get ppSection6Body =>
      'Masz prawo do dostępu, sprostowania lub usunięcia swoich danych osobowych w dowolnym momencie za pośrednictwem ustawionej aplikacji. Możesz również poprosić o kopię swoich danych, zrezygnować z komunikacji marketingowej i kontrolować swoje preferencje prywatności. Aby korzystać z tych praw, skontaktuj się z nami na support@delwaqty.com.';

  @override
  String get ppSection7Title => '7. Prywatność dzieci';

  @override
  String get ppSection7Body =>
      'Delwaqty usługi nie są przeznaczone dla osób poniżej 18. roku życia. Nie zbieramy świadomie danych osobowych od dzieci. Jeżeli uświadomimy sobie, że dziecko dostarczyło nam osobiste informacje, podejmiemy kroki w celu niezwłocznego usunięcia takich informacji.';

  @override
  String get ppSection8Title => '8. Zmiany w polityce';

  @override
  String get ppSection8Body =>
      'Możemy aktualizować niniejszą Politykę Prywatności od czasu do czasu w celu odzwierciedlenia zmian w naszych praktykach lub wymogach prawnych. Informujemy Cię o wszelkich istotnych zmianach poprzez zamieszczenie zaktualizowanej polityki w aplikacji oraz poprzez e @-@ mail lub wciśnij zgłoszenie. Kontynuacja korzystania z usługi po zmianach oznacza akceptację zaktualizowanej polityki.';

  @override
  String get helpSection => 'Często zadawane pytania';

  @override
  String get faqQuestion1 => 'Jak złożyć zamówienie?';

  @override
  String get faqAnswer1 =>
      'Wystarczy przeglądać restauracje lub sklepy w pobliżu Ciebie, dodać przedmioty do koszyka, potwierdzić adres dostawy i nacisnąć „Złóż zamówienie”. Płacisz kurierowi gotówką przy dostawie.';

  @override
  String get faqQuestion2 => 'Jak śledzić moje zamówienie?';

  @override
  String get faqAnswer2 =>
      'Po potwierdzeniu zamówienia, można go śledzić w czasie rzeczywistym z tabeli Zamówienia. Zobaczysz lokalizację kierowcy, szacowany czas przyjazdu, i aktualizacje statusu na każdym etapie dostawie.';

  @override
  String get faqQuestion3 => 'Jak zostać kurierem?';

  @override
  String get faqAnswer3 =>
      'Dotknij opcji Dostawca w aplikacji i wypełnij formularz rejestracyjny. Będziesz musiał dostarczyć swoje ID, informacje o pojeździe i prawo jazdy. Po weryfikacji, można rozpocząć przyjmowanie żądań dostawy.';

  @override
  String get faqQuestion4 => 'Jak dodać pieniądze do portfela?';

  @override
  String get faqAnswer4 =>
      'Przejdź do sekcji Portfel z menu bocznego i dotknij Top UP. Wybierz preferowaną metodę płatności i wprowadź kwotę. Saldo zostanie natychmiast zaktualizowane po pomyślnej wypłacie.';

  @override
  String get faqQuestion5 => 'Jak skontaktować się ze wsparciem?';

  @override
  String get faqAnswer5 =>
      'Możesz dotrzeć do naszego zespołu wsparcia poprzez email support@delwaqty.com lub poprzez sekcję Kontakt z nami w aplikacji. Nasz zespół jest dostępny 24X7, aby pomóc w każdej kwestii lub pytań.';

  @override
  String get faqQuestion6 => 'Jak zgłosić problem?';

  @override
  String get faqAnswer6 =>
      'Przejdź do historii zamówienia, wybierz odpowiedni zamawiający i stuknij przycisk Raport Problem. Wybierz kategorię problemu, dodaj opis, a nasz zespół dokona przeglądu i zareaguje tak szybko, jak to możliwe.';

  @override
  String get unknown => 'Nieznany';

  @override
  String get sms => 'SMS';

  @override
  String get dispatching => 'Wysyłka';

  @override
  String get delivering => 'Dostarczanie';

  @override
  String get kmUnit => 'km';

  @override
  String get kgUnit => 'kg';

  @override
  String get mockOrderConfirmed => 'Zamówienie potwierdzone';

  @override
  String get mockOrderConfirmedBody =>
      'Twoje zamówienie z Al Baika zostało potwierdzone i jest przygotowywane.';

  @override
  String get mockDeliveryOnWay => 'Dostawa w drodze';

  @override
  String get mockDeliveryOnWayBody =>
      'Twoje zamówienie od Panda Grocery jest w drodze. ETA: 15 min.';

  @override
  String get mockNewOffer => 'Nowa oferta dostępna';

  @override
  String get mockNewOfferBody =>
      'Uzyskaj 20 % zniżki na następne zamówienie od wybranych restauracji!';

  @override
  String get mockServiceReminder => 'Pamięć serwisowa';

  @override
  String get mockServiceReminderBody => 'Twoje spotkanie jest jutro o 10: 00.';

  @override
  String get mockWelcomeTitle => 'Witamy w Delwaqty';

  @override
  String get mockWelcomeBody =>
      'Poznaj restauracje, sklepy i usługi wszystkie w jednym appie.';

  @override
  String get driver => 'Kierowca';

  @override
  String get merchant => 'Sprzedawca';

  @override
  String get merchantStaff => 'Personel sklepu';

  @override
  String get owner => 'Właściciel';

  @override
  String get rolePortals => 'Portale ról';

  @override
  String get adminPanel => 'Panel administracyjny';

  @override
  String get restaurant => 'Restauracja';

  @override
  String get market => 'Rynek';

  @override
  String get onboarding => 'Wejście na pokład';

  @override
  String get splash => 'Ekran startowy';

  @override
  String get auth => 'Uwierzytelnianie';

  @override
  String get roleOwner => 'Właściciel';

  @override
  String get roleAdmin => 'Admin';

  @override
  String get typeRestaurant => 'Restauracja';

  @override
  String get typeGrocery => 'Artykuły spożywcze';

  @override
  String get typeFlowers => 'Kwiaty';

  @override
  String get typeBakery => 'Piekarnia';

  @override
  String get typeElectronics => 'Elektronika';

  @override
  String get typeFurniture => 'Meble';

  @override
  String get typeMarket => 'Rynek';

  @override
  String get typeFashion => 'Moda';

  @override
  String get typeHome => 'Spis treści';

  @override
  String get typeOther => 'Inne';

  @override
  String get passwordUpdated => 'Hasło zaktualizowane pomyślnie';

  @override
  String get changePasswordDescription => 'Aktualizuj hasło konta';

  @override
  String get newPassword => 'Nowe hasło';

  @override
  String get updatePassword => 'Aktualizuj hasło';

  @override
  String get enableTwoFactor => 'Włącz uwierzytelnianie dwufazowe';

  @override
  String get twoFactorDescription =>
      'Dodaj dodatkową warstwę zabezpieczenia do swojego konta';

  @override
  String get twoFactorEnabled => 'Uwierzytelnianie dwóch czynników';

  @override
  String get twoFactorDisabled => 'Uwierzytelnianie dwufazowe wyłączone';

  @override
  String get backupCodes => 'Kody kopii zapasowej';

  @override
  String get backupCodesInfo =>
      'Generuj kody kopii zapasowych do odzyskiwania kont';

  @override
  String get authenticatorApp => 'Aplikacja uwierzytelniająca';

  @override
  String get authenticatorSetup => 'Utwórz aplikację uwierzytelniającą';

  @override
  String get currentTime => 'Teraz.';

  @override
  String get currentSession => 'Bieżący';

  @override
  String get exportMyData => 'Eksportuj moje dane';

  @override
  String get exportDataDescription => 'Pobierz kopię swoich danych osobowych';

  @override
  String get exportRequestSubmitted =>
      'Przedłożony wniosek o dokonanie wywozu danych';

  @override
  String get deleteAccount => 'Usuń konto';

  @override
  String get deleteAccountDescription => 'Na stałe usuń swoje konto i dane';

  @override
  String get deleteAccountConfirm =>
      'To działanie nie może zostać cofnięte. Wszystkie dane zostaną na stałe usunięte.';

  @override
  String get accountDeleted => 'Trwałe usunięcie';

  @override
  String get dataSharing => 'Udostępnianie danych';

  @override
  String get dataSharingDescription => 'Kontroluj sposób udostępniania danych';

  @override
  String get dataSharingInfo =>
      'Twoje dane są udostępniane tylko kupcom w razie potrzeby';

  @override
  String get shareWithDriver => 'Podziel się z kierowcą';

  @override
  String get shareWithDriverDescription =>
      'Pozwól kierowcom zobaczyć swoją lokalizację podczas podróży';

  @override
  String get shareWithMerchant => 'Podziel się z Merchant';

  @override
  String get shareWithMerchantDescription =>
      'Pozwól kupcom zobaczyć swoją lokalizację dostawy';

  @override
  String get backgroundLocation => 'Lokalizacja tła';

  @override
  String get backgroundLocationDescription =>
      'Umożliw dostęp do lokalizacji, gdy aplikacja znajduje się w tle';

  @override
  String get backgroundLocationEnabled =>
      'Lokalizacja tła umożliwiająca lepszą obsługę';

  @override
  String get locationPrivacyNote =>
      'Dane o lokalizacji są zaszyfrowane i wykorzystywane wyłącznie do świadczenia usług dostawczych i konnych.';

  @override
  String get deliveryUpdates => 'Aktualizacje dostaw';

  @override
  String get deliveryUpdatesDescription =>
      'Powiadomienie o zmianach statusu dostawy';

  @override
  String get chatMessages => 'Wiadomości czatowe';

  @override
  String get chatMessagesDescription => 'Zawiadomienie o otrzymaniu wiadomości';

  @override
  String get promotions => 'Promocje';

  @override
  String get promotionsDescription => 'Otrzymuj oferty promocyjne i rabaty';

  @override
  String get securityAlerts => 'Wpisy dotyczące bezpieczeństwa';

  @override
  String get securityAlertsDescription =>
      'Zostaną poinformowani o podejrzanej działalności';

  @override
  String get somethingWentWrong =>
      'Coś poszło nie tak. Proszę spróbować jeszcze raz.';

  @override
  String get locationPermissionRequired =>
      'Wymagane jest zezwolenie na lokalizację';

  @override
  String get securityCenter => 'Centrum Bezpieczeństwa';

  @override
  String get trustedDevices => 'Zaufane urządzenia';

  @override
  String get mainSection => 'Główne';

  @override
  String get servicesSection => 'Usługi';

  @override
  String get servicesDirectorySubtitle => 'Usługi, które ułatwiają dzień';

  @override
  String get servicesDirectorySearchHint => 'Szukaj usługi...';

  @override
  String get servicesOpenNow => 'Otwarte teraz';

  @override
  String get servicesClosedNow => 'Zamknięte';

  @override
  String get servicesDirections => 'Trasa';

  @override
  String get servicesCall => 'Zadzwoń';

  @override
  String servicesCallWithNumber(String number) {
    return 'Zadzwoń · $number';
  }

  @override
  String get servicesPharmacyPhoneNote =>
      'Ceny i zamówienia ustalasz z apteką telefonicznie';

  @override
  String get servicesMapNote =>
      'Mapa jest tylko na karcie apteki. Cała reszta to pinezka i adres, lżej dla słabego telefonu.';

  @override
  String get allServices => 'Wszystkie usługi';

  @override
  String get providerServices => 'Usługi, które świadczysz';

  @override
  String get providerServicesHint =>
      'Wybierz jedną lub więcej wartości usługi zostaną pokazane klientom';

  @override
  String get bookingServices => 'Usługi w zakresie rezerwacji';

  @override
  String get supportSection => 'Wsparcie';

  @override
  String get complaints => 'Skargi';

  @override
  String get complaintsManagement => 'Zarządzanie skargami';

  @override
  String get noComplaints => 'Nie ma jeszcze skarg';

  @override
  String get noComplaintsDescription =>
      'Skargi pojawią się tu po złożeniu skargi.';

  @override
  String get submitComplaint => 'Przedstawić skargę';

  @override
  String get myComplaints => 'Moje skargi';

  @override
  String get suggestions => 'Propozycje';

  @override
  String get suggestionsProfileSubtitle =>
      'Podziel się swoimi pomysłami w celu ulepszenia platformy';

  @override
  String get newSuggestion => 'Nowa propozycja';

  @override
  String get mySuggestions => 'Moje sugestie';

  @override
  String get noSuggestions => 'Jeszcze żadnych sugestii.';

  @override
  String get noSuggestionsDescription =>
      'Twoje sugestie pojawią się tutaj, kiedy sent.';

  @override
  String get suggestionSubject => 'Przedmiot';

  @override
  String get suggestionDescription => 'Napisz swoją sugestię';

  @override
  String get suggestionCategory => 'Kategoria';

  @override
  String get suggestionCategoryGeneral => 'Uwagi ogólne';

  @override
  String get suggestionCategoryApp => 'Aplikacja';

  @override
  String get suggestionCategoryFeature => 'Nowa cecha';

  @override
  String get suggestionCategoryPayment => 'Płatność';

  @override
  String get suggestionCategoryOther => 'Inne';

  @override
  String get suggestionSubmit => 'Wyślij';

  @override
  String get suggestionSent => 'Twoja sugestia dotarła do nas, dziękuję.';

  @override
  String get suggestionStatusPending => 'Nowy';

  @override
  String get suggestionStatusReviewing => 'W trakcie przeglądu';

  @override
  String get suggestionStatusAccepted => 'Akceptowane';

  @override
  String get suggestionStatusRejected => 'Odrzucone';

  @override
  String get suggestionStatusImplemented => 'Wdrożony';

  @override
  String get suggestionResolutionNote => 'Notatka rozdzielcza';

  @override
  String get suggestionFromApp => 'Z aplikacji';

  @override
  String get suggestionAppCustomer => 'Klient';

  @override
  String get suggestionAppDriver => 'Kapitanie.';

  @override
  String get suggestionAppProvider => 'Sprzedawca';

  @override
  String get suggestionAppAdmin => 'Admin';

  @override
  String get suggestionLinkedUrl =>
      'Powiązane zgłoszenie lub zadanie (link https)';

  @override
  String get suggestionOpenLink => 'Otwórz link';

  @override
  String get suggestionLinkInvalid =>
      'Wprowadź poprawny link https lub zostaw go pustym';

  @override
  String get suggestionLinkTooLong =>
      'Połączenia muszą być 500 znaków lub mniej';

  @override
  String get suggestionSaveUnconfirmed =>
      'Nie mógł potwierdzić zapisu - mógł przejść. Sprawdź listę i spróbuj jeszcze raz.';

  @override
  String get adminSuggestionsTitle => 'Sugestie użytkowników';

  @override
  String get complaintType => 'Rodzaj skargi';

  @override
  String get complaintSubmitted => 'Skarga przedłożona pomyślnie';

  @override
  String get subject => 'Przedmiot';

  @override
  String get priority => 'Priorytet';

  @override
  String get addAdminNote => 'Dodaj admin note';

  @override
  String get addNote => 'Dodaj notatkę';

  @override
  String get escalationQueueTitle => 'Kolejka eskalacji';

  @override
  String get escalationPending => 'Brak eskalacji w toku';

  @override
  String get noEscalationsDescription =>
      'Eskalacje pojawią się tu, gdy się podniesie.';

  @override
  String get tamperAlertsTitle => 'Alerty tamperskie';

  @override
  String get clientPricedSection =>
      'Pozycje wycenione przez kasjera (ostatnie 30 dni)';

  @override
  String get noTamperSignals =>
      'Brak sygnałów manipulacyjnych w ciągu ostatnich 30 dni.';

  @override
  String clientPricedRatioLabel(Object lines, Object pct, Object total) {
    return '$lines z $total pozycji wycenionych przez kasjera ($pct%)';
  }

  @override
  String get bookingQuotePending => 'Cena podana po zakończeniu';

  @override
  String get finalPriceLabel => 'Cena końcowa';

  @override
  String get finalPriceRequired =>
      'Wprowadź cenę końcową, aby zakończyć tę rezerwację';

  @override
  String get bookingErrInvalidTransition =>
      'Ta zmiana statusu nie jest dozwolona dla tej rezerwacji';

  @override
  String get bookingErrInvalidPrice =>
      'Wprowadź poprawną cenę większą niż zero';

  @override
  String get bookingErrNotYours =>
      'Ta rezerwacja nie jest przypisana do Ciebie';

  @override
  String get bookingErrTerminal => 'Ta rezerwacja jest już zamknięta';

  @override
  String get myBookings => 'Moje rezerwacje';

  @override
  String get noBookingsYet => 'Brak rezerwacji.';

  @override
  String get escalationEscalate => 'Eskalat';

  @override
  String get escalationReason => 'Powód eskalacji';

  @override
  String get escalationReasonHint =>
      'Wymagane. Wyjaśnij, dlaczego ta skarga musi być nasilona.';

  @override
  String get escalationRequired => 'Powód jest wymagany do eskalacji';

  @override
  String get escalationFailed => 'Eskalacja nie powiodła się';

  @override
  String get escalationEscalatedSuccess => 'Skarga eskalowana';

  @override
  String get escalationAssignedTo => 'Przypisany do';

  @override
  String get escalationUnassigned => 'Nieprzypisane';

  @override
  String get escalationScoped => 'Regionalne';

  @override
  String get escalationGlobal => 'Globalny';

  @override
  String get escalationOwnerQueue => 'Kolejka właściciela';

  @override
  String get sanctions => 'Sankcje';

  @override
  String get sanctionsManagement => 'Zarządzanie sankcjami';

  @override
  String get generalPenalties => 'Kary ogólne';

  @override
  String get generalPenaltiesSubtitle =>
      'Kary stosowane na całej platformie. Tylko konto właściciela może je zmienić.';

  @override
  String get cancelSuspensionPenalty => 'Uchylona kara anulowania';

  @override
  String get cancelSuspensionPenaltyDescription =>
      'Zawiesza konto klienta po trzecim anulowaniu w tym samym miesiącu dopuszczalności: 2continues.';

  @override
  String get refusalSuspensionPenalty => 'Powtórzona kara odmowna';

  @override
  String get refusalSuspensionPenaltyDescription =>
      'Zawiesza konto klienta po trzeciej odmowie dostawy w tym samym miesiącu: 2 ostrzeżenia.';

  @override
  String get editPenalty => 'Edytuj karę';

  @override
  String get suspensionDaysLabel =>
      'Czas trwania zawieszenia ( suspension period )';

  @override
  String get penaltyChangeReasonHint => 'Powód zmiany';

  @override
  String get penaltyUpdated => 'Zaktualizowana kara';

  @override
  String get ownerOnlyPenalties =>
      'Ogólny wykaz kar jest dostępny tylko na koncie właściciela.';

  @override
  String get invalidSuspensionDays =>
      'Czas trwania musi wynosić od 1 do 365 dni.';

  @override
  String get noSanctions => 'Brak sankcji';

  @override
  String get noSanctionsDescription =>
      'Sankcje pojawią się tu, gdy tylko zostaną wydane.';

  @override
  String get activeOnly => 'Tylko aktywne';

  @override
  String get fineAmount => 'Kwota grzywny';

  @override
  String get inactive => 'Nieaktywne';

  @override
  String get notes => 'Uwagi';

  @override
  String get noActiveDrivers => 'Brak aktywnych kierowców';

  @override
  String get noActiveDriversDescription =>
      'Brak kierowców z najnowszymi aktualizacjami lokalizacji.';

  @override
  String get mapView => 'Widok mapy';

  @override
  String get mapApiKeyRequired => 'Wymagany klucz API mapy';

  @override
  String get activeDriversList => 'Aktywne sterowniki';

  @override
  String get supportChat => 'Obsługa czatu';

  @override
  String get noChatRooms => 'Żadnych czatów.';

  @override
  String get noChatRoomsDescription => 'Nie ma dostępnych czatów wsparcia.';

  @override
  String get chatRoom => 'Pokój rozmów';

  @override
  String get participants => 'uczestnicy';

  @override
  String get noMessages => 'Brak wiadomości';

  @override
  String get typeMessage => 'Wpisz wiadomość...';

  @override
  String get closeChat => 'Zamknij rozmowę';

  @override
  String get closeChatConfirm =>
      'Jesteś pewna, że chcesz zamknąć ten czat? Historia rozmowy zostanie usunięta po 7 dniach.';

  @override
  String get closeChatConfirmTitle => 'Zamknij czat';

  @override
  String get chatClosed =>
      'Ta rozmowa została zamknięta przez zespół wsparcia.';

  @override
  String get chatClosedLabel => 'Zamknięte';

  @override
  String get sendingMedia => 'Wysyłanie mediów...';

  @override
  String get sendImage => 'Wyślij obrazek';

  @override
  String get sendVideo => 'Wyślij wideo';

  @override
  String get sendVoiceMessage => 'Wyślij wiadomość głosową';

  @override
  String get voiceRecording => 'Nagrywanie… puść, aby wysłać';

  @override
  String get attachment => 'Załącznik';

  @override
  String get voiceMessage => 'Wiadomość głosowa';

  @override
  String welcomeCustomerMessage(Object name) {
    return 'Witamy w Delwaqty Wsparcie! Jestem. $name z zespołu wsparcia, a ja pomogę ci w rozwiązaniu twojej sprawy.';
  }

  @override
  String get welcomeSection => 'Dział wsparcia';

  @override
  String get tapToPlay => 'Dotknij do odtwarzania';

  @override
  String get tapToRecord => 'Wstrzymaj się z nagraniem';

  @override
  String get releaseToCancel => 'Puść, aby anulować';

  @override
  String get voiceCallRequest => 'Prośba o połączenie głosowe';

  @override
  String get callAccepted => 'Zaproszenie przyjęte';

  @override
  String get callDeclined => 'Rozmowa odrzucona';

  @override
  String get acceptCall => 'Akceptuj';

  @override
  String get declineCall => 'Zmniejsz';

  @override
  String get endCall => 'Połączenie końcowe';

  @override
  String get callingLabel => 'Calling--';

  @override
  String get callInProgress => 'Zaproszenie w toku';

  @override
  String get callDeclinedLabel => 'Rozmowa odrzucona';

  @override
  String get callEndedLabel => 'Rozmowa zakończona';

  @override
  String get deleteChat => 'Usuń czat';

  @override
  String get deleteChatRefused =>
      'Tej rozmowy nie można usunąć: czaty zamówień są przechowywane 30 dni po zamknięciu, a usuwanie jest zarezerwowane dla właściciela lub administratora w jego obszarze. Użyj zamknięcia.';

  @override
  String get deleteChatConfirmTitle => 'Usunąć czat?';

  @override
  String get deleteChatConfirm =>
      'Ten czat i wszystkie jego wiadomości zostaną trwale usunięte.';

  @override
  String get someoneIsTyping => 'Pisanie...';

  @override
  String get chatSystemOwner => 'Właściciel systemu';

  @override
  String get chatToday => 'Dzisiaj';

  @override
  String get chatYesterday => 'Wczoraj';

  @override
  String get chatSearchInChat => 'Szukaj w czacie';

  @override
  String get chatMuteNotifications => 'Wpisy dotyczące komunikatów o tłumieniu';

  @override
  String get chatUnmuteNotifications => 'Alarmy niesłyszalności wiadomości';

  @override
  String get chatSwipeToCancel => 'Przesuń w lewo do anulowania';

  @override
  String get chatSwipeToCancelRtl => 'Przesuń prawo do anulowania';

  @override
  String get chatNoSearchResults =>
      'Brak wiadomości pasuje do Twojego wyszukiwania';

  @override
  String get chatMuted => 'Wytłoczony';

  @override
  String get chatMuteScope => 'Alarmy milczenia tylko wewnątrz aplikacji';

  @override
  String get emoji => 'Emoji';

  @override
  String get openImage => 'Otwórz obrazek';

  @override
  String get downloadImage => 'Pobieranie';

  @override
  String get imageDownloaded => 'Zapisano w';

  @override
  String get tapToStop => 'Stuknij, aby zatrzymać';

  @override
  String get customerLabel => 'Klient';

  @override
  String get chatPermissions => 'Uprawnienia do rozmowy';

  @override
  String get chatPermissionsAdminSubtitle =>
      'Głos i media dla wszystkich użytkowników';

  @override
  String get chatGlobalPermissions =>
      'Globalne funkcje czatu (dla wszystkich użytkowników)';

  @override
  String get chatGlobalPermissionsHint =>
      'Kiedy funkcja jest wyłączona, jej przycisk znika z każdego czatu wsparcia.';

  @override
  String get chatVoiceEnabled => 'Komunikaty głosowe';

  @override
  String get chatVoiceEnabledHint =>
      'Zezwalam na wysyłanie nagrań głosowych w czacie.';

  @override
  String get chatMediaEnabled => 'Zdjęcia i filmy';

  @override
  String get chatMediaEnabledHint =>
      'Zezwalaj na wysyłanie zdjęć i filmów w czacie.';

  @override
  String get chatSaved => 'Zapisano';

  @override
  String get complaintNo => 'Skarga nr';

  @override
  String get startChat => 'Rozpocznij rozmowę';

  @override
  String get newChat => 'Nowa rozmowa';

  @override
  String get selectRecipient => 'Wybierz członka do rozmowy z';

  @override
  String get noMembersFound => 'Nie znaleziono żadnego członka';

  @override
  String get chatOriginCustomer => 'Od klienta';

  @override
  String get chatOriginDriver => 'Od dostawy';

  @override
  String get chatOriginAdmin => 'Od zarządzania';

  @override
  String get chatOriginProvider => 'Sprzedawca (usługi)';

  @override
  String get originTag => 'Otwarte przez';

  @override
  String get noSupportRooms => 'Brak czatów wsparcia';

  @override
  String get startSupportChatDescription =>
      'Rozpocząć rozmowę z zespołem wsparcia.';

  @override
  String get editProfile => 'Edytuj profil';

  @override
  String get username => 'Nazwa użytkownika';

  @override
  String get usernameInvalid =>
      'Nazwa użytkownika musi być 3- 30 angielskich listów, cyfr lub podtekstów, nie tylko cyfr';

  @override
  String get usernameTaken =>
      'Ta nazwa użytkownika jest przyjęta. Spróbuj jeszcze raz.';

  @override
  String get changePhoto => 'Zmień zdjęcie';

  @override
  String get chooseFromGallery => 'Wybierz z galerii';

  @override
  String get takePhoto => 'Zrób zdjęcie';

  @override
  String get pushNotificationsTitle => 'Powiadomienia o uruchomieniu';

  @override
  String get connectedDevices => 'Urządzenia połączone';

  @override
  String get notificationTitle => 'Tytuł zgłoszenia';

  @override
  String get notificationBody => 'Komunikat notyfikacyjny';

  @override
  String get targetTopic => 'Temat docelowy';

  @override
  String get sendPushGuide =>
      'Stwórz wiadomość, a następnie wyślij ją z konsoli Firebase lub z skopiowanym komandosem.';

  @override
  String get copyCommand => 'Kopiuj polecenie FCM';

  @override
  String get copiedToClipboard => 'Polecenie skopiowane do schowka';

  @override
  String get sendNotification => 'Wyślij powiadomienie';

  @override
  String get audience => 'Widownia docelowa';

  @override
  String get audienceAll => 'Wszyscy użytkownicy';

  @override
  String get audienceCustomer => 'Klienci';

  @override
  String get audienceDriver => 'Sterowniki';

  @override
  String get audienceMerchant => 'Sprzedawcy';

  @override
  String get audienceAdmin => 'Podawanie';

  @override
  String get notificationType => 'Rodzaj zgłoszenia';

  @override
  String get typeInfo => 'Informacja';

  @override
  String get typeWarning => 'Ostrzeżenie';

  @override
  String get typeSuccess => 'Sukces';

  @override
  String get typeReminder => 'Przypominanie';

  @override
  String get deepLink => 'Deep Link (opcjonalnie)';

  @override
  String sentToDevices(int count) {
    return 'Wysłany do $count urządzenia';
  }

  @override
  String get sendFailed => 'Nie udało się wysłać powiadomienia';

  @override
  String get loadDevicesFailed => 'Nie można załadować podłączonych urządzeń';

  @override
  String get broadcastNote =>
      'Instant in- app powiadomienia dostarczane w czasie rzeczywistym do podłączonych urządzeń poprzez Supabase Realtime';

  @override
  String get devicesOnline => 'Online';

  @override
  String get devicesOffline => 'Offline';

  @override
  String get devicesReceived => 'Otrzymane urządzenia';

  @override
  String get deleteAllNotifications => 'Usuń wszystkie';

  @override
  String get deleteAllNotificationsConfirm => 'Skasować wszystkie zgłoszenia?';

  @override
  String get deleteNotification => 'Usuń zgłoszenie';

  @override
  String get chat => 'Czat';

  @override
  String get messagesTooltip => 'Wiadomości';

  @override
  String get opTitle => 'Płatności';

  @override
  String get opOrderTotal => 'Zamówienie ogółem';

  @override
  String get opDeposit => 'Depozyt, którego dotyczy wniosek';

  @override
  String get opDepositNone => 'Nie wnioskuje się o wpłatę';

  @override
  String get opPaid => 'Opłacone';

  @override
  String get opPendingConfirm => 'Czekam na potwierdzenie.';

  @override
  String get opRemaining => 'Pozostały';

  @override
  String get opPayDeposit => 'Depozyt płatniczy';

  @override
  String get opPayRemaining => 'Pozostała zapłata';

  @override
  String get opAmountSent => 'Kwota, którą wysłałeś';

  @override
  String get opSendTo => 'Wyślij pieniądze do';

  @override
  String get opNoMerchantAccount =>
      'Kupiec nie dodał jeszcze szczegółów płatności. Wiadomość od Support lub chat zamówienia.';

  @override
  String get opSubmit => 'Wysłałem to.';

  @override
  String get opSubmitted => 'Sent. Kupiec to potwierdzi.';

  @override
  String get opStatusPending => 'Czekam na kupca.';

  @override
  String get opStatusConfirmed => 'Potwierdzone';

  @override
  String get opStatusRejected => 'Odrzucone';

  @override
  String get opSetDeposit => 'Złóż wniosek o złożenie depozytu';

  @override
  String get opPercent => 'Procent';

  @override
  String get opFixedAmount => 'Kwota stała';

  @override
  String get opDepositSaved => 'Depozyt zapisany';

  @override
  String get opConfirmReceived => 'Potwierdź otrzymany';

  @override
  String get opReject => 'Odrzuć';

  @override
  String get opRejectReason => 'Powód (opcjonalnie)';

  @override
  String get opViewProof => 'Pokaż dowód';

  @override
  String get opMyAccounts => 'Gdzie klienci płacą';

  @override
  String get opAddAccount => 'Dodaj szczegóły płatności';

  @override
  String get opNoAccounts =>
      'Jeszcze żadnych szczegółów płatności. Dodaj swój numer InstaPay lub Vodafone Cash, aby klienci wiedzieli, gdzie wysłać depozyt.';

  @override
  String get opPaymentsButton => 'Płatności';

  @override
  String get opAccountSaved => 'Zapisano';

  @override
  String get opNoPayments => 'Brak płatności';

  @override
  String get topupNoReceiver =>
      'Szczegóły płatności dla tej metody nie zostały jeszcze dodane. Proszę wybrać inną metodę lub spróbować ponownie później.';

  @override
  String get topupSendToTitle => 'Wyślij pieniądze do';

  @override
  String get shareMerchant => 'Udział';

  @override
  String get deliveryFeeLabel => 'Opłata za dostawę';

  @override
  String get minimumOrderLabel => 'Minimalne zamówienie';

  @override
  String get estimatedDelivery => 'Szacunkowa dostawa';

  @override
  String get knowMore => 'Wiedz więcej';

  @override
  String get callNow => 'Zadzwoń teraz.';

  @override
  String get getDirections => 'Pobierz wskazówki';

  @override
  String get similarMerchants => 'Podobne podmioty handlowe';

  @override
  String get noSimilarMerchants => 'Nie znaleziono podobnych kupców';

  @override
  String get businessInfo => 'Informacje biznesowe';

  @override
  String get reviewPlaceholder => 'Podziel się swoimi doświadczeniami...';

  @override
  String searchInMerchant(Object name) {
    return 'Szukaj $name...';
  }

  @override
  String showingNProducts(Object count) {
    return 'Pokazywanie $count pozycje';
  }

  @override
  String get noResultsInMerchant => 'Brak wyników';

  @override
  String discountPercent(Object percent) {
    return '$percent% zniżki';
  }

  @override
  String get platformCredit => 'Delwaqty dar';

  @override
  String platformCreditAutoApplied(Object amount) {
    return 'Masz prezent Delwaqty o wartości $amount EGP. Jest automatycznie odliczany od tego zamówienia.';
  }

  @override
  String get mostOrdered => 'Większość zamówionych';

  @override
  String get addedToCart => 'Dodano do koszyka';

  @override
  String get options => 'Opcje';

  @override
  String get calories => 'Kalorii';

  @override
  String get ingredients => 'Składniki';

  @override
  String get preparationTime => 'Czas przygotowania';

  @override
  String get warnings => 'Ostrzeżenia';

  @override
  String get weight => 'Masa ciała';

  @override
  String get expiryDate => 'Data wygaśnięcia';

  @override
  String get storageInstructions => 'Instrukcja przechowywania';

  @override
  String get allergens => 'Alergeny';

  @override
  String get serviceDuration => 'Czas trwania usługi';

  @override
  String get whatsIncluded => 'Co zawiera';

  @override
  String get biometricReason =>
      'Uwierzytelnij swój odcisk palca, aby kontynuować';

  @override
  String get biometricFailed =>
      'Uwierzytelnianie biometryczne nie powiodło się. Proszę spróbować jeszcze raz.';

  @override
  String get biometricNotAvailable =>
      'Uwierzytelnianie biometryczne nie jest dostępne na tym urządzeniu';

  @override
  String get biometricLogin => 'Zaloguj się z odciskiem palca';

  @override
  String get biometricLoginDescription =>
      'Użyj odcisku palca, aby szybko się zalogować.';

  @override
  String get fingerprintLogin => 'Zaloguj się z odciskiem palca';

  @override
  String get fingerprintLoginDescription =>
      'Użyj odcisku palca, aby szybko się zalogować.';

  @override
  String get enableFingerprint => 'Włącz logowanie odcisków palców';

  @override
  String get fingerprintEnabled => 'Zalogowanie odcisków palców włączone';

  @override
  String get fingerprintDisabled => 'Logowanie odcisków palców wyłączone';

  @override
  String get enterPasswordForFingerprint =>
      'Wpisz hasło, aby włączyć logowanie odcisków palców';

  @override
  String get enterEmailForFingerprint =>
      'Wpisz swój e @-@ mail, aby najpierw użyć logowania odcisków palców';

  @override
  String get noBiometricAccountSaved =>
      'Brak zapisanego konta nie pozwala na logowanie odcisku palca. Zaloguj się i uaktywnij go w Ustawieniach.';

  @override
  String get biometricNotEnrolled =>
      'Na tym urządzeniu nie zapisano odcisków palców. Dodaj jedną w urządzeniu Ustawienia, aby używać logowania odcisków palców.';

  @override
  String get enableBiometricPromptTitle => 'Włącz logowanie odcisków palców?';

  @override
  String get enableBiometricPromptMessage =>
      'Czy chcesz włączyć logowanie odcisków palców na następny raz?';

  @override
  String get enableBiometricConfirm => 'Włącz';

  @override
  String get enableBiometricLater => 'Nie teraz.';

  @override
  String get biometricEnableFailed =>
      'Nie można włączyć logowania odcisków palców. Proszę spróbować jeszcze raz.';

  @override
  String get biometricStaleCredentials =>
      'Nie udało się zalogować biometrycznie. Zapisane logowanie zostało zresetowane dla bezpieczeństwa. Proszę zalogować się za pomocą e @-@ maila i hasła.';

  @override
  String get saveAccount => 'Zapisz konto';

  @override
  String get savedAccounts => 'Uratowane konta';

  @override
  String get savedAccountsHint =>
      'Dotknij zapisanego konta, aby szybko się zalogować';

  @override
  String get removeAccount => 'Usuń konto';

  @override
  String removeSavedAccountConfirm(Object email) {
    return 'Usuń $email? Zalogowanie odcisków palców dla tego konta będzie również niewykonalne.';
  }

  @override
  String get accountSaved => 'Zapisane konto';

  @override
  String get accountRemoved => 'Konto usunięte';

  @override
  String get selectAccountType => 'Wybierz typ konta';

  @override
  String get accountTypeDescription => 'Wybierz sposób użycia Delwaqty';

  @override
  String get userTypeCustomer => 'Klient';

  @override
  String get userTypeCustomerDesc => 'Zamów jedzenie.';

  @override
  String get userTypeMerchant => 'Sprzedawca';

  @override
  String get userTypeMerchantDesc => 'Sprzedaj swoje produkty z Delwaqty';

  @override
  String get userTypeDriver => 'Kierowca dostawy';

  @override
  String get userTypeDriverDesc => 'Dostarcz zamówienia i zarabiaj z Delwaqty';

  @override
  String get userTypeProvider => 'Sprzedawca';

  @override
  String get userTypeProviderDesc => 'Oferta usług profesjonalnie';

  @override
  String get uploadIdCard => 'Prześlij krajowy identyfikator';

  @override
  String get uploadIdCardHint => 'Czyste zdjęcie krajowego dowodu tożsamości';

  @override
  String get uploadTradeLicense => 'Upload License Trade';

  @override
  String get uploadTradeLicenseHint =>
      'Czyste zdjęcie Twojej licencji handlowej';

  @override
  String get uploadDrivingLicenseHint => 'Czyste zdjęcie z prawa jazdy';

  @override
  String get uploadProfilePhoto => 'Wyślij zdjęcie osobiste';

  @override
  String get uploadProfilePhotoHint => 'Najnowsze zdjęcie osobiste';

  @override
  String get camera => 'Kamera';

  @override
  String get documentsRequired =>
      'Identyfikator i zdjęcie osobiste są wymagane dla tego typu konta';

  @override
  String get verificationPendingTitle => 'Rachunek objęty przeglądem';

  @override
  String get verificationPendingMessage =>
      'Twoje konto jest sprawdzane przez administrację, proszę czekać.';

  @override
  String get verificationApproved => 'Zatwierdzone';

  @override
  String get verificationRejected => 'Odrzucone';

  @override
  String get adminVerifications => 'Weryfikacje';

  @override
  String get verificationRequests => 'Wnioski o weryfikację';

  @override
  String get approve => 'Zatwierdzenie';

  @override
  String get noVerificationRequests =>
      'Brak oczekujących wniosków o weryfikację';

  @override
  String get viewDocument => 'Zobacz dokument';

  @override
  String get confirmApproveVerification =>
      'Zatwierdzenie wniosku o weryfikację?';

  @override
  String get confirmRejectVerification => 'Odrzucić ten wniosek o weryfikację?';

  @override
  String get approvalSuccessful => 'Zatwierdzony rachunek';

  @override
  String get rejectionSuccessful => 'Konto odrzucone';

  @override
  String get verificationDecisionFailed =>
      'Coś poszło nie tak. Proszę spróbować jeszcze raz.';

  @override
  String get idCard => 'Krajowy identyfikator';

  @override
  String get emailConfirmationTitle => 'Sprawdź swój email';

  @override
  String get emailVerifiedTitle => 'Twój e @-@ mail jest potwierdzony';

  @override
  String get emailVerifiedBody =>
      'Dziękuję! Twój e @-@ mail został pomyślnie potwierdzony i Twoje konto jest teraz aktywowane. Możesz się teraz zapisać i cieszyć się wszystkim Delwaqty usługi.';

  @override
  String get emailVerifiedOk => 'Kontynuuj';

  @override
  String get emailNotConfirmed =>
      'Twój e @-@ mail nie jest jeszcze potwierdzony. Zaznacz skrzynkę odbiorczą i dotknij łącza aktywacji, które wyślemy. Jeszcze raz?';

  @override
  String get resendActivationEmail => 'Przywróć e @-@ mail aktywacji';

  @override
  String get documentsSectionTitle => 'Dokończ weryfikację';

  @override
  String get documentsSectionMessage =>
      'Wyślij swoje dokumenty, aby przesłać swoje konto do przeglądu.';

  @override
  String get submitDocuments => 'Prześlij dokumenty';

  @override
  String get documentsUploaded => 'Dokumenty przesłane pomyślnie';

  @override
  String get documentsUploadFailed =>
      'Nie udało się przesłać dokumentów. Proszę spróbować jeszcze raz.';

  @override
  String get selectRegion => 'Wybierz region';

  @override
  String get regionSearchHint => 'Szukaj muhafaz, centrów, wsi';

  @override
  String get regions => 'Regiony';

  @override
  String get regionSaved => 'Region zachowany';

  @override
  String get regionSelectionFailed => 'Nie można zapisać regionu';

  @override
  String get regionUnavailable =>
      'Ten obszar nie jest już dostępny. Wybierz inną.';

  @override
  String get selectPlace => 'Wybierz to miejsce';

  @override
  String get allOfEgypt => 'Cały Egipt';

  @override
  String get storefrontLocationRequired =>
      'Najpierw ustaw lokalizację sklepu na mapie, a potem oszczędzaj.';

  @override
  String get storefrontNoLocationBody =>
      'Klienci blisko Ciebie nie mogą znaleźć swojego magazynu. Ustaw swoje miejsce na mapie z strony Storefront.';

  @override
  String get storefrontNoLocationTitle =>
      'Twój sklep nie ma jeszcze lokalizacji.';

  @override
  String get subRegionsEmpty => 'Pod tym miejscem nie ma podregionów.';

  @override
  String get regionDistrict => 'Okręg';

  @override
  String get regionCity => 'Miasto';

  @override
  String get regionNewCity => 'Nowe miasto';

  @override
  String get regionArea => 'Obszar';

  @override
  String get notificationToday => 'Dzisiaj';

  @override
  String get notificationYesterday => 'Wczoraj';

  @override
  String get notificationOlder => 'Starszy';

  @override
  String get notificationPriorityHigh => 'Wysoki';

  @override
  String get loadMore => 'Wczytaj więcej';

  @override
  String get campaignTitle => 'Kampania';

  @override
  String get campaignNotFound => 'Kampania nie znaleziona';

  @override
  String get campaignStatus => 'Stan';

  @override
  String get campaignType => 'Rodzaj';

  @override
  String get campaignDates => 'Daktyle';

  @override
  String get campaignDescription => 'Opis';

  @override
  String get adminCommandCenter => 'Centrum dowodzenia';

  @override
  String get adminMembers => 'Członkowie';

  @override
  String get adminUsersPage => 'Użytkownicy';

  @override
  String get adminMerchants => 'Sprzedawcy';

  @override
  String get adminDrivers => 'Kierowcy';

  @override
  String get permOrdersView => 'Wyświetlanie zleceń';

  @override
  String get permOrdersManage => 'Zarządzanie zleceniami';

  @override
  String get adminOrdersPage => 'Zamówienia';

  @override
  String get adminDeliveries => 'Dostawy';

  @override
  String get adminEscalations => 'Eskalacje';

  @override
  String get adminFinancialCenter => 'Centrum Finansowe';

  @override
  String get adminTransactionLedger => 'Ledger transakcji';

  @override
  String get adminWalletIntelligence => 'Wywiad portfelowy';

  @override
  String get adminServicePerformance => 'Performance Service';

  @override
  String get adminServices => 'Usługi';

  @override
  String get adminServiceCompletion => 'Zakończenie świadczenia usług';

  @override
  String get adminSLA => 'Zgodność z SLA';

  @override
  String get adminServicePerformancePending =>
      'Dane dotyczące wydajności usługi w toku';

  @override
  String get adminSLAPlaceholder => 'Dane SLA w toku';

  @override
  String get adminServiceCompletionPending =>
      'Dane dotyczące zakończenia usługi w toku';

  @override
  String get adminAnalytics => 'Analiza';

  @override
  String get adminPushNotifications => 'Powiadomienia o uruchomieniu';

  @override
  String get adminDeliveryIntelligence => 'Wywiad dostawy';

  @override
  String get adminMerchantIntelligence => 'Wywiad handlowy';

  @override
  String get adminProviderIntelligence => 'Wywiad handlowy';

  @override
  String get adminSettingsPage => 'Ustawienia';

  @override
  String get adminSettingsMenu => 'Menu Ustawienia';

  @override
  String get adminPlatformConfig => 'Ustawienia platformy';

  @override
  String get adminMore => 'Działania';

  @override
  String get adminQuickActions => 'Szybkie działania';

  @override
  String get adminOperationsSection => 'Operacje';

  @override
  String get adminSupportSection => 'Wsparcie';

  @override
  String get adminFinancialSection => 'Finansowe';

  @override
  String get adminMarketingSection => 'Wprowadzanie do obrotu';

  @override
  String get adminAdvancedSection => 'Zaawansowane';

  @override
  String get adminCollapse => 'Zwiń menu admin';

  @override
  String get adminExpand => 'Rozwiń menu admin';

  @override
  String get adminLeadershipSection => 'Przywództwo';

  @override
  String get adminMembersSection => 'Członkowie';

  @override
  String get adminPlatformSection => 'Platforma';

  @override
  String get adminAdministrationSection => 'Sposób podania';

  @override
  String get adminSettingsGroupSection => 'Ustawienia admin';

  @override
  String get adminShellMenu => 'Menu admin';

  @override
  String get adminCommissions => 'Prowizje';

  @override
  String get adminCommissionManagement => 'Prowizje';

  @override
  String get adminCommissionManagementDesc =>
      'Konfiguracja zasad aktywnej prowizji dla każdego rodzaju konta, rodzaju usługi i kategorii usług';

  @override
  String get adminApprovals => 'Zatwierdzenia';

  @override
  String get adminApprovalsCenter => 'Ośrodek homologacji';

  @override
  String get adminApprovalsCenterDesc =>
      'Zdecyduj o oczekujących na rozpatrzenie wnioskach o zatwierdzenie administracji, skreślenia członków, usankcjonowania, kampanii i konfiguracji';

  @override
  String get adminPersonalSettings => 'Ustawienia osobiste';

  @override
  String get adminPersonalSettingsDesc =>
      'Preferencje przechowywane na tym urządzeniu';

  @override
  String get adminGlobalSettings => 'Ustawienia platformy globalnej';

  @override
  String get adminGlobalSettingsDesc =>
      'Konfiguracja szeroka na platformach, która wpływa na każdy admin';

  @override
  String get adminLanguage => 'Język administracyjny';

  @override
  String get adminLanguageDesc =>
      'Niezależnie od języka aplikacji. Domyślnie arabski';

  @override
  String get commissionAccountGroup => 'Rodzaje rachunków';

  @override
  String get commissionServiceTypeGroup => 'Rodzaje usług';

  @override
  String get commissionServiceTypeCourier => 'Kurier';

  @override
  String get commissionServiceTypeDocumentDelivery => 'Dostarczanie dokumentów';

  @override
  String get commissionServiceTypeFlowerDelivery => 'Dostawa kwiatów';

  @override
  String get commissionServiceTypeFoodDelivery => 'Dostawa żywności';

  @override
  String get commissionServiceTypeGroceryDelivery => 'Dostawa żywności';

  @override
  String get commissionServiceTypeMarketplaceDelivery => 'Dostawa na rynek';

  @override
  String get commissionServiceTypePackageDelivery => 'Dostarczanie opakowania';

  @override
  String get commissionServiceTypeRetailDelivery => 'Dostawa detaliczna';

  @override
  String get commissionServiceTypeRide => 'Jazda';

  @override
  String get commissionServiceCategoryGroup => 'Kategorie usług';

  @override
  String get commissionChange => 'Zmiana stopy procentowej';

  @override
  String get commissionNewRate => 'Nowa stawka (%)';

  @override
  String get commissionRateHint => 'Stawka od 0 do 50';

  @override
  String get commissionSave => 'Zapisz stawkę';

  @override
  String get commissionRateUpdated => 'Aktualizacja stawki Prowizji';

  @override
  String get commissionRateFailed =>
      'Nie udało się zaktualizować stawki prowizji';

  @override
  String get commissionEffectiveFrom => 'Ze skutkiem od';

  @override
  String commissionScheduled(String rate, String date) {
    return 'Scheduled: $rate% od $date';
  }

  @override
  String get commissionNoExpiry => 'Brak terminu ważności';

  @override
  String get commissionActive => 'Aktywne';

  @override
  String get commissionHistory => 'Historia';

  @override
  String get commissionAccountCustomer => 'Klienci';

  @override
  String get commissionAccountAdmin => 'Personel platformy';

  @override
  String get commissionAccountDriver => 'Sterowniki';

  @override
  String get commissionAccountProvider => 'Sprzedawcy';

  @override
  String get commissionAccountMerchant => 'Sprzedawcy';

  @override
  String get commissionCategoryRestaurant => 'Restauracje';

  @override
  String get commissionCategoryGrocery => 'Warzywa strączkowe';

  @override
  String get commissionCategoryMarketplace => 'Rynek';

  @override
  String get commissionCategoryPlumbing => 'Instalacje instalacyjne';

  @override
  String get commissionCategoryElectrical => 'Elektryczne';

  @override
  String get commissionCategoryCleaning => 'Czyszczenie';

  @override
  String get approvalRequest => 'Wniosek o zatwierdzenie';

  @override
  String get approvalRequests => 'Wnioski o zatwierdzenie';

  @override
  String get approvalDecide => 'Decyduj';

  @override
  String get approveRequest => 'Zatwierdzenie';

  @override
  String get rejectRequest => 'Odrzuć';

  @override
  String get rejectionReasonHint => 'Odrzucenie wymaga powodu.';

  @override
  String get approvalApproved => 'Zatwierdzone';

  @override
  String get approvalRejected => 'Odrzucone';

  @override
  String get approvalPending => 'Oczekiwanie';

  @override
  String get approvalRequestApproved => 'Zatwierdzony wniosek';

  @override
  String get approvalRequestRejected => 'Wniosek odrzucony';

  @override
  String get approvalConfirmApprove => 'Zatwierdzić ten wniosek?';

  @override
  String get approvalConfirmReject => 'Odrzucasz ten wniosek?';

  @override
  String get approvalDecisionFailed => 'Nie udało się zdecydować o wniosku';

  @override
  String get requestedBy => 'Zażądane przez';

  @override
  String get requester => 'Wnioskodawca';

  @override
  String get reason => 'Powód';

  @override
  String get noPendingApprovals => 'Brak oczekujących wniosków o zatwierdzenie';

  @override
  String get reqTypeAdminCreate => 'Utwórz admin';

  @override
  String get reqTypeAdminRole => 'Zmiana roli administratora';

  @override
  String get reqTypeAdminRegion => 'Zmiana regionu administracji';

  @override
  String get reqTypeAdminSupervisor => 'Zmiana inspektora';

  @override
  String get reqTypeAdminDeactivate => 'Dezaktywuj admin';

  @override
  String get reqTypeCampaign => 'Zatwierdzenie kampanii';

  @override
  String get reqTypeMemberBan => 'Zakaz stosowania';

  @override
  String get reqTypeMemberDelete => 'Usuwanie członków';

  @override
  String get reqTypeOfferApprove => 'Zatwierdzenie oferty';

  @override
  String get reqTypeOfferPublish => 'Oferta publikowana';

  @override
  String get reqTypeRewardConfig => 'Nagroda za zmianę konfiguracji';

  @override
  String get periodToday => 'Dzisiaj';

  @override
  String get periodWeek => 'W tym tygodniu';

  @override
  String get periodMonth => 'W tym miesiącu';

  @override
  String get periodQuarter => 'Ten kwartał';

  @override
  String get periodAll => 'Wszystkie';

  @override
  String get dashGroupPlatform => 'Platforma';

  @override
  String get dashGroupOperations => 'Operacje';

  @override
  String get dashGroupFinancial => 'Finansowe';

  @override
  String get dashGroupRisk => 'Ryzyko';

  @override
  String get kpiTotalUsers => 'Użytkownicy ogółem';

  @override
  String get kpiActiveMerchants => 'Handlarze aktywni';

  @override
  String get kpiOnlineDrivers => 'Kierowcy online';

  @override
  String get kpiPendingVerification => 'W oczekiwaniu na weryfikację';

  @override
  String get kpiTotalOrders => 'Zamówienia ogółem';

  @override
  String get kpiOpenComplaints => 'Skargi otwarte';

  @override
  String get kpiActiveSanctions => 'Aktywne sankcje';

  @override
  String get kpiTotalGmv => 'Ogółem GMV';

  @override
  String get kpiPlatformCommission => 'Prowizja ds. Platformy';

  @override
  String get kpiWalletLiability => 'Odpowiedzialność portfelowa';

  @override
  String get kpiPaymentFailures => 'Niedociągnięcia w płatnościach';

  @override
  String get kpiPendingWithdrawals => 'W oczekiwaniu na wycofanie';

  @override
  String get kpiCancelledOrders => 'Zlecenia anulowane';

  @override
  String get kpiPendingOrders => 'Zamówienia oczekujące';

  @override
  String get revenueGmv => 'Ogółem GMV';

  @override
  String get revenuePlatformCommission => 'Prowizja ds. Platformy';

  @override
  String get revenueDeliveryGmv => 'Dostawy GMV';

  @override
  String get operationalAlertsTitle => 'Wpisy operacyjne';

  @override
  String get noOperationalAlerts => 'Brak wpisów';

  @override
  String get platformHealthy => 'Platforma działa normalnie';

  @override
  String get allGovernorates => 'Wszyscy gubernatoraci';

  @override
  String get weeksAgo => 'tyg. temu';

  @override
  String get recentActivityTitle => 'Niedawne działania';

  @override
  String get memberNotFound => 'Członek, którego nie znaleziono';

  @override
  String get memberNotFoundMessage =>
      'Ten członek nie istnieje albo brakuje wam dostępu.';

  @override
  String get unnamed => 'Nienazwane';

  @override
  String get onlineBadge => 'online';

  @override
  String lastSeenLabel(Object time) {
    return 'Ostatni raz: $time';
  }

  @override
  String get identitySection => 'Tożsamość';

  @override
  String get userTypeLabel => 'Typ użytkownika';

  @override
  String get avatarUrl => 'URL awatara';

  @override
  String get tradeLicense => 'Licencja handlowa';

  @override
  String get verificationSection => 'Weryfikacja';

  @override
  String get failedToLoad => 'Nie udało się wczytać';

  @override
  String get noVerificationAttempts => 'Brak prób weryfikacji';

  @override
  String get attempts => 'Próby';

  @override
  String get reviewedBy => 'Sprawdzone przez';

  @override
  String get approveVerification => 'Zatwierdzenie weryfikacji';

  @override
  String get rejectVerification => 'Odrzucenie weryfikacji';

  @override
  String get approvalNote => 'Opcjonalny nota homologacyjna';

  @override
  String get rejectionReasonRequired => 'Powód odrzucenia *';

  @override
  String get locationSection => 'Lokalizacja';

  @override
  String get governorate => 'Gubernator';

  @override
  String get coordinates => 'Współrzędne';

  @override
  String get lastLocationUpdate => 'Ostatnia aktualizacja lokalizacji';

  @override
  String get activityTimelineSection => 'Terminy aktywności';

  @override
  String get failedToLoadTimeline => 'Nie udało się wczytać linii czasu';

  @override
  String get noEventsYet => 'Nie ma jeszcze żadnych wydarzeń';

  @override
  String get totalSpending => 'Wydatki ogółem';

  @override
  String get deliveriesSection => 'Dostawy';

  @override
  String get merchantOrdersSection => 'Zamówienia handlowe';

  @override
  String get jobsSection => 'Miejsca pracy';

  @override
  String get ordersRequestsSection => 'Zamówienia Zapytania';

  @override
  String get responseRate => 'Stopień odpowiedzi';

  @override
  String get completionRate => 'Stopa realizacji';

  @override
  String get serviceArea => 'Obszar usług';

  @override
  String get walletFinancialsSection => 'Portfel Financial';

  @override
  String get failedToLoadFinancials =>
      'Nie udało się załadować środków finansowych';

  @override
  String get noFinancialData => 'Brak danych finansowych';

  @override
  String get balance => 'Saldo';

  @override
  String get availableStat => 'Dostępne';

  @override
  String get totalEarned => 'Zarobiony ogółem';

  @override
  String get withdrawnStat => 'Wycofane';

  @override
  String get commissionsStat => 'Prowizje';

  @override
  String get refunds => 'Wysokość refundacji';

  @override
  String get earningsCommissionsSection => 'Wynagrodzenia za prowizje';

  @override
  String get noEarningsData => 'Brak danych dotyczących zarobków';

  @override
  String get driverNetEarningsRecent => 'Zarobki netto (ostatnie kursy)';

  @override
  String get driverTripNetEarnings => 'Zarobki z kursu (netto)';

  @override
  String get driverEarningsAdjustments => 'Korekty (poprawki)';

  @override
  String get driverTotalEarnings => 'Zyski ogółem';

  @override
  String get grossEarnings => 'Zyski brutto';

  @override
  String get commissionRate => 'Stawka Prowizji';

  @override
  String get netEarnings => 'Zyski netto';

  @override
  String get paid => 'Opłacone';

  @override
  String get complaintsSection => 'Skargi';

  @override
  String get noComplaintsFound => 'Nie znaleziono żadnych skarg';

  @override
  String get resolvedStat => 'Rozwiązane';

  @override
  String get escalated => 'Eskalowane';

  @override
  String get urgent => 'Pilne';

  @override
  String get latestComplaints => 'Najnowsze skargi';

  @override
  String get noSupportConversations => 'Brak rozmów o wsparciu';

  @override
  String get conversations => 'Rozliczenia';

  @override
  String get emergencyStat => 'Awaryjny';

  @override
  String get sanctionsSection => 'Sankcje';

  @override
  String get activeSanctions => 'Aktywne sankcje';

  @override
  String get issueSanction => 'Wydanie Sankcji';

  @override
  String get sanctionType => 'Rodzaj';

  @override
  String get warning => 'Ostrzeżenie';

  @override
  String get fine => 'Dobrze.';

  @override
  String get suspension => 'Zawieszenie';

  @override
  String get temporaryBan => 'Tymczasowy zakaz';

  @override
  String get permanentBan => 'Stały zakaz';

  @override
  String get enterSanctionReason => 'Wpisać powód nałożenia sankcji';

  @override
  String get issue => 'Wydanie';

  @override
  String get sanctionIssued => 'Sankcje wydane';

  @override
  String issuedBy(Object issuer) {
    return 'przez $issuer';
  }

  @override
  String get revoke => 'Cofnij';

  @override
  String get revokeSanction => 'Unieważnienie Sankcji';

  @override
  String revokeQuestion(Object type) {
    return 'Cofnąć $type?';
  }

  @override
  String get enterRevocationReason => 'Wprowadź powód cofnięcia';

  @override
  String get sanctionRevoked => 'Sankcja cofnięta';

  @override
  String get documentsSection => 'Dokumenty';

  @override
  String get documentSubmitted => 'złożone';

  @override
  String get adminActionsSection => 'Działania administracyjne';

  @override
  String get verificationDecision => 'Decyzja w sprawie weryfikacji';

  @override
  String get restrictAccount => 'Ogranicz konto';

  @override
  String get suspendAccount => 'Konto zawieszenia';

  @override
  String get restoreAccount => 'Przywróć konto';

  @override
  String actionAccountTitle(Object action) {
    return '$action Konto';
  }

  @override
  String actionConfirmMessage(Object action) {
    return 'Jesteś pewna, że chcesz $action Ten rachunek?';
  }

  @override
  String get enterReason => 'Wprowadź powód';

  @override
  String get restorationUnsupported =>
      'Przywracanie nie jest obsługiwane za pośrednictwem API; skontaktuj się z właścicielem, aby przywrócić konto';

  @override
  String accountActionCompleted(Object action) {
    return 'Konto $action ukończone';
  }

  @override
  String failedWithError(Object error) {
    return 'Niepowodzenie: $error';
  }

  @override
  String get submitDeletionRequest => 'Prześlij wniosek o usunięcie';

  @override
  String get deletionRequestSubmitted => 'Wniosek o zatwierdzenie';

  @override
  String get deleteAccountMessage =>
      'To będzie trwale dezaktywować członka i anonimizować ich dane osobiste. Wniosek o zatwierdzenie składa się do przeglądu.';

  @override
  String memberEmailLabel(Object email) {
    return 'E-mail członka: $email';
  }

  @override
  String get allUsersSafe => 'Wszyscy użytkownicy platformy są bezpieczni.';

  @override
  String get noCriticalAlerts => 'Brak krytycznych wpisów';

  @override
  String get noCriticalIssues =>
      'Żadne kwestie krytyczne nie wymagają interwencji.';

  @override
  String get timeNow => 'Teraz.';

  @override
  String sinceMinutes(Object count) {
    return 'Od $count min.';
  }

  @override
  String sinceHours(Object count) {
    return 'Od $count h';
  }

  @override
  String sinceDays(Object count) {
    return 'Od $count d';
  }

  @override
  String get driversSection => 'Sterowniki';

  @override
  String get totalDrivers => 'Kierowcy ogółem';

  @override
  String get verifiedStat => 'Zweryfikowane';

  @override
  String get deliveryPerformance => 'Wydajność dostawy';

  @override
  String get driverEarnings => 'Zarobki kierowcy';

  @override
  String get withdrawalsSection => 'Wypłaty';

  @override
  String pendingWithdrawalsCount(Object count) {
    return '$count w oczekiwaniu na wycofanie';
  }

  @override
  String paidWithdrawalsCount(Object count) {
    return '$count wypłacone wypłaty';
  }

  @override
  String get revenueSummary => 'Podsumowanie dochodów';

  @override
  String get commissionRules => 'Przepisy Prowizji';

  @override
  String get returnsLabel => 'Zwraca';

  @override
  String get commissionRate3 => '3% prowizja';

  @override
  String get realizedStat => 'Zrealizowane';

  @override
  String activeRulesCount(Object count) {
    return 'Zasady działania ($count)';
  }

  @override
  String get serviceBookingType => 'Usługa';

  @override
  String get amount => 'Kwota';

  @override
  String get commissionLabel => 'Prowizja';

  @override
  String get netLabel => 'Netto';

  @override
  String get totalLiability => 'Zobowiązania ogółem';

  @override
  String get merchantsByType => 'Kupujący według typu';

  @override
  String get providersByCategory => 'Kupujący według kategorii';

  @override
  String get bookingsByCategory => 'Rezerwacje według kategorii';

  @override
  String get typeLabel => 'Rodzaj';

  @override
  String get statusLabel => 'Stan';

  @override
  String get completedDeliveries => 'Ukończone dostawy';

  @override
  String get pendingDeliveries => 'W oczekiwaniu na dostawy';

  @override
  String get cancelledDeliveries => 'Odwołane dostawy';

  @override
  String get deliveryGmv => 'Dostawy GMV';

  @override
  String get pendingWithdrawalsAmount => 'Kwota wypłat w oczekiwaniu';

  @override
  String get paidWithdrawalsAmount => 'Kwota wypłaconych wypłat';

  @override
  String get status => 'Stan';

  @override
  String get region => 'Region';

  @override
  String get history => 'Historia';

  @override
  String get lastSeen => 'Ostatnio widziana';

  @override
  String get reasonRequired => 'Powód *';

  @override
  String get restrict => 'Ogranicz';

  @override
  String get restore => 'Przywróć';

  @override
  String get submitted => 'Zgłoszone';

  @override
  String get activeStat => 'Aktywne';

  @override
  String expiresIn(Object expiry) {
    return 'wygasa $expiry';
  }

  @override
  String get onlineStat => 'Online';

  @override
  String get pendingStat => 'Oczekiwanie';

  @override
  String get unverified => 'Niezweryfikowane';

  @override
  String get newest => 'Najnowsze';

  @override
  String get oldest => 'Najstarszy';

  @override
  String get applyFilters => 'Zastosuj filtry';

  @override
  String get failedToLoadMembers => 'Nie można wczytać członków';

  @override
  String get tryAdjustingSearch =>
      'Spróbuj dostosować swoje wyszukiwanie lub filtry.';

  @override
  String get memberProfile => 'Profil członka';

  @override
  String get sanctionTypeLabel => 'Typ sankcji';

  @override
  String get durationDays => 'Czas trwania (dni)';

  @override
  String get contact => 'Kontakt';

  @override
  String roleValueLabel(Object role) {
    return 'Rolee: $role';
  }

  @override
  String get noActiveSanctions => 'Brak aktywnych sankcji';

  @override
  String get timeline => 'Terminy';

  @override
  String get memberOperationsCenter => 'Centrum Operacyjne Członków';

  @override
  String get selectMemberHint => 'Wybierz członka, aby wyświetlić szczegóły';

  @override
  String get allRoles => 'Wszystkie rolki';

  @override
  String get nameLabel => 'Nazwa';

  @override
  String get retryLabel => 'Ponów';

  @override
  String failedToIssueSanction(Object error) {
    return 'Nie udało się wydać sankcji: $error';
  }

  @override
  String failedToRevoke(Object error) {
    return 'Nie udało się cofnąć: $error';
  }

  @override
  String get amountDollars => 'Kwota (\$)';

  @override
  String get homeServiceCategoryPlumbing => 'Instalacje instalacyjne';

  @override
  String get homeServiceCategoryElectrical => 'Elektryczne';

  @override
  String get homeServiceCategoryCarpentry => 'Stolarka';

  @override
  String get homeServiceCategoryACMaintenance => 'Konserwacja AC';

  @override
  String get homeServiceCategoryPainting => 'Malowanie';

  @override
  String get homeServiceCategoryCleaning => 'Czyszczenie';

  @override
  String get homeServiceCategoryPestControl => 'Kontrola pestkowa';

  @override
  String get homeServiceCategoryApplianceRepair => 'Naprawa urządzeń';

  @override
  String get homeServiceCategoryOther => 'Pozostałe usługi';

  @override
  String get bookingSentSuccessfully => 'Rezerwacja wysłana pomyślnie';

  @override
  String get bookingErrorTryAgain => 'Błąd, spróbuj ponownie';

  @override
  String get chooseServiceProvider => 'Wybierz kupca';

  @override
  String get errorTitle => 'Błąd';

  @override
  String get failedToLoadProviders => 'Nie udało się załadować kupców';

  @override
  String get noProvidersAvailable => 'Brak dostępnych kupców';

  @override
  String get noAvailableProviders => 'Nie znaleziono dostępnych kupców';

  @override
  String get dateAndTimeOfBooking => 'Data i godzina rezerwacji';

  @override
  String get problemDescription => 'Opis problemu';

  @override
  String get explainProblemDetail => 'Wyjaśnij problem szczegółowo...';

  @override
  String get additionalNotesOptional => 'Dodatkowe uwagi';

  @override
  String get confirmBooking => 'Potwierdź rezerwację';

  @override
  String get deleteAccountDirectMessage =>
      'Jako właściciel, konto to zostanie trwale usunięte.';

  @override
  String get deleteNow => 'Usuń teraz';

  @override
  String get memberDeletedSuccessfully => 'Konto skasowane pomyślnie';

  @override
  String ownerPermanentDeleteConfirm(Object name) {
    return 'Członek $name zostanie na stałe usunięty z platformy i nie może powrócić. To nie może być cofnięte.';
  }

  @override
  String get profileUpdated => 'Aktualizacja profilu';

  @override
  String get verificationDecisionSuccessful =>
      'Zapisano decyzję w sprawie weryfikacji';

  @override
  String get adminProfile => 'Profil administracyjny';

  @override
  String get adminEarnings => 'Moje zarobki';

  @override
  String get adminEarningsDesc => 'Dochody uzyskane z zarządzanego regionu';

  @override
  String get adminRole => 'Rola';

  @override
  String get adminPosition => 'Pozycja';

  @override
  String get adminAssignedRegion => 'Przypisany region';

  @override
  String get totalEarnings => 'Zyski ogółem';

  @override
  String get platformRevenueShare => 'Udział w dochodach platformy';

  @override
  String get regionPerformance => 'Wydajność regionu';

  @override
  String get assignSubAdmin => 'Przypisz Sub- Admin';

  @override
  String get revokePermission => 'Cofnięcie zezwolenia';

  @override
  String get grantPermission => 'Zezwolenie na przyznanie dotacji';

  @override
  String get permissionNeedsAdminRoleFirst =>
      'Wybierz rolę administratora jako pierwszy krok 1. Zezwolenia nie są przyznawane członkom nie @-@ admin automatycznie.';

  @override
  String get permissionGrantNeedsAdminRoleHint =>
      'Przyznanie nowego zezwolenia wymaga roli admina jako pierwszego kroku 1. Udzielone już zezwolenia mogą nadal zostać cofnięte.';

  @override
  String get permissionDelegation => 'Delegacja upoważnień';

  @override
  String get deletionApprovalPending => 'Usunięcie zatwierdzenia w oczekiwaniu';

  @override
  String get approveDeletion => 'Zatwierdzenie usunięcia';

  @override
  String get rejectDeletion => 'Odrzuć usunięcie @ info: whatsthis';

  @override
  String get deletionApproved => 'Zatwierdzone usunięcie';

  @override
  String get deletionRejected => 'Usunięcie odrzucone';

  @override
  String get pendingDeletions => 'W oczekiwaniu na usunięcie';

  @override
  String get ownerFullAccess => 'Pełnomocnik ds. pełnego dostępu';

  @override
  String get governorateAdmin => 'Admin gubernatora';

  @override
  String get centerAdmin => 'Centrum Admin';

  @override
  String get villageAdmin => 'Admin wioski';

  @override
  String get countryAdmin => 'Administracja kraju';

  @override
  String get regionGovernorate => 'Gubernator';

  @override
  String get regionCenter => 'Centrum';

  @override
  String get regionVillage => 'Wieś';

  @override
  String get regionEzba => 'Ezba';

  @override
  String get regionNagaa => 'Nagaa';

  @override
  String get regionCountry => 'Kraj';

  @override
  String get assignRegion => 'Przydziel region';

  @override
  String get selectGovernorate => 'Wybierz Governorate';

  @override
  String get selectCenter => 'Wybierz centrum';

  @override
  String get selectVillage => 'Wybierz Vills';

  @override
  String get noAdmins => 'Nie znaleziono admin';

  @override
  String get noPendingDeletions => 'Brak oczekujących skreśleń';

  @override
  String get allCaughtUp => 'Wszystko złapane!';

  @override
  String get deviceUnlockTitle => 'Odblokuj aplikację';

  @override
  String get deviceUnlockSubtitle =>
      'Zaloguj się za pomocą odcisków palców, urządzenia PIN, lub twarzy';

  @override
  String get deviceUnlockAction => 'Odblokuj';

  @override
  String get deviceUnlockAnotherAccount => 'Użyj innego konta';

  @override
  String get deviceUnlockFailed => 'Odblokuj awarię, spróbuj jeszcze raz';

  @override
  String get deviceUnlockLockedOut =>
      'Zbyt wiele urządzeń akceptuje, użyj hasła';

  @override
  String get deviceUnlockNotEnrolled =>
      'Nie zakwalifikowano biometrycznego urządzenia ani urządzenia';

  @override
  String get deviceUnlockStale =>
      'Oszczędzone referencje są unieważnione, zaloguj się hasłem';

  @override
  String get deviceUnlockSignOutFailed =>
      'Nie mogłem się podpisać na tym telefonie. Spróbuj ponownie, albo zamknij i ponownie otwórz app.';

  @override
  String get adminMgmtList => 'Zarządzanie administracją';

  @override
  String get adminMgmtRefresh => 'Odśwież';

  @override
  String get adminMgmtCreate => 'Utwórz admin';

  @override
  String get adminMgmtSearch => 'Przeszukaj administrację...';

  @override
  String get adminMgmtFilterRole => 'Rola';

  @override
  String get adminMgmtFilterStatus => 'Stan';

  @override
  String get adminMgmtFilterRegion => 'Region';

  @override
  String get adminMgmtAll => 'Wszystkie';

  @override
  String get adminMgmtRoleOwner => 'Właściciel';

  @override
  String get adminMgmtRoleAdmin => 'Admin';

  @override
  String get adminMgmtRoleCountryAdmin => 'Administrator kraju';

  @override
  String get adminMgmtRoleGovernorateAdmin => 'Administrator administracyjny';

  @override
  String get adminMgmtRoleCenterAdmin => 'Administrator centrum';

  @override
  String get adminMgmtRoleVillageAdmin => 'Administrator wsi';

  @override
  String get adminMgmtVerificationGrantOwnerOnly =>
      'Ten admin posiada grant weryfikacyjny. Tylko właściciel może je zdetonować lub dezaktywować.';

  @override
  String get adminMgmtPermSearch => 'Wyszukiwanie praw...';

  @override
  String get adminOwnerCheckFailed =>
      'Nie udało się zweryfikować, czy jesteś właścicielem. Pozwolenia tylko dla właściciela są oferowane dopiero po przejściu przez właściciela; inne działania są sprawdzane podczas próby.';

  @override
  String get adminPromoteRegionRequired =>
      'Wybierz region pierwszy administrator bez regionu jest odkopywany.';

  @override
  String get adminPromotePermsLoadFailed =>
      'Nie można wczytać aktualnych uprawnień. Spróbuj jeszcze raz, zanim oszczędzisz.';

  @override
  String get adminForbiddenTitle => 'Niedozwolone';

  @override
  String get adminForbiddenBody =>
      'Nie masz pozwolenia na otwarcie tego odcinka.';

  @override
  String get adminMgmtListCapHint =>
      'Pokazywanie pierwszych 200 admin. Użyj wyszukiwania, aby znaleźć inne.';

  @override
  String get adminWalletConfirmTitle => 'Potwierdź przekazanie';

  @override
  String get adminWalletLookupFirst =>
      'Najpierw sprawdź właściciela konta, potem potwierdź.';

  @override
  String adminWalletConfirmBody(String amount, String holder, String balance) {
    return 'Zastosuj $amount do portfela $holder? Nowa równowaga będzie $balance.';
  }

  @override
  String get adminWalletInsufficientBalance =>
      'Debet ten jest większy niż obecny bilans, więc byłby odrzucany.';

  @override
  String get adminWalletLookupForbidden =>
      'Tylko właściciel może zajrzeć do portfela.';

  @override
  String get adminWalletAccountNotFound =>
      'Nie znaleziono konta dla tego dowodu tożsamości.';

  @override
  String get memberRestoreSuccess => 'Przywrócony rachunek';

  @override
  String get memberRestoreFailed => 'Nie można przywrócić konta';

  @override
  String get adminMgmtStatusActive => 'Aktywne';

  @override
  String get adminMgmtStatusInactive => 'Nieaktywne';

  @override
  String get adminMgmtSortCreated => 'Najnowsze';

  @override
  String get adminMgmtSortName => 'Nazwa';

  @override
  String get adminMgmtSortRole => 'Rola';

  @override
  String get adminMgmtRegion => 'Region';

  @override
  String get adminMgmtUnknown => 'Nieznany';

  @override
  String get adminMgmtPage => 'Strona';

  @override
  String get adminMgmtNoAdmins => 'Nie znaleziono admin';

  @override
  String get adminMgmtFailed => 'Operacja nieudana';

  @override
  String get adminMgmtCreateTitle => 'Utwórz konto administratora';

  @override
  String get adminMgmtFullName => 'Pełna nazwa';

  @override
  String get adminMgmtEmail => 'E @-@ mail';

  @override
  String get adminMgmtFullNameRequired => 'Pełna nazwa jest wymagana';

  @override
  String get adminMgmtEmailInvalid => 'Wprowadź poprawny e @-@ mail';

  @override
  String get adminMgmtPassword => 'Hasło';

  @override
  String get adminMgmtPasswordHint => 'Co najmniej 8 znaków';

  @override
  String get adminMgmtSelectSupervisor => 'Wybierz kierownika';

  @override
  String get adminMgmtSelectRegion => 'Wybierz region';

  @override
  String get adminMgmtNone => 'Brak';

  @override
  String get adminMgmtCancel => 'Anuluj';

  @override
  String get adminMgmtCreateSuccess => 'Utworzono konto administratora';

  @override
  String get adminMgmtProfile => 'Profil administracyjny';

  @override
  String get adminMgmtIdentity => 'Tożsamość';

  @override
  String get adminMgmtAccountStatus => 'Status konta';

  @override
  String get adminMgmtLastActivity => 'Ostatnia aktywność';

  @override
  String get adminMgmtNotTracked => 'Nieśledzony';

  @override
  String get adminMgmtHierarchy => 'Hierarchia';

  @override
  String get adminMgmtSupervisor => 'Inspektor';

  @override
  String get adminMgmtChangeSupervisor => 'Organ sprawujący nadzór nad zmianą';

  @override
  String get adminMgmtRegionScope => 'Zakres regionu';

  @override
  String get adminMgmtScopeSelf => 'Tylko ja';

  @override
  String get adminMgmtScopeDescendants => 'Samo + potomkowie';

  @override
  String get adminMgmtAssignRegion => 'Przypisz region';

  @override
  String get adminMgmtPermissions => 'Uprawnienia';

  @override
  String get adminMgmtEffective => 'Skuteczne uprawnienia';

  @override
  String get adminMgmtGranted => 'Wyraźnie przyznane';

  @override
  String get adminMgmtGrant => 'Dotacja';

  @override
  String get adminMgmtRevoke => 'Cofnij';

  @override
  String get adminMgmtAudit => 'Historia audytu';

  @override
  String get adminMgmtNoAudit => 'Brak historii audytu';

  @override
  String get adminMgmtDeactivate => 'Dezaktywacja';

  @override
  String get adminMgmtReactivate => 'Reaktywacja';

  @override
  String get adminMgmtConfirm => 'Potwierdź';

  @override
  String get adminMgmtReason => 'Powód';

  @override
  String get adminMgmtReasonHint => 'Proszę podać powód takiego działania.';

  @override
  String get adminMgmtId => 'ID';

  @override
  String get adminMgmtStatus => 'Stan';

  @override
  String get adminMgmtScope => 'Zakres';

  @override
  String get adminMgmtNotFound => 'Admin nie znaleziono';

  @override
  String get adminMgmtAssignRole => 'Przypisanie roli';

  @override
  String get adminMgmtSelectRole => 'Wybierz rolę';

  @override
  String get adminMgmtRoleUpdated => 'Aktualizacja roli';

  @override
  String get adminMgmtGrantedUpdated => 'Aktualizacja uprawnień';

  @override
  String get adminMgmtNoGrants => 'Brak wyraźnych dotacji do cofnięcia';

  @override
  String get adminMgmtRole => 'Rola';

  @override
  String get adminMgmtRoleLabel => 'Rola';

  @override
  String get adminMgmtCreatedAt => 'Utworzony w';

  @override
  String get adminMgmtActions => 'Działania';

  @override
  String get adminMgmtDeactivated => 'Admin dezaktywowany';

  @override
  String get adminMgmtReactivated => 'Reaktywowany admin';

  @override
  String get adminMgmtSupervisorUpdated => 'Aktualizacja inspektora';

  @override
  String get adminMgmtRegionUpdated => 'Region zaktualizowany';

  @override
  String get bookingSubmitted => 'Rezerwacja przekazana pomyślnie';

  @override
  String get bookingErrorRetry =>
      'Wystąpił błąd. Proszę spróbować jeszcze raz.';

  @override
  String get reservations => 'Zastrzeżenia';

  @override
  String get reset => 'Przywróć';

  @override
  String get signOut => 'Podpisz';

  @override
  String get image => 'Obrazek';

  @override
  String get nameAr => 'Imię i nazwisko ( nazwa )';

  @override
  String get nameEn => 'Imię i nazwisko ( nazwa )';

  @override
  String get sortOrder => 'Sortuj kolejność';

  @override
  String get actions => 'Działania';

  @override
  String get complete => 'Kompletny';

  @override
  String get upload => 'Wysyłanie';

  @override
  String get uploading => 'Przeładowanie';

  @override
  String get descendants => 'Suszarnie';

  @override
  String get self => 'Ja';

  @override
  String get userApproved => 'Użytkownik zatwierdzony pomyślnie';

  @override
  String get userRejected => 'Odrzucony użytkownik';

  @override
  String get adminAssigned => 'Przydzielony administrator';

  @override
  String get auditResourceServiceCategory => 'Kategoria usługi';

  @override
  String get auditCommissionRateUpdated => 'Aktualizacja stawki Prowizji';

  @override
  String get walletTxCredit => 'Kredyt';

  @override
  String get walletTxDebit => 'Depozyt';

  @override
  String get roleUpdated => 'Aktualizacja roli';

  @override
  String get addCategory => 'Dodaj kategorię';

  @override
  String get deleteCategory => 'Usuń kategorię';

  @override
  String deleteCategoryConfirm(Object name) {
    return 'Usunąć \"$name\"? Tego nie można cofnąć.';
  }

  @override
  String get adminCategories => 'Kategorie';

  @override
  String get adminCategoriesSubtitle =>
      'Zarządzaj magazynami, archiwizacjami, obrazkami i zamówieniami wyświetlania';

  @override
  String get adminCategoriesEmpty => 'Brak jeszcze kategorii';

  @override
  String get adminCategoriesEmptyHint =>
      'Dodaj pierwszą kategorię do rozpoczęcia';

  @override
  String get adminHomeServiceCategories => 'Kategorie usług domowych';

  @override
  String get adminHomeServiceCategoriesEmpty =>
      'Brak jeszcze kategorii usług domowych';

  @override
  String get adminVerificationsSubtitle =>
      'Przegląd i zatwierdzenie lub odrzucenie rejestracji handlowców i kierowców';

  @override
  String get adminVerificationsEmpty =>
      'Brak wniosków oczekujących na rozpatrzenie';

  @override
  String adminPendingCount(Object count) {
    return '$count oczekujące';
  }

  @override
  String get editCategory => 'Edytuj kategorię';

  @override
  String get uploadImage => 'Wyślij obraz';

  @override
  String get removeImage => 'Usuń obrazek';

  @override
  String get cancelReservationConfirm =>
      'Jesteś pewien, że chcesz anulować tę rezerwację?';

  @override
  String get add => 'Dodaj';

  @override
  String get documentUploaded => 'Dokument przesłany pomyślnie';

  @override
  String get sequence => 'Kolejność';

  @override
  String errorOccurred(Object error) {
    return 'Błąd: $error';
  }

  @override
  String get todayRides => 'Dostawy Todayhasses';

  @override
  String get noActiveTrip => 'Brak aktywnej dostawy';

  @override
  String get completedTrips => 'Ukończone dostawy';

  @override
  String get kpiActiveDeliveries => 'Aktywne dostawy';

  @override
  String get driverDuringTrip => 'Podczas dostawy';

  @override
  String get beforeTrip => 'Przed dostawą';

  @override
  String get afterTrip => 'Po dostawie';

  @override
  String get duringTrip => 'Podczas dostawy';

  @override
  String get beforeTripInstructions =>
      'Potwierdź adresatów odbioru. Sprawdź kolejność zamówień.';

  @override
  String get afterTripInstructions =>
      'Potwierdź ukończenie dostawy. Zbierz pasze.';

  @override
  String get duringTripInstructions => 'Podążaj za routą. Informuj klienta.';

  @override
  String get notifyOnRide => 'Powiadomienie o dostawie';

  @override
  String get notifyOnRideDescription =>
      'Alarm zaufanych kontaktów, gdy dostawa rozpoczyna';

  @override
  String get autoShareTrip => 'Dostawa auto- share';

  @override
  String get autoShareTripDescription =>
      'Automatycznie udostępniaj dostawy na żywo zaufanym kontaktom';

  @override
  String get availability => 'Dostępność';

  @override
  String get customersCanPlaceOrders => 'Klienci mogą składać zamówienia';

  @override
  String get temporarilyUnavailable => 'Tymczasowo niedostępny';

  @override
  String get storeOpenForBusiness => 'Sklep jest otwarty dla biznesu';

  @override
  String get availabilityHint =>
      'Wyłączyć, aby zastosować tymczasowe zbliżenie. Backend pozostaje źródłem prawdy.';

  @override
  String get weeklySchedule => 'Schemat tygodniowy';

  @override
  String get noScheduleSet => 'Brak harmonogramu';

  @override
  String get configureWorkingHours =>
      'Skonfiguruj godziny pracy od osadów handlowych.';

  @override
  String get pendingReview => 'W oczekiwaniu na przegląd';

  @override
  String get notSubmitted => 'Nie przedłożono jeszcze';

  @override
  String get reapply => 'Ponowne zastosowanie';

  @override
  String get choose => 'Wybierz';

  @override
  String get notUploaded => 'Nie przesłano';

  @override
  String get documentsSubmittedForReview =>
      'Dokumenty przedłożone do przeglądu';

  @override
  String uploadedForReview(Object label) {
    return '$label Wniesiony do przeglądu';
  }

  @override
  String get replace => 'Zastąp';

  @override
  String get license => 'Licencja zawodowa';

  @override
  String get certification => 'Certyfikacja';

  @override
  String get docPreview => 'Podgląd dokumentu';

  @override
  String docRemoved(Object label) {
    return '$label usunięty';
  }

  @override
  String get financialCenter => 'Centrum Finansowe';

  @override
  String get walletBalance => 'Saldo portfela';

  @override
  String get commission => 'Prowizja';

  @override
  String get noTransactionsYet => 'Jeszcze żadnych transakcji.';

  @override
  String get pleaseLogInFinances => 'Zaloguj się, żeby zobaczyć finanse.';

  @override
  String get topUpAccount => 'Konto typu top up';

  @override
  String get accountId => 'Identyfikator rachunku';

  @override
  String get accountType => 'Rodzaj rachunku';

  @override
  String get provider => 'Sprzedawca';

  @override
  String get providerAdminLabel => 'Sprzedawca (usługi)';

  @override
  String get note => 'Uwaga';

  @override
  String get directTopupSuccess => 'Konto sfinansowane pomyślnie';

  @override
  String directTopupFailed(Object reason) {
    return 'Nie powiodło się: $reason';
  }

  @override
  String get accountIdRequired => 'Identyfikator konta jest wymagany';

  @override
  String get requestTopUp => 'Poprosić o uzupełnienie';

  @override
  String get noTopUpRequests => 'Nie ma jeszcze żadnych próśb.';

  @override
  String topUpRequestCreated(Object code) {
    return 'Zapytanie do góry: $code';
  }

  @override
  String get submitRequest => 'Złożenie wniosku';

  @override
  String get pendingTopups => 'W oczekiwaniu na uzupełnienia';

  @override
  String get graceLabel => 'Grace.';

  @override
  String graceUsed(Object limit, Object remaining, Object used) {
    return 'Używane $used / Limit $limit ($remaining Pozostawanie )';
  }

  @override
  String get topUpHistory => 'Historia typu top @-@ up';

  @override
  String get transferReference => 'Referencja przelewu (opcjonalnie)';

  @override
  String get messageOptional => 'Wiadomość (opcjonalnie)';

  @override
  String get paymentBankTransfer => 'Przelew bankowy';

  @override
  String get paymentInstapay => 'InstaPay';

  @override
  String get paymentVodafoneCash => 'Vodafone Cash';

  @override
  String get paymentWallet => 'Portfel';

  @override
  String get walletPaymentFailed =>
      'Niewystarczający bilans portfela, najpierw doładowanie';

  @override
  String get paymentCash => 'Gotówka';

  @override
  String get proofOfPayment => 'Dowód zapłaty';

  @override
  String get tapToAddProof => 'Dotknij, aby dołączyć dowód transferu';

  @override
  String get changeProof => 'Zmień dowód';

  @override
  String get verification => 'Weryfikacja';

  @override
  String get identity => 'Tożsamość';

  @override
  String get exitAppTitle => 'Aplikacja Exit';

  @override
  String get exitAppConfirm => 'Jesteś pewien, że chcesz wyjść z appa?';

  @override
  String get exitApp => 'Wyjście';

  @override
  String get stayInApp => 'Zostań na peronie.';

  @override
  String get serviceOther => 'Inne';

  @override
  String get noRequestsYet => 'Brak wniosków';

  @override
  String get adminStartReview => 'Rozpoczęcie przeglądu';

  @override
  String get statusPending => 'Oczekiwanie';

  @override
  String get statusReviewing => 'Przegląd';

  @override
  String get statusApproved => 'Zatwierdzone';

  @override
  String get statusRejected => 'Odrzucone';

  @override
  String get statusCompleted => 'Zakończono';

  @override
  String get statusCancelled => 'Anulowane';

  @override
  String get pickupAddress => 'Adres odbioru';

  @override
  String get dropoffAddress => 'Adres upuszczenia';

  @override
  String get myRequests => 'Moje prośby';

  @override
  String get noProvidersFound => 'Nie znaleziono kupców';

  @override
  String get noProvidersNearby =>
      'Żadnych kupców w pobliżu ciebie. Spróbuj większy promień lub sprawdź później';

  @override
  String get searchRadius => 'Promień wyszukiwania';

  @override
  String get perHour => '/ Godzina';

  @override
  String get scheduledTime => 'Zaplanowany czas (opcjonalnie)';

  @override
  String get openInMaps => 'Otwórz w mapach';

  @override
  String get chooseDateTime => 'Wybierz datę';

  @override
  String get editScheduleTime => 'Edycja';

  @override
  String get placeAndMap => 'Umieść mapę';

  @override
  String get openInMapsHint => 'Zobacz położenie samochodu driverens na mapie';

  @override
  String get fillRequiredFields => 'Proszę wypełnić wszystkie wymagane pola';

  @override
  String get enterPickupHint => 'np. 15 Talaat Harb St., Downtown';

  @override
  String get enterDropoffHint => 'np. Nowy Kair, Fifth Settlement';

  @override
  String get enterPhoneHint => 'np. 01012345678';

  @override
  String get enterNoteHint => 'Notatka fakultatywna dla kierowcy';

  @override
  String get seatsLabel => 'siedzenia';

  @override
  String get rateProvider => 'Oceń swojego kupca';

  @override
  String get rateService => 'Oceń tę usługę';

  @override
  String get rateUs => 'Oceń nas';

  @override
  String get moderationSection => 'Moderacja zawartości';

  @override
  String get adminReviewsModeration => 'Modernizacja przeglądów';

  @override
  String get merchantReviews => 'Przeglądy handlowców';

  @override
  String get serviceReviews => 'Przeglądy usług';

  @override
  String get deleteReviewAction => 'Usuń przegląd';

  @override
  String get confirmDeleteReview =>
      'Skreślić tę recenzję i jej komentarz trwale?';

  @override
  String get deleteMerchant => 'Usuń kupca';

  @override
  String get confirmDeleteMerchant =>
      'Usuwanie kupca na stałe usuwa wszystkie produkty i przeglądy. Kontynuować?';

  @override
  String get demoShop => 'Sklep z demo';

  @override
  String get markDemoShop => 'Zaznacz jako sklep demo';

  @override
  String get unmarkDemoShop => 'Odznacz sklep demo';

  @override
  String get purgeDemoShop => 'Usuń całkowicie sklep demo';

  @override
  String get purgeDemoShopConfirm =>
      'To trwale usuwa sklep i wszystko pod nim: produkty, zamówienia, jazdy, przeglądy, wypłaty i księgi row. To nie może być cofnięte. Wpisz poniższą nazwę sklepu do potwierdzenia.';

  @override
  String get purgeDemoShopTypeName => 'Wpisz nazwę sklepu';

  @override
  String get demoShopPurged => 'Demo sklep usunięty całkowicie';

  @override
  String get demoShopPurgeFailed => 'Nie można usunąć sklepu demo';

  @override
  String get demoShopMarked => 'Oznaczony jako sklep demo';

  @override
  String get demoShopUnmarked => 'Usunięty znak demo';

  @override
  String get deleted => 'Usunięty pomyślnie';

  @override
  String get deleteFailed => 'Usuń awarię, spróbuj ponownie';

  @override
  String get deleteSoftFailed =>
      'Nie można twardego usuwaniaCommendated by past ordersRecommendation; element został ukryty zamiast';

  @override
  String get checkForUpdate => 'Sprawdź aktualizację';

  @override
  String get checkingForUpdate => 'Sprawdzanie aktualizacji';

  @override
  String get youAreUpToDate => 'Jesteś na najnowszej wersji';

  @override
  String get updateAvailableNow => 'Nowa wersja jest dostępna';

  @override
  String get serviceCategoryDoctor => 'Rezerwacja lekarza';

  @override
  String get serviceCategoryNurse => 'Pielęgniarstwo';

  @override
  String get serviceCategoryTeacher => 'Szkolenie';

  @override
  String get serviceCategoryBarber => 'Barber';

  @override
  String get serviceCategoryPlumbing => 'Instalacje instalacyjne';

  @override
  String get serviceCategoryElectrical => 'Elektryczne';

  @override
  String get serviceCategoryCarpentry => 'Stolarka';

  @override
  String get serviceCategoryPainting => 'Malowanie';

  @override
  String get serviceCategoryCleaning => 'Czyszczenie';

  @override
  String get serviceCategoryAcMaintenance => 'Konserwacja AC';

  @override
  String get serviceCategoryPipeChange => 'Zmiana rurociągu';

  @override
  String get serviceCategoryPlastering => 'Tynkowanie';

  @override
  String get serviceCategoryCarpetCleaning => 'Czyszczenie dywanów';

  @override
  String get serviceCategoryDishRepair => 'Naprawa naczyń';

  @override
  String get serviceCategoryPestControl => 'Kontrola pestkowa';

  @override
  String get serviceCategoryApplianceRepair => 'Naprawa urządzeń';

  @override
  String get selectAll => 'Zaznacz wszystkie';

  @override
  String selectedCount(int count) {
    return '$count wybrany';
  }

  @override
  String get adminManagementMode => 'Tryb zarządzania';

  @override
  String get inventory => 'Spis treści';

  @override
  String get noInventoryItems => 'Nie ma jeszcze spisu.';

  @override
  String get noInventoryItemsDescription =>
      'Dodaj produkty i ustawić ich zasoby, aby rozpocząć śledzenie wynalazku.';

  @override
  String get products => 'Produkty';

  @override
  String get lowStock => 'Niski poziom zapasów';

  @override
  String get stockQuantity => 'Ilość zapasów';

  @override
  String get lowStockThreshold => 'Alarm dla niskiego poziomu zapasów';

  @override
  String get availableLabel => 'dostępne';

  @override
  String get noMerchantAccount => 'Brak konta handlowego';

  @override
  String get noMerchantAccountDescription =>
      'Konto to nie jest jeszcze powiązane ze sklepem handlowym.';

  @override
  String get refresh => 'Odśwież';

  @override
  String get storefront => 'Witryna sklepu';

  @override
  String get storeIdentity => 'Tożsamość sklepu';

  @override
  String get storeName => 'Nazwa sklepu';

  @override
  String get logoUrl => 'Logo URL';

  @override
  String get deliveryPolicy => 'Polityka dostawy';

  @override
  String get storefrontAdminManaged =>
      'Fee dostawy, minimalne zamówienie, czas dostawy i kategorii sklepu są ustalane przez admin.';

  @override
  String get deliveryTimeMinutes => 'Czas dostawy (minuty)';

  @override
  String get openAlerts => 'Otwórz';

  @override
  String get markResolved => 'Rozwiązanie';

  @override
  String get dismiss => 'Odmaszerować';

  @override
  String get auditLog => 'Dziennik audytu';

  @override
  String get noAuditEntries => 'Brak wpisów do kontroli';

  @override
  String get noAuditEntriesDescription =>
      'Pojawią się tu działania administracyjne.';

  @override
  String get searchAudit => 'Działania poszukiwawcze lub zasoby';

  @override
  String get assignToMe => 'Przypisz mi';

  @override
  String get complaintAssignedToYou => 'Skarga została ci przydzielona.';

  @override
  String get bookings => 'rezerwacje';

  @override
  String get slaCompliance => 'SLA';

  @override
  String get deliveryRides => 'Jeźdźce';

  @override
  String get deliveryDetails => 'Szczegóły dotyczące dostawy';

  @override
  String get otpPrompt => 'Wprowadź kod potwierdzenia';

  @override
  String get arriveAtPickup => 'Przyjechał w pickup';

  @override
  String get startDelivery => 'Rozpocząć dostawę';

  @override
  String get completeDelivery => 'Pełna dostawa';

  @override
  String get orderNotFound => 'Porządek nieznaleziony';

  @override
  String get items => 'Pozycje';

  @override
  String get fare => 'Opłata';

  @override
  String expectedMinutes(Object minutes) {
    return '$minutes min';
  }

  @override
  String expectedKm(Object km) {
    return '$km km';
  }

  @override
  String get selectServiceProvider => 'Wybierz kupca';

  @override
  String get noProvidersDescription =>
      'Nie znaleziono kupców dla tej kategorii.';

  @override
  String get bookingDateTime => 'Data i godzina rezerwacji';

  @override
  String get problemDescriptionHint => 'Opisz problem szczegółowo...';

  @override
  String get additionalNotes => 'Dodatkowe uwagi';

  @override
  String get submitSettlement => 'Prześlij rozliczenie';

  @override
  String get instapay => 'InstaPay';

  @override
  String get settlementSubmitted => 'Rozliczenie przesłane';

  @override
  String get settlements => 'Rozliczenia';

  @override
  String get addPlatformReceivingAccount => 'Dodaj konto odbiorcze platformy';

  @override
  String get receivingAccountAdded => 'Dodano rachunek otrzymujący';

  @override
  String get addReceivingWallet => 'Dodaj Portfel odbioru';

  @override
  String get receivingWalletAdded => 'Dodano portfel';

  @override
  String get receivingAccounts => 'Rachunki otrzymujące';

  @override
  String get globalFinancialAudit => 'Globalny audyt finansowy';

  @override
  String get byRegion => 'W podziale na regiony';

  @override
  String get recentCollections => 'Najnowsze zbiory';

  @override
  String get recentSettlements => 'Niedawne rozliczenia';

  @override
  String get graceLimitUpdated => 'Zaktualizowany limit graniczny';

  @override
  String get graceManagement => 'Zarządzanie łaską';

  @override
  String get fetch => 'Pobierz';

  @override
  String get updateGraceLimit => 'Aktualizuj limit Grace';

  @override
  String get regionalCollections => 'Zbiory regionalne';

  @override
  String get settlementApproved => 'Rozliczenie zatwierdzone';

  @override
  String get settlementRejected => 'Rozliczenie odrzucone';

  @override
  String get confirmApprove => 'Zatwierdzenie';

  @override
  String get confirmReject => 'Odrzuć';

  @override
  String get areYouSure => 'Jesteś pewien?';

  @override
  String get topupApproved => 'Zatwierdzone do góry';

  @override
  String get topupRejected => 'Top- up odrzucone';

  @override
  String get rejectReason => 'Powód odrzucenia';

  @override
  String get reviewedByAdmin => 'Przegląd dokonany przez admin';

  @override
  String topupConfirmBody(Object amount, Object symbol) {
    return 'Zatwierdzenie uzupełnienia $amount $symbol? Zostanie on natychmiast zapisany do portfela członkowskiego.';
  }

  @override
  String get approveConfirmBody =>
      'Zatwierdzić to rozliczenie? Kwota zostanie wypłacona.';

  @override
  String get rejectConfirmBody =>
      'Odrzucenie tej ugody? Nie można tego cofnąć z tego scenariusza.';

  @override
  String get approveDeletionTitle => 'Zatwierdzić usunięcie konta?';

  @override
  String get approveDeletionBody =>
      'To na stałe usuwa konto członka i jego dane. To nie może być oddane.';

  @override
  String get rejectDeletionTitle => 'Odrzucić ten wniosek o usunięcie?';

  @override
  String get permanentActionWarning => 'Działanie to jest trwałe';

  @override
  String suspendDriverBody(Object name) {
    return 'Zawieszenie $name? Przestaną odbierać oferty dostawy do czasu ich wznowienia.';
  }

  @override
  String get operationFailed => 'Operacja nieudana';

  @override
  String get nameInArabic => 'Nazwa po arabsku';

  @override
  String get categoryName => 'Nazwa kategorii';

  @override
  String get increase => 'Zwiększenie';

  @override
  String get decrease => 'Zmniejszenie';

  @override
  String get showPassword => 'Pokaż hasło';

  @override
  String get moveUp => 'Przesuń się.';

  @override
  String get openDetails => 'Otwórz szczegóły';

  @override
  String get errorTimeout =>
      'Żądanie trwało zbyt długo. Proszę spróbować jeszcze raz.';

  @override
  String get errorUnauthenticated =>
      'Twoja sesja się skończyła. Proszę się jeszcze raz podpisać.';

  @override
  String get errorForbidden => 'Nie masz na to pozwolenia.';

  @override
  String get unsupportedImageType =>
      'Ten typ pliku nie jest obsługiwany. Wybierz zdjęcie';

  @override
  String get imageTooLarge =>
      'Zdjęcie jest za duże. To musi być 5 MB lub mniej';

  @override
  String get errorNotFound => 'Pozycja ta nie jest już dostępna.';

  @override
  String get errorConflict =>
      'Coś się zmieniło, kiedy pracowałeś. Odśwież i spróbuj ponownie.';

  @override
  String get errorServerIssue =>
      'Wystąpił błąd serwera. Proszę spróbować jeszcze raz.';

  @override
  String get adminDashboardOverview => 'Przegląd deski rozdzielczej';

  @override
  String get adminDashboardOverviewSubtitle =>
      'Licznik platformy na żywo w skrócie';

  @override
  String get adminLoadingLiveStats => 'Wczytywanie danych na żywo';

  @override
  String get adminTotalUsers => 'Użytkownicy ogółem';

  @override
  String get adminTotalMerchants => 'Sprzedawcy ogółem';

  @override
  String get adminTotalOrders => 'Zamówienia ogółem';

  @override
  String get adminActiveDrivers => 'Aktywne sterowniki';

  @override
  String get adminServiceBookings => 'Rezerwacje usług';

  @override
  String get noSettlementsYet => 'Brak rozliczeń.';

  @override
  String get submitSettlementHint =>
      'Prześlij rozliczenie, aby przenieść zebrane środki.';

  @override
  String get lookupAccount => 'Konto wyszukiwania';

  @override
  String get noGraceAccount => 'Brak konta';

  @override
  String get graceAccountHint =>
      'Wpisz poprawny UUID konta, aby zarządzać limitem gracji.';

  @override
  String get currentGrace => 'Obecna łaska';

  @override
  String get platformReceivingAccounts => 'Konta odbiorcze platformy';

  @override
  String get methodType => 'Rodzaj metody';

  @override
  String get displayNameLabel => 'Wyświetl nazwę';

  @override
  String get accountNameLabel => 'Nazwa rachunku';

  @override
  String get accountNumberLabel => 'Numer rachunku';

  @override
  String get walletNumberLabel => 'Numer portfela';

  @override
  String get instructionsLabel => 'Instrukcje';

  @override
  String get regionIdLabel => 'Kod identyfikacyjny regionu SIROUUID';

  @override
  String get addLabel => 'Dodaj';

  @override
  String get rejectTopUpTitle => 'Odrzucaj Top- Up';

  @override
  String get rejectTopUpReasonHint => 'Powód (wymagany)';

  @override
  String get adminLabel => 'Admin';

  @override
  String get noTopUpRequestsScope =>
      'Nie ma żadnych dodatkowych żądań w tym zakresie.';

  @override
  String get settlementsGraceLimit => 'Nowy limit karencji';

  @override
  String get settlementsGraceLimitHint => '0, 1, 2, 3, 4, 5, 6, 10...';

  @override
  String get adminOwnerGlobalAudit => 'Właściciel Globalny Audyt';

  @override
  String get chatPermissionsShort => 'Dostęp do czatu';

  @override
  String get registerWithPhoneFast => 'Szybka rejestracja z telefonem WhatsApp';

  @override
  String get verifyViaWhatsApp => 'Weryfikacja za pośrednictwem WhatsApp';

  @override
  String get phoneChangeUnavailable =>
      'Twój numer telefonu jest powiązany z weryfikacją WhatsApp i nie można go tu zmieniać.';

  @override
  String get phoneNotVerifiedHint =>
      'Zapisany jako numer kontaktowy (nie służy do logowania)';

  @override
  String get phoneAlreadyRegistered =>
      'Ten numer telefonu jest już zarejestrowany. Zaloguj się lub zresetuj hasło.';

  @override
  String get phoneIdentityMismatch =>
      'Zweryfikowany numer nie odpowiada tej rejestracji. Sprawdź swój numer i zweryfikuj ponownie.';

  @override
  String get phoneSignupRequired =>
      'Użyj swojego numeru telefonu i WhatsApp weryfikacji, lub kontynuować Googlee.';

  @override
  String get whatsappOtpTitle => 'WhatsApp Weryfikacja konta';

  @override
  String get whatsappOtpSubtitle =>
      'Otwórz WhatsApp i wyślij wiadomość weryfikacyjną z numeru, który otrzymałeś. Potwierdzimy to automatycznie.';

  @override
  String get sendCodeViaWhatsApp =>
      'Wyślij weryfikację za pośrednictwem WhatsApp';

  @override
  String get openWhatsAppToVerify => 'Otwórz WhatsApp do aktywacji';

  @override
  String whatsappCodeSentBanner(String code) {
    return 'Kod komunikatu weryfikacji: $code';
  }

  @override
  String get enterOtpCode => 'Wprowadź 6 @-@ cyfrowy kod weryfikacji';

  @override
  String get verifyAndActivateAccount => 'Weryfikacja konta aktywacji';

  @override
  String get resendWhatsAppCode => 'Przywróć kod';

  @override
  String get whatsappYourCodeLabel => 'Twój kod weryfikacyjny';

  @override
  String get copyOtpCode => 'Kopiuj kod';

  @override
  String get otpCodeCopied => 'Kod skopiowany';

  @override
  String get whatsappWaitingAuto =>
      'Czekam na potwierdzenie WhatsApp. Ten ekran aktualizuje się automatycznie po przyjeździe wiadomości.';

  @override
  String otpExpiresIn(String time) {
    return 'Kod wygasa w $time';
  }

  @override
  String get otpExpiredTitle => 'Kod wygasł';

  @override
  String get otpExpiredBody =>
      'Kody trwają 10 minut. Weź świeżą - to zajmuje kilka sekund.';

  @override
  String get requestNewOtpCode => 'Zdobądź nowy kod';

  @override
  String otpNotConfirmedYet(String phone) {
    return 'Jeszcze nie potwierdzone. Upewnij się, że wysłałeś wiadomość ze swojego WhatsApp ($phone), a potem daj mu kilka sekund.';
  }

  @override
  String get wrongPhoneNumberHint => 'Pomyłka? Zamknij to i wróć do edycji.';

  @override
  String resendOtpAvailableIn(String time) {
    return 'Przywróć dostępne w $time';
  }

  @override
  String get retryRequest => 'Spróbuj jeszcze raz';

  @override
  String get iSentItCheckNow => 'Wysłałem go - sprawdź teraz';

  @override
  String get phoneOrEmailOrUsername => 'Numer telefonu lub nazwa użytkownika';

  @override
  String get phoneOptionalEmailHint =>
      'E-mail (opcjonalnie — generowany automatycznie z numeru telefonu, jeśli puste)';

  @override
  String get whatsappVerifiedSuccess =>
      'Numer telefonu zweryfikowany przez WhatsApp pomyślnie!';

  @override
  String get invalidOtpCode => 'Nieprawidłowy lub nieważny kod weryfikacji.';

  @override
  String get pickLocationOnMap => 'Wybierz dokładną lokalizację na mapie';

  @override
  String get pickLocationOnMapCompact => 'Wybierz miejsce';

  @override
  String get exactLocationRequired =>
      'Wybierz dokładną lokalizację na mapie, żeby kurier mógł cię znaleźć.';

  @override
  String get pickOnMap => 'Wybierz na mapie';

  @override
  String get smartGpsHighPrecision => 'Ultra- Precyzyjne Smart GPS';

  @override
  String get acquiringHighAccuracyGps =>
      'Ustalanie pozycji GPS z wysoką dokładnością';

  @override
  String get acquiringLocationCompact => 'Szukam lokalizacji…';

  @override
  String gpsLockedWithinMeters(String meters) {
    return 'GPS o wysokiej dokładności zablokowany (±$meters m)';
  }

  @override
  String gpsAccuracyCompact(String meters) {
    return 'Dokładność ±$meters m';
  }

  @override
  String get dragMapToRefineLocation =>
      'Przesuń mapę, aby umieścić zawleczkę na twoim progu.';

  @override
  String get dragMapToRefineLocationCompact => 'Przeciągnij, by wybrać';

  @override
  String get confirmSelectedLocation => 'Potwierdź dokładne położenie';

  @override
  String get selectedAddressLabel => 'Wybrana lokalizacja';

  @override
  String get useSmartGpsLocation => 'Wykryj dokładnie moją lokalizację';

  @override
  String get requireProviderDocumentsTitle =>
      'Wymagane dokumenty sklepu handlowego';

  @override
  String get requireProviderDocumentsSubtitle =>
      'Po rezygnacji z abbled, restauracje i sprzedawcy mogą zarejestrować się i działać natychmiast bez wysyłania gazet sklepowych.';

  @override
  String get ownerExclusiveControlBadge => 'Władza wyłączności';

  @override
  String get providerDocumentsDisabledNotice =>
      'Tryb szybkiego startu aktywny: przesyłanie dokumentów jest obecnie wstrzymane przez właściciela platformy.';

  @override
  String get providerDocumentsOptionalBadge =>
      'Opcjonalnie podczas początkowej fazy startowej';

  @override
  String get navigateToPickup => 'Nawiguj do odbioru';

  @override
  String get navigateToCustomer => 'Przejdź do Klienta';

  @override
  String get callCustomer => 'Zadzwoń do klienta';

  @override
  String get whatsappCustomer => 'WhatsApp Klient';

  @override
  String get callMerchant => 'Zadzwoń do sklepu';

  @override
  String get whatsappMerchant => 'Sklep WhatsApp';

  @override
  String get liveDeliveryMapTitle => 'Mapa klienta trasy na żywo';

  @override
  String get pickupPointLabel => 'Punkt odbioru (sklep)';

  @override
  String get dropoffPointLabel => 'Punkt dostawy (klient)';

  @override
  String get orderItemsSummary => 'Pozycje zamówienia';

  @override
  String get deliveryNotesLabel => 'Uwagi do dostawy';

  @override
  String estimatedMinutesValue(int minutes) {
    return '$minutes min';
  }

  @override
  String get confirmCancelDeliveryTitle => 'Anulować aktywną dostawę?';

  @override
  String get confirmCancelDeliveryBody =>
      'Jesteś pewien, że chcesz anulować tę przesyłkę?';

  @override
  String get reportIncidentTitle => 'Zgłoś problem';

  @override
  String get reportIncidentBody =>
      'Zamówienie jest już z kierowcą, więc nie można go po prostu anulować. Zgłosić problem i wsparcie będzie krok naprzód.';

  @override
  String get incidentKindBreakdown => 'Podział pojazdu';

  @override
  String get incidentKindAccident => 'Wypadek';

  @override
  String get incidentKindGoodsDamaged => 'Towary uszkodzone';

  @override
  String get incidentKindCustomerUnreachable => 'Klient nieosiągalny';

  @override
  String get incidentKindOther => 'Coś innego.';

  @override
  String get incidentNoteHint => 'Co się stało? (opcjonalnie)';

  @override
  String get incidentReported => 'Raport sent. Wsparcie się tym zajmie.';

  @override
  String get sendReport => 'Wyślij raport';

  @override
  String get radarSearchingForOrders =>
      'Skanowanie pobliskich stref dla przychodzących zamówień';

  @override
  String get onlineReadyForOrders => 'Jesteś online i gotowy do zamówień';

  @override
  String get offlineTapToGoOnline =>
      'Jesteś Offline AdvisToggle do odbierania zamówień';

  @override
  String get pickStoreLocationOnMap => 'Ustaw lokalizację sklepu na mapie';

  @override
  String get useCurrentStoreGps => 'Użyj bieżącego GPS do Sklepu';

  @override
  String get storeCoordinatesSaved =>
      'Przechowuj zaktualizowane współrzędne mapy';

  @override
  String get copyHoursToAllDays => 'Zastosuj do wszystkich dni';

  @override
  String get uploadProductPhoto => 'Wyślij zdjęcie produktu';

  @override
  String get productImagesTitle => 'Zdjęcia produktów';

  @override
  String productImagesCount(String count, String max) {
    return '$count z $max';
  }

  @override
  String get productImagesHint =>
      'Przeciągnij, aby zmienić kolejność. Pierwsze zdjęcie jest główne.';

  @override
  String get productImagesLoadFailed =>
      'Nie moglibyśmy załadować tych zdjęć. Ustawić przed ich edycją.';

  @override
  String get productImagesAdd => 'Dodaj zdjęcia';

  @override
  String get productImagesMainBadge => 'Główne';

  @override
  String get productImagesRemove => 'Usuń zdjęcie';

  @override
  String productImagesLimit(String max) {
    return 'Możesz dodać do $max zdjęcia na produkt.';
  }

  @override
  String get productImagesFormats =>
      'JPG, PNG lub WebP, do 5 MB każdy. Zdjęcia są automatycznie zmieniane, więc ładują szybko na starszych telefonach.';

  @override
  String productGalleryPhotoLabel(String n, String total) {
    return 'Zdjęcie $n z $total';
  }

  @override
  String get toggleProductAvailability => 'Włączenie / wyłączenie dostępności';

  @override
  String get startOrderDelivery => 'Przesyłka';

  @override
  String get orderCustomerPhone => 'Telefon klienta';

  @override
  String get orderDeliveryAddress => 'Adres dostawy';

  @override
  String get orderSpecialNotes => 'Specjalne instrukcje';

  @override
  String get autoProvisionedStoreReady =>
      'Twój profil sklepu jest aktywny i gotowy';

  @override
  String get dispatchDeliveryDriver => 'Kierowca wysyłki';

  @override
  String get driverDispatchedSuccess => 'Kierowca wysyłki żądał!';

  @override
  String get storeOpenStatus => 'Sklep jest otwarty i przyjmuje zamówienia';

  @override
  String get storeClosedStatus => 'Sklep jest obecnie zamknięty';

  @override
  String get uploadStoreLogo => 'Wyślij logo sklepu';

  @override
  String get uploadStoreCover => 'Wyślij zdjęcie okładki';

  @override
  String get storeCategoryLabel => 'Kategoria Sklepy / Serwis';

  @override
  String get serviceBookingsTitle => 'Rezerwacje usług';

  @override
  String get tableReservationsTitle => 'Rezerwacje tabelkowe';

  @override
  String get markSeated => 'Oznakowanie';

  @override
  String get markCompleted => 'Znak zakończony';

  @override
  String guestsCount(int count) {
    return '$count goście';
  }

  @override
  String get primaryBranchBadge => 'Pierwotne';

  @override
  String get branchDeleted => 'Oddział usunięty';

  @override
  String get merchantReplyLabel => 'Zapisz odpowiedź';

  @override
  String get writeReplyHint => 'Napisz swoją odpowiedź do klienta';

  @override
  String get receivingAccountTitle =>
      'Platforma odbierania kont ( According Transfer To)';

  @override
  String get copyAccountNumber => 'Kopiuj konto / numer portfela';

  @override
  String get viewDocumentTooltip => 'Podgląd dokumentu';

  @override
  String get switchWorkspace => 'Przełącznik Service / Workspace';

  @override
  String get activeWorkspaceLabel => 'Aktywna linia biznesowa';

  @override
  String get requestAdditionalService => 'Dodaj inną firmę / usługę';

  @override
  String get additionalServiceHint =>
      'Aplikacja do obsługi dodatkowej linii usługowej na jednym koncie wymaga zatwierdzenia przez administrację.';

  @override
  String get serviceDisplayName => 'Nazwa przedsiębiorstwa / usługi';

  @override
  String get serviceRequestSubmitted =>
      'Prośba sent! Czekam na admin approval.';

  @override
  String get ownerAllModesUnlocked =>
      'Akcesoria właściciela: Wszystkie usługi Vertical odblokowane';

  @override
  String get multiServiceRequestsTitle =>
      'Wnioski o rozszerzenie zakresu usług wielousługowych';

  @override
  String get noMultiServiceRequests =>
      'Brak oczekujących wniosków o wielousługowe usługi';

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
  String get notificationsTooltip => 'Powiadomienia';

  @override
  String get tapToAnswer => 'Dotknij, aby odpowiedzieć';

  @override
  String get pushChannelName => 'Delwaqty Powiadomienia';

  @override
  String get pushChannelDescription =>
      'Zamówienia, przejazdy, wiadomości i ważne aktualizacje';

  @override
  String get notifNewSupportMessageTitle => 'Nowy komunikat wsparcia';

  @override
  String get notifNewSupportMessageBody =>
      'Masz nową odpowiedź w czacie wsparcia';

  @override
  String get notifNewCustomerMessageTitle => 'Nowa wiadomość dla klienta';

  @override
  String get notifNewCustomerMessageBody =>
      'Klient odpowiedział w czacie wsparcia';

  @override
  String get notifSupportEscalatedTitle => 'Eskalowany czat wsparcia';

  @override
  String get notifSupportEscalatedBody =>
      'Twój czat został zwiększony do następnego poziomu wsparcia.';

  @override
  String get notifEmergencySupportTitle =>
      'Wniosek o wsparcie w przypadku awarii';

  @override
  String get notifEmergencySupportBody =>
      'Konieczna jest natychmiastowa pomoc.';

  @override
  String get notifNewComplaintTitle => 'Nowa skarga';

  @override
  String get notifNewComplaintBody => 'Nowa skarga wymaga przeglądu';

  @override
  String get notifComplaintUpdateTitle => 'Aktualizacja skargi';

  @override
  String get notifComplaintUpdateBody =>
      'Twój status skargi został zaktualizowany.';

  @override
  String get notifVerificationApprovedTitle => 'Weryfikowany rachunek';

  @override
  String get notifVerificationApprovedBody =>
      'Twoja weryfikacja konta została zatwierdzona.';

  @override
  String get notifVerificationRejectedTitle => 'Aktualizacja weryfikacji';

  @override
  String get notifVerificationRejectedBody =>
      'Twoja weryfikacja wymaga uwagi. Proszę sprawdzić szczegóły.';

  @override
  String get notifTopupApprovedTitle => 'Top- up Zatwierdzony';

  @override
  String get notifTopupApprovedBody =>
      'Twój wniosek o uzupełnienie portfela został zatwierdzony i uznany.';

  @override
  String get notifWalletCreditedTitle => 'Portfel kredytowany';

  @override
  String get notifWalletCreditedBody =>
      'Twój portfel został zaktualizowany przez administrację.';

  @override
  String get notifServiceApprovedTitle => 'Zatwierdzona linia serwisowa';

  @override
  String get notifServiceApprovedBody =>
      'Twoja dodatkowa linia serwisowa została zatwierdzona.';

  @override
  String get notifServiceRejectedTitle => 'Uaktualnienie linii serwisowej';

  @override
  String get notifServiceRejectedBody =>
      'Twoja prośba o dodatkową linię serwisową została zweryfikowana.';

  @override
  String get clearCartTitle => 'Wyczyścić karton?';

  @override
  String get clearCartConfirm =>
      'Jesteś pewien, że chcesz usunąć wszystkie przedmioty ze swojego koszyka?';

  @override
  String confirmTopUpMessage(String amount, String currency) {
    return 'Doładować portfel kwotą $amount $currency?';
  }

  @override
  String confirmWithdrawAmount(String amount, String currency) {
    return 'Wypłacić $amount $currency?';
  }

  @override
  String get confirmBookingMessage => 'Potwierdzić rezerwację tej usługi?';

  @override
  String get addressRequired => 'Proszę podać adres dostawy';

  @override
  String get orderCancelled => 'Zamówienie anulowane';

  @override
  String get rateDriver => 'Oceń sterownik';

  @override
  String get deliveryDriver => 'Kierowca dostawy';

  @override
  String get serviceProvider => 'Sprzedawca';

  @override
  String get lowPriority => 'Niski';

  @override
  String get mediumPriority => 'Średni';

  @override
  String get highPriority => 'Wysoki';

  @override
  String get promotion => 'Promocja';

  @override
  String get draft => 'Projekt';

  @override
  String get searchHintRestaurants => 'Szukaj restauracji lub posiłków...';

  @override
  String get searchHintMarket =>
      'Przeszukać artykuły spożywcze lub produkty...';

  @override
  String get searchHintServices => 'Usługi wyszukiwania lub naprawy...';

  @override
  String get searchHintDelivery => 'Szukaj żywności lub szybkiej dostawy...';

  @override
  String get orderNowFast => 'Natychmiastowy odbiór Dostawa gdziekolwiek';

  @override
  String get adminBannersTitle => 'Banery reklamowe';

  @override
  String get createBanner => 'Utwórz reklamę bannera';

  @override
  String get targetScope => 'Widownia docelowa';

  @override
  String get allEgypt => 'Cały Egipt';

  @override
  String get specificGovernorate => 'Specyficzny gubernator';

  @override
  String get bannerTitleAr => 'Tytuł (arabski)';

  @override
  String get bannerTitleEn => 'Tytuł (angielski)';

  @override
  String get bannerSubtitleAr => 'Podtytuł (arabski)';

  @override
  String get bannerSubtitleEn => 'Podtytuł (angielski)';

  @override
  String get selectBannerImage => 'Wybierz obrazek bannera';

  @override
  String get submitForApproval => 'Przedstawienie do homologacji';

  @override
  String get publishNow => 'Publikuj teraz';

  @override
  String get pauseBanner => 'Pauza';

  @override
  String get resumeBanner => 'Wznowienie @ info: tooltip';

  @override
  String get bannerSubmitted =>
      'Banner przedstawiony do zatwierdzenia przez admin';

  @override
  String get bannerPublished => 'Banner opublikowany pomyślnie';

  @override
  String get scheduleBanner => 'Harmonogram (opcjonalnie)';

  @override
  String get editBanner => 'Edytuj baner';

  @override
  String get deleteBanner => 'Usuń baner';

  @override
  String get bannerUpdated => 'Banner zaktualizowany pomyślnie';

  @override
  String get bannerDeleted => 'Banner usunięty pomyślnie';

  @override
  String get manageRegions => 'Regiony sąsiadujące granice';

  @override
  String get addSubRegion => 'Dodaj miasto / wieś / miejscowość';

  @override
  String get regionCoordinates => 'Współrzędne lokalizacji';

  @override
  String get boundaryRadiusKm => 'Promień graniczny (km)';

  @override
  String get pickFromMap => 'Wybierz na mapie';

  @override
  String get topUpRequestSubmitted =>
      'Złożono prośbę do góry. Twój portfel zostanie zapisany po przeglądzie.';

  @override
  String get adjustWallet => 'Dostosuj portfel';

  @override
  String adjustWalletSuccess(String balance) {
    return 'Portfel zaktualizowany. Nowe saldo: $balance';
  }

  @override
  String adjustWalletFailed(String code) {
    return 'Upadła regulacja portfela: $code';
  }

  @override
  String get noteRequired => 'Do korekty wymagana jest nota';

  @override
  String get signedAmountHint => 'Użyj kwoty ujemnej, aby obciążyć (np. -750)';

  @override
  String get reviewDriverDocuments => 'Przegląd dokumentów kierowcy';

  @override
  String get driverDocumentsReviewedIdOnly =>
      'Przejrzałem krajowy dowód tożsamości.';

  @override
  String get driverDocumentsReviewedAll =>
      'Przejrzałem krajowy dowód tożsamości, prawo jazdy i rejestrację pojazdu.';

  @override
  String get driverRequiredDocuments =>
      'Wyślij swój krajowy identyfikator przed przedłożeniem. Prawo jazdy i rejestracja pojazdów są opcjonalne.';

  @override
  String get driverActiveVehicleRequired =>
      'Przed złożeniem wniosku należy dodać aktywny pojazd.';

  @override
  String get identityDocumentSubtitle => 'Krajowy dowód tożsamości';

  @override
  String get documentRequiredLabel => 'Wymagane';

  @override
  String get documentOptionalLabel => 'Opcjonalnie';

  @override
  String get documentOptionalHint => 'Nie wymaga aktywacji Twojego konta';

  @override
  String get documentRequiredHint => 'Wymagane do aktywowania konta';

  @override
  String get documentUploadedShort => 'Wysłany';

  @override
  String get documentNotUploadedLabel => 'Nie przesłano';

  @override
  String get documentsCompleteTitle => 'Gotowy do aktywacji';

  @override
  String get onboardingMissingRequiredDocument =>
      'Nadal brakuje wymaganego dokumentu. Wyślij to dalej.';

  @override
  String get onboardingDocumentsRuleUnconfirmed =>
      'Nie mogliśmy potwierdzić, które dokumenty są wymagane. Potwierdzimy, kiedy pan to złoży.';

  @override
  String get nationalIdRejectedSentence =>
      'Twój krajowy identyfikator został odrzucony. Załaduj nowe zdjęcie, a powtórzymy je ponownie.';

  @override
  String get documentsCompleteBody =>
      'Twój krajowy identyfikator jest wymagany. Prawo jazdy i rejestracja pojazdów są opcjonalne, podobnie jak każdy inny dokument na tym scenariuszu.';

  @override
  String get nationalIdUploadedShort =>
      'Krajowy numer identyfikacyjny został zaktualizowany.';

  @override
  String get onboardingDocumentsLead =>
      'Twój krajowy identyfikator jest jedynym wymaganym dokumentem.';

  @override
  String get onboardingDocumentsLeadAll =>
      'Państwa krajowy dowód tożsamości, prawo jazdy i rejestracja pojazdów są wymagane.';

  @override
  String get onboardingNoOtherDocuments =>
      'Żaden inny dokument nie zostanie poproszony o';

  @override
  String get driverDocumentsMissingForReview =>
      'Ten kurier nie ma wymaganego dokumentu.';

  @override
  String get pickupHandoffCode => 'Kod odbioru';

  @override
  String get recipientHandoffCode => 'Kod odbiorcy przekazania';

  @override
  String get pickupHandoffHint =>
      'Podaj ten kod kierowcy tylko wtedy, gdy przekażesz mu informacje.';

  @override
  String get recipientHandoffHint =>
      'Podaj ten kod kierowcy dopiero po otrzymaniu informacji. Dla innego recydywisty, podziel się nim z nimi, a nie z kierowcą.';

  @override
  String get showHandoffCode => 'Pokaż kod przekazania';

  @override
  String get askRecipientHandoff =>
      'Poproś odbiorcę o ich kod po przekazaniu informacji.';

  @override
  String get askPickupHandoff =>
      'Poproś kupca lub nadawcę o ich kod podczas zbierania danych.';

  @override
  String get adminUsersPageSubtitle =>
      'Każde konto zarejestrowane na platformie';

  @override
  String get adminUsersSearchHint => 'Szukaj po nazwie, e-mailu lub telefonie…';

  @override
  String get adminUsersListForbidden =>
      'Nie masz pozwolenia na listę użytkowników.';

  @override
  String get adminUsersInvalidRole => 'Nieznany filter ról.';

  @override
  String get joinedDate => 'Połączone';

  @override
  String get posCashier => 'Kasa (POS)';

  @override
  String get posCompleteSale => 'Całkowita sprzedaż';

  @override
  String get posSaleComplete => 'Sprzedaż zakończona';

  @override
  String get posSaleTotal => 'Całkowita opłata';

  @override
  String get posCustomerNameOptional => 'Nazwa klienta (opcjonalnie)';

  @override
  String get posTapToAdd => 'Dotknij produktu, aby go dodać';

  @override
  String get posVodafoneCash => 'Vodafone Cash';

  @override
  String get posSaleFailed => 'Sprzedaż nie powiodła się';

  @override
  String get posNoProducts => 'Brak produktów nadających się do sprzedaży';

  @override
  String get each => 'każdy';

  @override
  String get mapUnavailableOnWeb =>
      'Podgląd mapy jest niedostępny w przeglądarce. Szukaj powyżej swojego adresu lub użyj Detect My Location.';

  @override
  String get mapUnavailableOnWebRide =>
      'Podgląd mapy nie jest dostępny w przeglądarce. Użyj przycisków nawigacyjnych.';

  @override
  String get webMapSearchHint =>
      'Szukaj swojego adresu lub dotknij Wykryj moją lokalizację';

  @override
  String get locationConfirmFailed =>
      'Nie można potwierdzić lokalizacji. Sprawdź połączenie i spróbuj ponownie.';

  @override
  String get earningsEmptyTitle => 'Brak zarobków jeszcze';

  @override
  String get earningsEmptyBody =>
      'Idź online i zaakceptować swoją pierwszą dostawę, aby rozpocząć zarabianie. Twój bilans, bonusy i wypłaty tu się pojawią.';

  @override
  String checkoutOutOfStock(String product) {
    return '$product nie ma zapasów';
  }

  @override
  String checkoutProductUnavailable(String product) {
    return '$product nie jest już dostępny';
  }

  @override
  String get checkoutMerchantUnavailable => 'Ten sklep jest teraz niedostępny.';

  @override
  String get checkoutEmptyCartError => 'Twój koszyk jest pusty';

  @override
  String checkoutBelowMinOrder(String amount) {
    return 'Ten sklep wymaga minimalnego zamówienia $amount';
  }

  @override
  String get checkoutCouponInvalid =>
      'Ten kupon nie może być wykorzystany do tego zamówienia';

  @override
  String get checkoutWalletNotAvailable =>
      'Płatność za portfel nie jest jeszcze dostępna. Proszę zapłacić gotówką za dostarczenie.';

  @override
  String get checkoutCardNotAvailable =>
      'Płatność kartą nie jest dostępna. Proszę zapłacić gotówką za dostarczenie.';

  @override
  String get checkoutMissingDeliveryLocation =>
      'Proszę wybrać miejsce dostawy na mapie';

  @override
  String get checkoutDeliveryOutOfZone =>
      'Ten sklep nie dostarcza tego adresatowi. Proszę wybrać bliższy adres dostawy';

  @override
  String get checkoutAccountSuspended =>
      'Twoje konto nie może teraz składać zamówień.';

  @override
  String get checkoutRecipientPhoneRequired =>
      'Dodaj numer telefonu, który kurier może zadzwonić, a potem spróbuj jeszcze raz.';

  @override
  String get checkoutRecipientNameRequired =>
      'Dodaj nazwę osoby otrzymującej zamówienie, a następnie spróbuj ponownie';

  @override
  String get checkoutItemOutOfStock => 'Pozycja ta jest niedostępna';

  @override
  String checkoutRequiredModifier(Object group) {
    return 'Proszę wybrać opcję dla: $group';
  }

  @override
  String checkoutModifierMaxExceeded(Object group) {
    return 'Zbyt wiele opcji wybrano dla: $group';
  }

  @override
  String get checkoutCommissionRateMissing =>
      'Stopa prowizji dla tego zlecenia nie jest jeszcze ustalona, więc nie można jej ukończyć. Proszę spróbować później.';

  @override
  String get checkoutIdempotencyMismatch =>
      'Twoje zamówienie zmieniło się w czasie, gdy je składano. Proszę przejrzeć swój koszyk i spróbować ponownie.';

  @override
  String acceptRideWithFare(Object fare) {
    return 'Akceptuj jazdę · $fare';
  }

  @override
  String get decline => 'Zmniejsz';

  @override
  String get offerTimedOut =>
      'Prośba o wyłączenie czasu. Będzie oferowany innemu kierowcy.';

  @override
  String get wentOfflineLocation =>
      'Aktualizacje lokalizacji ustały, więc zostałaś odsunięta. Uruchom ponownie, kiedy wrócisz.';

  @override
  String get deliveryCompletedSuccess => 'Dostawa zakończona.';

  @override
  String deliveryCompletedEarnings(Object amount) {
    return 'Dostawa zakończona. Zarobiłeś $amount.';
  }

  @override
  String get pickupLabel => 'Odbieranie';

  @override
  String get dropoffLabel => 'Dostawa pod adres';

  @override
  String get secondsUnit => 's';

  @override
  String get offerAddressAfterAccept => 'Adres wyświetlony po zaakceptowaniu';

  @override
  String kmAway(Object km) {
    return '$km km od hotelu';
  }

  @override
  String minutesAway(Object minutes) {
    return '$minutes min';
  }

  @override
  String sinceMinutesAgo(Object minutes) {
    return '$minutes min temu';
  }

  @override
  String sinceHoursAgo(Object hours) {
    return '$hours godz. temu';
  }

  @override
  String get posCharge => 'Ładowanie';

  @override
  String get authBrandingMerchant => 'Prowadź sklep z jednego miejsca';

  @override
  String get authBrandingDriver =>
      'Pracuj nad swoim czasem, zarabiaj codziennie';

  @override
  String get authBrandingAdmin => 'Delwaqty panel sterujący';

  @override
  String stepXOfY(Object current, Object total) {
    return 'Krok $current z $total';
  }

  @override
  String get errorRetryCta => 'Spróbuj jeszcze raz';

  @override
  String get noDriversYetAutoRetry =>
      'Nie ma jeszcze wolnych kierowców. Ciągle próbujemy automatycznie, podłącz centralę, żeby spróbować ponownie.';

  @override
  String get posModifierRequired => 'Wymagane';

  @override
  String get posModifierConfirm => 'Dodaj do koszyka';

  @override
  String get posErrModifierRequired =>
      'Brak wymaganej opcji dla jednego z elementów';

  @override
  String get posErrModifierMax =>
      'Zbyt wiele opcji wybranych dla jednego z elementów';

  @override
  String get posErrModifierInvalid =>
      'Jedna z wybranych opcji nie jest poprawna';

  @override
  String get posErrStock => 'Za mało zapasów na jeden z elementów';

  @override
  String get posErrRecordsIncomplete =>
      'Zapisy partii dla tego produktu nie pasują do jego zapasów. Policz produkt i ustal ilość, aby móc go sprzedać.';

  @override
  String get posErrUnavailable => 'Jedna z pozycji jest już niedostępna';

  @override
  String get posErrInvalidQty => 'Nieprawidłowa ilość dla jednej z pozycji';

  @override
  String get posErrMerchantSuspended =>
      'Ten sklep jest zawieszony. Sprzedaż jest wstrzymana. Skontaktuj się ze wsparciem.';

  @override
  String get posErrMerchantAccountSuspended =>
      'Konto właściciela sklepu jest zawieszone, sprzedaż jest wstrzymana. Skontaktuj się ze wsparciem.';

  @override
  String get posErrLicenseRequired =>
      'Abonament kasjerski zaginął lub wygasł, aby utrzymać go w sprzedaży.';

  @override
  String get posCashReceived => 'Kwota otrzymana (gotówka)';

  @override
  String get posChangeDue => 'Zmień termin';

  @override
  String get posTenderedShort => 'Otrzymana kwota jest niższa niż suma';

  @override
  String get posErrTenderedShort =>
      'Otrzymana kwota jest niższa od całkowitej sprzedaży';

  @override
  String get posTransferRef => 'Numer referencyjny transferu';

  @override
  String get posErrTransferRef =>
      'Wprowadź referencję przelewu (od 6 do 64 znaków), aby można było dopasować przelew';

  @override
  String get posScanBarcode => 'Skanuj kod kreskowy';

  @override
  String get posSearchHint => 'Wyszukaj nazwę lub kod kreskowy';

  @override
  String get posScanAdded => 'Dodano do koszyka';

  @override
  String get posQuickAddTitle => 'Nowy produkt dla tego kodu kreskowego';

  @override
  String get posQuickAddCreate => 'Utwórz edytor';

  @override
  String get barcodeFieldLabel => 'Kod kreskowy';

  @override
  String get barcodeFieldHint => 'Identyfikator produktu';

  @override
  String get barcodeUniqueHint => 'Jeden kod kreskowy na produkt w tym sklepie';

  @override
  String get merchantPriceHelper =>
      'To jest cena, którą klient płaci. Prowizja platformy jest odliczany od niej po wydaniu zamówienia, więc otrzymasz cenę minus zlecenie.';

  @override
  String merchantPriceHelperLive(String rate, String net) {
    return 'To jest cena, którą płaci klient. Prowizja wynosi $rate%, odliczana po dostawie: za cenę 100 otrzymasz $net.';
  }

  @override
  String get merchantOrderGoods => 'Towary';

  @override
  String merchantOrderCommission(String rate) {
    return 'Prowizja ($rate%)';
  }

  @override
  String get merchantOrderNet => 'Otrzymujesz';

  @override
  String get merchantDeliveryFeeHelper =>
      'Opłata za dostawę jest dodawana do rachunku klienta.';

  @override
  String get deliveryFeeFixedPlatformHelper =>
      'Opłata za dostawę jest wyceniana przez platformę dla tego magazynu. Zmień go w ustawieniach cen dostaw.';

  @override
  String get adminPricingModeTitle => 'Tryb opłat za dostawę';

  @override
  String adminPricingModeCurrent(String mode) {
    return 'Aktualny model: $mode';
  }

  @override
  String get adminPricingModeManual => 'Podręcznik';

  @override
  String get adminPricingModeAuto => 'Automatyczny (odległość drogowa)';

  @override
  String get adminPricingModeManualHint =>
      'Opłata pochodzi od zasad, lub opłaty domyślnej, gdy brak zasad match.';

  @override
  String get adminPricingModeAutoHint =>
      'Opłata obliczana jest z odległości drogi z automatyczną stawką.';

  @override
  String get adminPricingDefaultPrice => 'Domyślna opłata za dostawę (EGP)';

  @override
  String get adminPricingConfirmModeTitle => 'Zmienić sposób opłat za dostawę?';

  @override
  String get adminPricingConfirmModeManual =>
      'Nowe zamówienia będą korzystać z manualnych zasad i domyślny fee.';

  @override
  String get adminPricingConfirmModeAuto =>
      'Nowe zamówienia zostaną wycenione z odległości drogowej.';

  @override
  String get adminPricingActiveSection => 'Aktywny teraz';

  @override
  String get adminPricingRulesTitle => 'Ręczne zasady ustalania cen';

  @override
  String get adminPricingPrecedence =>
      'Priority: specific shop preparement village presentative citycontinental center presentative governorate presentative fee. Minimalna opłata wynosi zawsze 15 EGP.';

  @override
  String get adminPricingScopeShop => 'Specyficzny sklep';

  @override
  String get adminPricingScopeRegion => 'Region';

  @override
  String get adminPricingSearchShopHint => 'Wyszukiwarki według nazwy';

  @override
  String get adminPricingSearchRegionHint =>
      'Regiony wyszukiwania według nazwy';

  @override
  String get adminPricingSearchEmpty => 'Brak wyników';

  @override
  String get adminPricingRuleAmount => 'Opłata za dostawę (EGP)';

  @override
  String get adminPricingAddRule => 'Dodaj regułę';

  @override
  String get adminPricingNoRules =>
      'Nie ma jeszcze manualnych zasad. Opłata domyślna ma zastosowanie do każdego zamawiającego.';

  @override
  String get adminPricingRuleInactive => 'Nieaktywne';

  @override
  String adminPricingAmountEgp(String amount) {
    return '$amount EGP';
  }

  @override
  String get adminPricingDeleteRuleTitle => 'Skreślić ten regulamin?';

  @override
  String adminPricingDeleteRuleBody(String name) {
    return 'Zamówienia $name powróci do następnej zasady w priority, lub domyślny fee.';
  }

  @override
  String get adminPricingRuleSaved => 'Zasada zachowana';

  @override
  String get adminPricingRuleDeleted => 'Artykuł skreślony';

  @override
  String get adminPricingSelectTarget => 'Wybierz najpierw sklep lub region';

  @override
  String get adminPricingAmountInvalid => 'Wpisz opłatę od 15 do 500 EGP';

  @override
  String get adminPricingAutoTitle => 'Cena automatyczna';

  @override
  String get adminPricingAutoFormula =>
      'Opłata = max(15, opłata podstawowa + stawka za km x odległość drogowa w km)';

  @override
  String get adminPricingExampleDistance => 'Przykładowa odległość (km)';

  @override
  String adminPricingPreviewFare(String km, String fare) {
    return 'Karma dla $km km: $fare EGP';
  }

  @override
  String get adminPricingAutoInvalid =>
      'Wprowadź poprawną liczbę. Opłata podstawowa do 500, za kilometr do 50.';

  @override
  String deliveryFeeFrom(String amount) {
    return 'Od $amount';
  }

  @override
  String get deliveryFeeCalculating => 'Obliczanie wartości dostawy';

  @override
  String get deliveryFeeUnavailable => 'Nie można obliczyć opłaty za dostawę';

  @override
  String get deliveryFeePickLocation =>
      'Wybierz lokalizację dostawy, aby zobaczyć opłatę';

  @override
  String get deliveryFeeUpdatedReviewTotal =>
      'Zmieniła się opłata za dostawę. Proszę przejrzeć nową całość, a następnie umieścić zamówienie.';

  @override
  String get merchantMinOrderHelper =>
      'Najniższa wartość zamówienia akceptowana przez sklep.';

  @override
  String get merchantDeliveryTimeHelper =>
      'Oczekiwany czas dostawy w minutach, pokazany klientowi.';

  @override
  String get merchantDeliveryPolicyNote =>
      'Wartości te są określone przez Delwaqty team. color Skontaktuj się z obsługą, aby je zmienić.';

  @override
  String get barcodeScanToFill => 'Przeskanuj do wypełnienia';

  @override
  String get barcodeDuplicateError =>
      'Inny produkt w tym sklepie już używa tego kodu kreskowego';

  @override
  String get scannerTitle => 'Skanuj kod kreskowy';

  @override
  String get scannerTorch => 'Latarka';

  @override
  String get scannerEnterManually => 'Wpisz ręcznie kod kreskowy';

  @override
  String get scannerManualHint => 'Numer kodu kreskowego';

  @override
  String get scannerAimHint => 'Wyceluj kamerę w kod kreskowy produktu';

  @override
  String get scannerPermissionNeeded =>
      'Do skanowania kodów barowych potrzebny jest dostęp do kamery. Nadal możesz wpisać kod kreskowy.';

  @override
  String get scannerGrantPermission => 'Zezwalaj na kamerę';

  @override
  String get scannerOpenSettings => 'Otwórz ustawienia';

  @override
  String get productModifierRequiredError =>
      'Proszę najpierw wybrać wymagane opcje';

  @override
  String get modifiersManage => 'Modyfikatory';

  @override
  String get modifierAddGroup => 'Dodaj grupę';

  @override
  String get modifierAddOption => 'Dodaj opcję';

  @override
  String get modifierGroupTitle => 'Grupa modyfikująca';

  @override
  String get modifierOptionTitle => 'Opcja modyfikatora';

  @override
  String get modifierNameEn => 'Imię i nazwisko ( angielski )';

  @override
  String get modifierNameAr => 'Nazwisko i imię AgriArabic';

  @override
  String get modifierPriceAdjustment => 'Korekta cen';

  @override
  String get modifierMaxSelections =>
      'Maksymalna liczba wybranych miejsc 0 = nieograniczona';

  @override
  String get modifierMaxInvalid => 'Wprowadź cały numer, 0 lub więcej';

  @override
  String get modifierEmptyGroups => 'Nie ma jeszcze grup modyfikujących';

  @override
  String get accountSuspendedBody =>
      'Twój dostęp do administratora został zawieszony. Skontaktuj się z właścicielem platformy, jeśli uważasz, że to pomyłka.';

  @override
  String get appInvitationsTitle => 'Zaproszenia do pobierania aplikacji';

  @override
  String get appInvitationsSubtitle =>
      'Twoja zatwierdzona rola ma swój własny zakres. Pobierz go tutaj i zaloguj się z tym samym rachunkiem.';

  @override
  String get appInvitationsEmpty =>
      'Nie ma żadnych aktywnych zaproszeń do aplikacji dla tego konta. Zatwierdzone role pojawiają się tutaj po uruchomieniu.';

  @override
  String get appInvitationsLoadFailed =>
      'Nie można sprawdzić zaproszeń. Spróbuj jeszcze raz.';

  @override
  String get appInvitationUnavailable =>
      'To zaproszenie nie jest już aktywne. Skontaktuj się ze wsparciem, jeśli potrzebujesz pomocy.';

  @override
  String get appInvitationProvider => 'Delwaqty Sprzedawca';

  @override
  String get appInvitationDriver => 'Delwaqty Dostawa';

  @override
  String get appInvitationAdmin => 'Admin Delwaqty';

  @override
  String get appInvitationApproved => 'Zatwierdzone i aktywne';

  @override
  String get appInvitationDownload => 'Pobierz aplikację';

  @override
  String get appInvitationDownloading => 'Bezpieczne pobieranie…';

  @override
  String get appInvitationInstallReady =>
      'Potwierdzone pobranie jest gotowe. Postępuj zgodnie z instrukcją instalacji.';

  @override
  String get appInvitationInstall => 'Instalacja';

  @override
  String get appInvitationOpen => 'Otwórz';

  @override
  String get appInvitationUpdate => 'Aktualizacja';

  @override
  String get appInvitationUpToDate => 'Zainstalowane i aktualne';

  @override
  String get appInvitationDownloadFailed =>
      'Pobieranie nie mogło się rozpocząć. Sprawdź swoje połączenie i instalacja uprawnienia, a następnie retry.';

  @override
  String get appInvitationsFooter =>
      'Pobieranie aplikacji nie przyznaje roli. Dostęp jest zgodny z akceptacją Twojego konta bieżącego. Może być wymagane zezwolenie na instalację systemu Android.';

  @override
  String get adminProviderPricing => 'Cena kupowa';

  @override
  String get adminProviderPricingDesc =>
      'Ustaw stawki godzinowe i stałe dla kupców usług domowych i niedomyślnych kategorii';

  @override
  String get providerPricingTabProviders => 'Sprzedawcy';

  @override
  String get providerPricingTabCategories => 'Domyślne wartości kategorii';

  @override
  String get providerPricingSearchHint =>
      'Wyszukiwanie według nazwy lub miasta';

  @override
  String get providerPricingAllCategories => 'Wszystkie kategorie';

  @override
  String get providerPricingHourly => 'Stawka godzinowa';

  @override
  String get providerPricingFixedMin => 'Cena stała od';

  @override
  String get providerPricingFixedMax => 'Cena stała';

  @override
  String get providerPricingNote => 'Uwaga (opcjonalnie)';

  @override
  String get providerPricingCustom => 'Własny';

  @override
  String get providerPricingCategoryDefault => 'Domyślna kategoria';

  @override
  String get providerPricingPlatformDefault => 'Domyślna platforma';

  @override
  String get providerPricingNoFixed => 'Brak ustalonej ceny';

  @override
  String get providerPricingEditTitle => 'Edytuj ceny';

  @override
  String get providerPricingSaved => 'Aktualizacja cen';

  @override
  String get providerPricingFailed => 'Nie można zaktualizować cen';

  @override
  String get providerPricingEmpty => 'Żadnych kupców w twoim zasięgu.';

  @override
  String get providerPricingReadOnlyHint =>
      'Domyślne wartości kategorii mogą być zmieniane wyłącznie przez właściciela lub administratorów krajowych';

  @override
  String get providerPricingLeaveEmpty => 'Zostaw puste, aby użyć domyślnej';

  @override
  String get providerMyPricing => 'Moje ceny';

  @override
  String get providerMyPricingAdminNote =>
      'Ceny są ustalane przez administrację. Skontaktuj się ze wsparciem, aby poprosić o zmianę.';

  @override
  String get providerMyPricingEmpty => 'Brak profili serwisowych jeszcze';

  @override
  String get closesNextDay => 'Zamknięcia następnego dnia';

  @override
  String get open24Hours => 'Otwórz 24 godziny';

  @override
  String get cashToCollectTitle => 'Gotówka do pobrania';

  @override
  String cashToCollectBody(String amount) {
    return 'Dostarczone. Zbieraj $amount od klienta, następnie potwierdź.';
  }

  @override
  String get collectCashCta => 'Zgromadzone środki pieniężne';

  @override
  String get cashCollectedTitle => 'Zgromadzone środki pieniężne';

  @override
  String cashCollectedBody(String amount) {
    return 'Pobrano $amount. Widnieje to w Twoim rozliczeniu.';
  }

  @override
  String get rateDriverAfterCollection =>
      'Możesz wycenić kierowcę po zebraniu gotówki.';

  @override
  String get cashCollectionStateError =>
      'Nie można wczytać stanu kolekcji. Sprawdź połączenie i retrykę.';

  @override
  String get driverReviewHint => 'Napisz opinię o kurierze (opcjonalnie)';

  @override
  String get providerPricingInvalidInput =>
      'Wprowadź poprawny numer w dozwolonym zakresie';

  @override
  String providerPricingShowingOf(int shown, int total) {
    return 'Pokazywanie $shown z $total';
  }

  @override
  String get providerPricingLoadMore => 'Wczytaj więcej';

  @override
  String get otaTitle => 'Nowa aktualizacja jest dostępna';

  @override
  String get otaIntro => 'Nowe ulepszenia są gotowe do instalacji.';

  @override
  String get otaIntroHint =>
      'Aktualizacja zostanie pobrana i zainstalowana bez ponownego zainstalowania aplikacji.';

  @override
  String get otaDownloading => 'Pobieranie';

  @override
  String get otaReadyTitle => 'Aktualizacja jest gotowa do instalacji';

  @override
  String get otaReadyBody =>
      'Aktualizacja została pobrana. Dotknij Zainstaluj do końca.';

  @override
  String get otaPermissionBody =>
      'Pozwolić Delwaqty aby zainstalować aktualizacje w ekranie ustawień, a następnie wrócić. Instalacja będzie kontynuowana samodzielnie i pobieranie jest Kept.';

  @override
  String get otaDownloadFailed =>
      'Nie można pobrać aktualizacji. Sprawdź połączenie i spróbuj ponownie.';

  @override
  String get otaInstallFailed =>
      'Nie można uruchomić instalacji. Stuknij opcję Zainstaluj, aby spróbować ponownie.';

  @override
  String get otaChecksumFailed =>
      'Ściągnięta aktualizacja nie mogła zostać zweryfikowana. Dotknij Aktualizacja teraz, aby pobrać go ponownie.';

  @override
  String get otaLater => 'Później.';

  @override
  String get otaUpdateNow => 'Aktualizuj teraz';

  @override
  String get otaInstall => 'Instalacja';

  @override
  String get otaRetry => 'Spróbuj jeszcze raz';

  @override
  String get minVersionTitle => 'Proszę zaktualizować aplikację';

  @override
  String get minVersionBody =>
      'Ta wersja jest zbyt stara, by kontynuować pracę. Aktualizuj teraz, aby kontynuować.';

  @override
  String get minVersionNoBuild =>
      'Nowa wersja nie jest jeszcze gotowa. Spróbuj jeszcze raz.';

  @override
  String get whatsappLaunchUnavailable =>
      'WhatsApp nie mógł otworzyć. Skopiuj kod i wyślij go ręcznie.';

  @override
  String get whatsappOtpRateLimited =>
      'Zbyt wiele żądań. Proszę spróbować później.';

  @override
  String get whatsappNotConfigured =>
      'WhatsApp weryfikacja nie jest jeszcze dostępna. Nadal możesz się zapisać z Googleyem.';

  @override
  String get approved => 'Zatwierdzone';

  @override
  String get settled => 'Rozliczone';

  @override
  String get collected => 'Kolekcjonowane';

  @override
  String get outstanding => 'Wybitne';

  @override
  String get underReview => 'W trakcie przeglądu';

  @override
  String get failed => 'Nieudany';

  @override
  String get reconciliation => 'Pojednanie';

  @override
  String get totalCollected => 'Zgromadzone ogółem';

  @override
  String get approvedSettlements => 'Zatwierdzone rozliczenia';

  @override
  String get closingOutstanding => 'Zamknięcie w trybie nadzwyczajnym';

  @override
  String get collectionLedger => 'Kolekcja Ledger';

  @override
  String get noCollections => 'Brak kolekcji';

  @override
  String get noCollectionsYet =>
      'Nie otrzymano jeszcze żadnych dodatków w tym regionie.';

  @override
  String get platformCollectionsAllRegions =>
      'Kwoty pobrane przez platformę (wszystkie regiony)';

  @override
  String get platformSettlementsAllRegions =>
      'Rozliczenia platformy (wszystkie regiony)';

  @override
  String get graceLimitLabel => 'Granica';

  @override
  String get graceUsedLabel => 'Używane';

  @override
  String get graceRemainingLabel => 'Pozostały';

  @override
  String revokeSanctionConfirm(Object role, Object type) {
    return 'Revoke $type zamiast $role?';
  }

  @override
  String get adminRegionScopeTitle => 'Zakres regionu';

  @override
  String get adminRegionSelectUser =>
      'Wybierz użytkownika administratora do zarządzania zakresem';

  @override
  String get adminRegionScopeSubtitle =>
      'Przydziel zakres zasięgu regionowi użytkownikom administracyjnym na każdym poziomie menedżerskim, markazo, district, village.index.indext. Administrator bez zadań jest globalny.';

  @override
  String get adminManagement => 'Zarządzanie administracją';

  @override
  String get customerTourStep1Title => 'Zbadaj wszystko wokół';

  @override
  String get customerTourStep1Body =>
      'Restauracje, rynki, usługi domowe i więcej, wszystkie z głównego ekranu przed Tobą.';

  @override
  String get customerTourStep3Title => 'Śledź swoje zamówienie na żywo';

  @override
  String get customerTourStep3Body =>
      'Postępuj zgodnie z zamówieniem na mapie i uzyskać powiadomienie na każdym kroku, aż dotrze do drzwi.';

  @override
  String get customerTourStep4Title => 'Twój portfel i nagrody';

  @override
  String get customerTourStep4Body =>
      'Miej oko na saldo portfela i zbierać punkty nagród z każdego zamówienia.';

  @override
  String get customerTourStep5Title => 'Menu i powiadomienia';

  @override
  String get customerTourStep5Body =>
      'Z menu bocznego docierasz do swoich zamówień, profilu i skarg, a dzwon utrzymuje Cię na bieżąco.';

  @override
  String get merchantGuideStep1Title => 'Otwórz produkty';

  @override
  String get merchantGuideStep1Body =>
      'Z dashboardu, otwórz ekran produktów, aby zobaczyć i zarządzać wszystkim, co można sprzedać.';

  @override
  String get merchantGuideStep2Title => 'Naciśnij przycisk dodawania';

  @override
  String get merchantGuideStep2Body =>
      'Naciśnij przycisk +, aby rozpocząć dodawanie nowego produktu do katalogu.';

  @override
  String get merchantGuideStep3Title => 'Prawdziwe zdjęcie i jasne imię';

  @override
  String get merchantGuideStep3Body =>
      'Dodaj prawdziwe zdjęcie, wyraźną nazwę i krótki opis, więc klienci kupują szybko.';

  @override
  String get merchantGuideStep4Title => 'Cena i stan zapasów';

  @override
  String get merchantGuideStep4Body =>
      'Ustaw odpowiednią cenę i uaktualnij ilość, aby klienci zawsze mogli zobaczyć, co jest dostępne.';

  @override
  String get merchantGuideStep5Title => 'Zapisz i zacznij sprzedawać';

  @override
  String get merchantGuideStep5Body =>
      'Po zaoszczędzeniu produkt znajduje się w katalogu i klienci widzą go zawsze, gdy jest dostępny - można go edytować lub zatrzymywać w każdej chwili.';

  @override
  String get merchantGuideOpenTooltip => 'Jak dodawać produkty';

  @override
  String get cashierLicenseTitle => 'Licencja kasjerska';

  @override
  String get cashierLicenseStartTrial => 'Rozpocząć 30 @-@ dniowy wolny proces';

  @override
  String get cashierLicenseIssuePaid => 'Wydanie licencji płatnej';

  @override
  String get cashierLicenseYourKey => 'Klucz licencyjny';

  @override
  String get cashierLicenseKeyHint =>
      'Wprowadź ten kod w Delwaqty Kasjer app. Zachowaj to dla siebie.';

  @override
  String get cashierLicenseCopy => 'Kopiuj kod';

  @override
  String get cashierLicenseCopied => 'Kod skopiowany';

  @override
  String get cashierLicenseNone => 'Brak jeszcze licencji';

  @override
  String get cashierLicenseDaysOptional => 'Dni (opcjonalnie)';

  @override
  String get cashierLicenseTrialUsed =>
      'Darmowy proces został już wykorzystany do tego sklepu.';

  @override
  String get cashierLicenseAdminOnly =>
      'Płatne licencje są wydawane wyłącznie przez właściciela platformy.';

  @override
  String get cashierLicenseNotAllowed =>
      'Nie wolno ci wydawać licencji na ten sklep.';

  @override
  String get cashierLicenseIssueFailed =>
      'Nie można wydać licencji. Spróbuj jeszcze raz.';

  @override
  String get cashierLicenseInvalidDays => 'Dni muszą być między 1 a 400.';

  @override
  String get cashierLicenseNeverExpires => 'Nigdy nie wygasa';

  @override
  String cashierLicenseExpiresOn(String date) {
    return 'Wygasa $date';
  }

  @override
  String get cashierLicensePrices => 'Ceny licencji kasjerskiej';

  @override
  String cashierLicensePlanWithPrice(String plan, int price) {
    return '$plan: $price EGP';
  }

  @override
  String cashierLicensePlanPriceSoon(String plan) {
    return '$plan: cena nadchodzi wkrótce';
  }

  @override
  String get cashierLicensePlanTrial => 'Bezpłatny proces';

  @override
  String get cashierLicensePlanMonthly => 'Miesięcznie';

  @override
  String get cashierLicensePlanBimonthly => 'Dwa miesiące';

  @override
  String get cashierLicensePricesUnavailable => 'Nie można było wczytać cen';

  @override
  String get cashierLicensePlanQuarterly => 'Kwartalny';

  @override
  String get cashierLicensePlanSemiannual => 'Sześć miesięcy';

  @override
  String get cashierLicensePlanAnnual => 'Rocznie';

  @override
  String get cashierLicensePlanLifetime => 'Dożywotni';

  @override
  String get cashierLicenseOpen => 'Licencja kasjerska';

  @override
  String get cashierLicenseIssue => 'Wydanie';

  @override
  String get cashierLicenseStatusIssued => 'Wydany, nieaktywowany';

  @override
  String get cashierLicenseStatusActive => 'Aktywne';

  @override
  String get cashierLicenseStatusExpired => 'Wygasłe';

  @override
  String get cashierLicenseStatusSuspended => 'Zawieszone';

  @override
  String get cancelOrderConfirmBody =>
      'Anulować to zamówienie? Jeśli już zapłaciłeś, kwota zostanie zwrócona.';

  @override
  String get cancelOrderLimitNote =>
      'Możesz anulować 2 zamówienia na miesiąc. Trzecie anulowanie w tym samym miesiącu zawiesza konto na kilka dni. Jeśli to się stanie, skontaktuj się z obsługą w aplikacji, aby wyjaśnić powtarzające się odwołania.';

  @override
  String get cancelOrderKeep => 'Zachować porządek';

  @override
  String get cancelOrderDone => 'Zamówienie anulowane';

  @override
  String get cancelOrderOutForDelivery =>
      'Zamówienie jest już na dostawę i nie może być anulowane tutaj.';

  @override
  String get cancelOrderNotAllowed =>
      'Zlecenie to nie może być już anulowane. d';

  @override
  String get cancelOrderFailed =>
      'Nie można anulować zamówienia. Spróbuj jeszcze raz.';

  @override
  String get refundRequestTitle => 'Wniosek o zwrot';

  @override
  String get refundReasonMissingItem => 'Brak elementu';

  @override
  String get refundReasonWrongItem => 'Niewłaściwy element';

  @override
  String get refundReasonQuality => 'Problem jakości';

  @override
  String get refundReasonLate => 'Przybył za późno.';

  @override
  String get refundReasonDamaged => 'Uszkodzony';

  @override
  String get refundReasonOther => 'Inne';

  @override
  String get refundDetailsHint => 'Powiedz nam, co się stało.';

  @override
  String get refundSubmit => 'Wyślij zapytanie';

  @override
  String get refundRequestSent => 'Przesłany wniosek o zwrot';

  @override
  String get refundStatusPending =>
      'Wniosek o zwrot będący przedmiotem przeglądu';

  @override
  String get refundStatusApproved => 'Zwrot dodany do portfela:';

  @override
  String get refundStatusRejected => 'Odrzucony wniosek o zwrot';

  @override
  String get refundErrorAlready =>
      'Wniosek o zwrot już istnieje w odniesieniu do tego zlecenia.';

  @override
  String get refundErrorWindow => '14 @-@ dniowy program zwrotu kosztów minął.';

  @override
  String get refundErrorNotEligible =>
      'Zamówienie to nie kwalifikuje się do zwrotu.';

  @override
  String get refundErrorGeneric =>
      'Nie można wysłać wniosku o zwrot. Spróbuj jeszcze raz.';

  @override
  String get returnRequestTitle => 'Proszę o zwrot';

  @override
  String get returnPolicyWarning =>
      'Gotówka jest zwracana tylko przez zwrot zamówienia. Towary muszą być w dobrym stanie i nie mogą być jedzeniem ani piciem. Ponosisz zarówno koszty dostawy: oryginalnej dostawy i dostawy powrotnej.';

  @override
  String returnCashBackHint(String goods, String delivery) {
    return 'Cena towarów: $goods EGP. Pierwotna dostawa ($delivery EGP) nie podlega zwrotowi; dostawa powrotna jest odliczana od zwrotu.';
  }

  @override
  String get returnFoodNotAllowed => 'Żywności i napojów nie można zwrócić.';

  @override
  String get returnUseReturn =>
      'Zamówienia gotówkowe są zwracane tylko przez zwrot.';

  @override
  String get returnRequestSent => 'Przesłany wniosek o zwrot';

  @override
  String get returnStatusPending =>
      'Wniosek o zwrot będący przedmiotem przeglądu';

  @override
  String get returnStatusApproved => 'Zatwierdzony zwrot środków pieniężnych:';

  @override
  String get returnAwaitingHandover =>
      'Gotówka zostanie ci przekazana, kiedy zwrot zostanie odebrany.';

  @override
  String get returnHanded => 'Gotówka z powrotem.';

  @override
  String get adminReturnKind => 'Zwrot (gotówka)';

  @override
  String get adminRefundKind => 'Zwrot (portfel)';

  @override
  String get adminReturnCondition => 'Towary są w dobrym stanie';

  @override
  String get adminReturnConditionRequired =>
      'Potwierdź, że towary są w dobrym stanie pierwszy';

  @override
  String get adminReturnFeeHint => 'Opłata za dostawę zwrotną (EGP)';

  @override
  String get adminReturnFeeRequired => 'Wpisz opłatę za zwrot';

  @override
  String get adminReturnApproveBody =>
      'Zwrot gotówki do klienta towarów obciążających minus zwrot dostawy:';

  @override
  String get adminReturnConfirmHanded => 'Potwierdź, że gotówką';

  @override
  String get adminReturnHanded =>
      'Przekazywanie środków pieniężnych zarejestrowane';

  @override
  String get adminRefundRequests => 'Wnioski o zwrot';

  @override
  String get adminRefundNone => 'Brak oczekujących wniosków o zwrot';

  @override
  String get adminRefundApproveBody => 'Kredyt tej kwoty do klientów wallets:';

  @override
  String get adminRefundRejectHint => 'Powód pokazany klientowi';

  @override
  String get adminRefundNoteRequired => 'Powód jest wymagany, aby odrzucić';

  @override
  String get adminRefundApproved => 'Zatwierdzona i zaksięgowana refundacja';

  @override
  String get adminRefundRejected => 'Odrzucony wniosek o zwrot';

  @override
  String get merchantPayouts => 'Wypłaty i księgi rachunkowe';

  @override
  String get payoutRequest => 'Żądanie wypłaty';

  @override
  String get payoutRequested => 'Przesłany wniosek o wypłatę';

  @override
  String get payoutRequestsTitle => 'Wnioski o wypłatę';

  @override
  String get payoutLedgerTitle => 'Ledger Przewodniczący';

  @override
  String get payoutLedgerEmpty => 'Brak wpisów do rejestru';

  @override
  String get payoutStatusApproved => 'Zatwierdzone';

  @override
  String get payoutErrorBalance => 'Kwota jest większa niż dostępny bilans.';

  @override
  String get payoutErrorPending => 'Masz już oczekującą wypłatę.';

  @override
  String get payoutErrorAmount =>
      'Wprowadź poprawną kwotę do 2 decymalsconstellation.';

  @override
  String get payoutErrorGeneric =>
      'Nie udało się zakończyć wypłaty. Spróbuj jeszcze raz.';

  @override
  String get payoutErrorForbidden => 'Nie masz na to pozwolenia.';

  @override
  String get adminPayoutRequests => 'Wnioski o wypłatę';

  @override
  String get adminPayoutNone => 'Brak oczekujących wniosków o wypłatę';

  @override
  String get adminPayoutApproveBody =>
      'Zatwierdzenie i obciążenie rejestru handlowego przez:';

  @override
  String get adminPayoutApproved => 'Zatwierdzona wypłata';

  @override
  String get adminPayoutRejected => 'Wypłata odrzucona';

  @override
  String get payoutErrorMerchantUnsupported =>
      'Wypłaty nie są jeszcze obsługiwane dla kont z więcej niż jednym zakupem, lub bez sklepu.';

  @override
  String get adminPayoutManualNote =>
      'Zatwierdzenie jedynie zapisuje obciążenie w księdze sprzedawcy. Rzeczywisty przelew (InstaPay, Vodafone Cash lub gotówka) jest wykonywany ręcznie przez personel.';

  @override
  String get adminWithdrawalApproveBody =>
      'Zatwierdź to razem z Drawallem. Kwota ta była już przechowywana z bilansu kierowcy, gdy wniosek został stworzony.';

  @override
  String get adminWithdrawalApproved => 'Zatwierdzone wycofanie';

  @override
  String get adminWithdrawalRejected =>
      'Wycofanie odrzucono, a kwota zatrzymana została zwrócona kierowcy.';

  @override
  String get adminWithdrawalMarkedPaid => 'Wycofanie oznaczone jako zapłacone';

  @override
  String get adminWithdrawalMarkPaid => 'Znak zapłacony';

  @override
  String get adminWithdrawalMarkPaidBody =>
      'Zapisać, że przelew bankowy na to wycofanie był sent?';

  @override
  String get adminWithdrawalManualNote =>
      'Zatwierdzanie tylko upoważnia przekazującego. Kwota była już przechowywana z salda driverhes na żądanie; oznaczanie zapłacone tylko rekordy, że przelew bankowy był sent.';

  @override
  String get adminWithdrawalRejectHint => 'Powód pokazany kierowcy';

  @override
  String get adminWithdrawalNone => 'Brak wniosków o wycofanie';

  @override
  String get adminPayoutReverse => 'Wypłata zwrotna';

  @override
  String get adminPayoutReverseHint => 'Uzasadnienie przedstawione kupcowi';

  @override
  String get adminPayoutReversed => 'Wypłata odwrócona';

  @override
  String get adminPayoutMarkedPaid => 'Wypłata oznaczona jako wypłacona';

  @override
  String get adminPayoutMarkPaid => 'Znak zapłacony';

  @override
  String get adminPayoutMarkPaidBody =>
      'Zapisujesz, że przelew bankowy za tę wypłatę był stracony?';

  @override
  String get payoutStatusReversed => 'Odwrócone';

  @override
  String get cartConflictTitle => 'Pozycje z innego sklepu';

  @override
  String cartConflictMessage(String merchantName) {
    return 'Twój koszyk ma pozycje z $merchantName. Dodanie tego elementu oczyści je i uruchomi nowy koszyk z tego magazynu.';
  }

  @override
  String get cartConflictStartNew => 'Uruchom nowy koszyk';

  @override
  String get cartConflictMultiTitle => 'Dodać z innego magazynu?';

  @override
  String cartConflictMultiMessage(String merchantName) {
    return 'Twój koszyk ma pozycje z $merchantName. Można również dodać z tego sklepu - tylko 5 EGP dodatkowa dostawa dla dodatkowego magazynu.';
  }

  @override
  String get cartConflictMultiAdd => 'Dodaj z innego sklepu (+5 EGP)';

  @override
  String get cartMultiStoreFeeNote =>
      '5 EGP dostawy dla każdego dodatkowego sklepu';

  @override
  String get cartOtherStoresLabel => 'Twój koszyk ma pozycje z innych sklepów';

  @override
  String checkoutOrdersPartialFailure(int count) {
    return 'Zamówienia z $count sklepów przeszły, ale reszta napotkała problem. Złożone znajdziesz w Moich zamówieniach.';
  }

  @override
  String get checkoutOrdersAlreadyPlaced =>
      'Te zamówienia zostały już złożone. Znajdziesz je w Moich zamówieniach.';

  @override
  String get fulfillmentTypeLabel => 'Typ wypełnienia';

  @override
  String get fulfillmentTypeDelivery => 'Dostawa';

  @override
  String get fulfillmentTypeShipping => 'Wysyłka';

  @override
  String get fulfillmentTypeHelper =>
      'Sklepy, które okręty do rządzenia nigdy nie dzielą wózka z innymi sklepami.';

  @override
  String get appSection => 'Aplikacja';

  @override
  String get chooseAppLanguage => 'Wybierz język aplikacji';

  @override
  String get languageChangeAnytime =>
      'W każdej chwili można zmienić język aplikacji.';

  @override
  String get contactUs => 'Skontaktuj się z nami';

  @override
  String get adminDeliveryPricing => 'Ceny dostaw';

  @override
  String get adminDeliveryPricingNote =>
      'Zmiany dotyczą jedynie nowych wniosków o dostawy. Rides już wymagane zachować ich cenę.';

  @override
  String get adminPricingBaseFee => 'Opłata podstawowa';

  @override
  String get adminPricingPerKm => 'Na km';

  @override
  String get adminPricingPerKg => 'Na kg';

  @override
  String get adminPricingMinFee => 'Opłata minimalna';

  @override
  String get adminPricingPriorityX => 'Mnożnik priorytetowy';

  @override
  String get adminPricingExpressX => 'Mnożnik ekspresowy';

  @override
  String get adminPricingActive => 'Aktywne';

  @override
  String get adminPricingInvalid =>
      'Wprowadź poprawną liczbę. Opłaty: podstawa i minimum do 500, na km i na kg do 50. Mnożniki od 1 do 3';

  @override
  String get adminPricingNotSaved =>
      'Nie uratowałem. Nie masz pozwolenia na zmianę ceny dostawy.';

  @override
  String get adminPricingDisableWarning =>
      'Wyłączanie bloków nowych żądań tego typu usługi aż do ponownego włączenia.';

  @override
  String adminPricingConfirmSample(String fare) {
    return 'Cena próbna dla 5 km, 1 kg, standard: $fare';
  }

  @override
  String get adminPricingConfirmOff =>
      'Ta usługa zostanie wyłączona. Nowe wnioski zostaną zablokowane.';

  @override
  String get permShopTypesManage => 'Zarządzanie typami sklepów';

  @override
  String get adminPricingSaved => 'Zaoszczędzone ceny';

  @override
  String get adminPricingReadOnly =>
      'Tylko administratorzy na poziomie krajowym i właściciel mogą edytować ceny. Możesz je zobaczyć tutaj.';

  @override
  String adminPricingConfirmTitle(String service) {
    return 'Zapisz ceny dla $service?';
  }

  @override
  String get adminPricingConfirmNewOnly => 'Dotyczy tylko nowych wniosków.';

  @override
  String get loginSecurityTitle => 'Logowanie i bezpieczeństwo';

  @override
  String get showSavedPassword => 'Pokaż moje zapisane hasło';

  @override
  String get savedPasswordTitle => 'Zapisane hasło';

  @override
  String get noSavedPassword =>
      'Nie zapisuje się żadnego hasła na tym urządzeniu. Włącz logowanie odcisków palców, aby zapisać je tutaj.';

  @override
  String get deviceLockReason =>
      'Potwierdź, że to ty z odciskiem palca lub blokadą telefonu';

  @override
  String get deviceLockFailed =>
      'Nie mogę potwierdzić twojej tożsamości. Nic się nie zmieniło.';

  @override
  String get setLoginPassword => 'Ustaw lub zmień hasło logowania';

  @override
  String get setLoginPasswordHint =>
      'Użyj tego hasła za pomocą poczty e @-@ mail lub nazwy użytkownika, aby się zalogować.';

  @override
  String get loginPasswordSaved => 'Hasło ocalone. Możesz się teraz zapisać.';

  @override
  String get changeEmail => 'Zmień e @-@ mail';

  @override
  String get changeEmailHint =>
      'Wysyłamy link potwierdzający do nowych adresatów. Twój e @-@ mail zmienia się dopiero po jego otwarciu.';

  @override
  String get newEmailLabel => 'Nowy e @-@ mail';

  @override
  String get emailChangeSent =>
      'Sprawdź swój nowy e @-@ mail i otwórz link, aby potwierdzić zmianę.';

  @override
  String get adminWorkRequests => 'Wnioski o pracę';

  @override
  String get workRequestsEmpty => 'Brak wniosków o pracę w toku';

  @override
  String get workRequestsEmptyApproved => 'Brak zatwierdzonych wniosków';

  @override
  String get workRequestsEmptyRejected => 'Brak odrzuconych wniosków';

  @override
  String get workRequestsEmptyAll => 'Brak wniosków';

  @override
  String get workRequestsOwnerOnly =>
      'Tylko właściciel może dokonać przeglądu wniosków o pracę';

  @override
  String get workRequestDetails => 'Szczegóły dotyczące zastosowania';

  @override
  String get workRequestViewDetails => 'Zobacz szczegóły';

  @override
  String get workRequestSubmittedAt => 'Zgłoszone';

  @override
  String get workRequestsTitleShort => 'Wnioski';

  @override
  String get workRequestFilterType => 'Rodzaj';

  @override
  String get workRequestRejectTitle => 'Odrzuć aplikację';

  @override
  String get workRequestReasonRequired => 'Wymagana przyczyna odrzucenia';

  @override
  String get workRequestNoDocuments => 'Brak załączonych dokumentów';

  @override
  String get workRequestTypeAreaAdmin => 'Administrator obszaru';

  @override
  String get workRequestFieldFullName => 'Pełna nazwa';

  @override
  String get workRequestFieldService => 'Usługa';

  @override
  String get workRequestFieldWhy => 'Dlaczego chce z nami pracować';

  @override
  String get workRequestDocuments => 'Dokumenty';

  @override
  String get adminUrgentInbox => 'Potrzebuje teraz uwagi.';

  @override
  String get workRequestTypeMerchant => 'Sprzedawca';

  @override
  String get workRequestTypeProvider => 'Sprzedawca (usługi)';

  @override
  String get workRequestTypeDriver => 'Kurier dostawy';

  @override
  String get workRequestIdCard => 'Krajowe zdjęcie identyfikacyjne';

  @override
  String get workRequestViewIdCard => 'Zobacz krajowe zdjęcie ID';

  @override
  String get workRequestNoIdCard =>
      'Brak zdjęcia dokumentu (nie jest wymagane od sprzedawców)';

  @override
  String get workRequestOptionalDocs => 'Przesłane dokumenty fakultatywne';

  @override
  String get workRequestDrivingLicense => 'Prawo jazdy';

  @override
  String get workRequestTradeLicense => 'Licencja handlowa';

  @override
  String get workRequestCommercialRegister => 'Rejestr handlowy';

  @override
  String get workRequestConfirmApprove =>
      'Zatwierdzić ten wniosek? Członek staje się tym typem konta i jest proszony o pobranie pasującej aplikacji.';

  @override
  String get authOr => 'lub';

  @override
  String get authContinueWithGoogle => 'Kontynuuj z Google';

  @override
  String get authContinueWithFacebook => 'Kontynuuj z Facebookiem';

  @override
  String get authLoginIdentifierHint =>
      'Mobile, nazwa użytkownika lub e @-@ mail';

  @override
  String get forgotPasswordIntro =>
      'Nie martw się! Wpisz swój e @-@ mail, a my wyślemy Ci reset linka.';

  @override
  String get forgotPasswordSendLink => 'Wyślij link';

  @override
  String get forgotPasswordSent =>
      'Jeśli ten e @-@ mail jest zarejestrowany u nas, link reset dotrze do Ciebie w ciągu kilku minut. Sprawdź też swój folder spamu.';

  @override
  String get forgotPasswordEmailInvalid =>
      'Wpisz adres e @-@ mail swojego konta.';

  @override
  String get biometricSignInFirst =>
      'Zaloguj się najpierw za pomocą hasła. Po tym, logowanie odcisków palców działa.';

  @override
  String forgotPasswordResendIn(int seconds) {
    return 'Przywróć ${seconds}s';
  }

  @override
  String get authFullNameHint => 'Pełna nazwa';

  @override
  String get authMobileHint => 'Numer telefonu komórkowego';

  @override
  String get authAgreeTo => 'Zgadzam się na';

  @override
  String get authTermsLink => 'Warunki';

  @override
  String get authTermsRequired =>
      'Musisz zaakceptować warunki, aby kontynuować.';

  @override
  String get authHaveAccount => 'Masz już konto?';

  @override
  String get authSessionExpired =>
      'Twoja sesja jest gotowa. Proszę się jeszcze raz podpisać.';

  @override
  String get authInvalidCredentials => 'Złe dane logowania lub hasło.';

  @override
  String get authTooManyAttempts =>
      'Za dużo oskarżeń. Proszę spróbować jeszcze raz.';

  @override
  String get authSignupFailed =>
      'Nie mogliśmy teraz utworzyć twojego konta. Proszę spróbować później.';

  @override
  String get authApplicantHint =>
      'Nowy tutaj? Najpierw utwórz konto klienta, a następnie dotknij „Pracuj z nami” w swoim profilu, aby aplikować.';

  @override
  String get resetPasswordTitle => 'Ustaw nowe hasło';

  @override
  String get resetPasswordIntro => 'Wybierz nowe hasło dla konta.';

  @override
  String get resetPasswordSave => 'Zapisz hasło';

  @override
  String get resetPasswordDone =>
      'Hasło się zmieniło. Zaloguj się nowym hasłem.';

  @override
  String get resetPasswordFailed =>
      'Nie można zmienić hasła. Połączenie mogło zniknąć. Poproś o nową.';

  @override
  String get workSvcMotorcycle => 'Motocykl';

  @override
  String get workSvcTukTuk => 'Tuk- tuk';

  @override
  String get workSvcTricycle => 'Cykl tricykliczny';

  @override
  String get workSvcCar => 'Samochód';

  @override
  String get workSvcRestaurant => 'Restauracja';

  @override
  String get workSvcCafe => 'Kawiarnia';

  @override
  String get workSvcBakery => 'Piekarnia';

  @override
  String get workSvcSweets => 'Słodycze';

  @override
  String get workSvcGrocery => 'Artykuły spożywcze';

  @override
  String get workSvcSupermarket => 'Supermarket';

  @override
  String get workSvcFashion => 'Moda';

  @override
  String get workSvcElectronics => 'Elektronika';

  @override
  String get workSvcGeneral => 'Magazyn ogólny';

  @override
  String get workSvcPlumbing => 'Instalacje instalacyjne';

  @override
  String get workSvcElectrical => 'Elektryczne';

  @override
  String get workSvcCleaning => 'Czyszczenie';

  @override
  String get workSvcHandyman => 'Złota rączka';

  @override
  String get workSvcCarpentry => 'Stolarka';

  @override
  String get workSvcAcMaintenance => 'Konserwacja prądu przemiennego';

  @override
  String get workSvcPainting => 'Malowanie';

  @override
  String get workSvcPestControl => 'Kontrola pestkowa';

  @override
  String get workSvcApplianceRepair => 'Naprawa urządzeń';

  @override
  String get workSvcDoctor => 'Doktorze.';

  @override
  String get workSvcClinic => 'Klinika';

  @override
  String get workSvcHomeServices => 'Usługi domowe';

  @override
  String get workSvcAdvertising => 'Promocja reklam';

  @override
  String get workSvcOther => 'Inne';

  @override
  String get workWithUsTitle => 'Pracuj z nami.';

  @override
  String get workWithUsSubtitle => 'Wybierz typ konta i wyślij swoją prośbę';

  @override
  String get workWithUsChooseService => 'Wybierz usługę';

  @override
  String get workWithUsChooseVehicle => 'Wybierz pojazd';

  @override
  String get workWithUsBusinessName => 'Nazwa przedsiębiorstwa';

  @override
  String get workWithUsFullName => 'Pełna nazwa';

  @override
  String get workWithUsIdPhoto => 'Zdjęcie identyfikacyjne';

  @override
  String get workWithUsRequired => 'Wymagane';

  @override
  String get workWithUsOptional => 'Opcjonalnie';

  @override
  String get workWithUsDrivingLicense => 'Licencja pojazdu';

  @override
  String get workWithUsTradeLicense => 'Licencja handlowa / karta podatkowa';

  @override
  String get workWithUsCommercialRegister => 'Rejestr handlowy';

  @override
  String get workWithUsOptionalNote =>
      'Dokumenty fakultatywne nie są teraz wymagane i mogą być dodawane później.';

  @override
  String get workWithUsSubmit => 'Wyślij zapytanie';

  @override
  String get workWithUsReviewNote =>
      'Twoja prośba zostanie zweryfikowana przez administrację przed aktywacją.';

  @override
  String get workWithUsAttached => 'Załączone';

  @override
  String get workWithUsPendingTitle => 'Twoja prośba jest w trakcie przeglądu.';

  @override
  String get workWithUsPendingBody =>
      'Powiadomimy was, jak tylko administracja zdecyduje.';

  @override
  String get workWithUsCancel => 'Anuluj wniosek';

  @override
  String get workWithUsCancelled => 'Wniosek o anulowanie';

  @override
  String get workWithUsRejectedTitle =>
      'Twoja ostatnia prośba nie została zatwierdzona.';

  @override
  String get workWithUsSent =>
      'Proszę o uwagę. Powiadomimy cię po przeglądzie.';

  @override
  String get workWithUsIdRequired => 'Zdjęcie ID jest wymagane.';

  @override
  String get workWithUsNameRequired => 'Podaj nazwę firmy.';

  @override
  String get workWithUsFullNameRequired => 'Wpisz pełną nazwę.';

  @override
  String get workWithUsServiceRequired => 'Wybierz najpierw opcję.';

  @override
  String get workWithUsErrPending => 'Masz już wniosek pod przeglądem.';

  @override
  String get workWithUsErrRate => 'Zbyt wiele próśb dzisiaj. Spróbuj jutro.';

  @override
  String get workWithUsErrUpload =>
      'Nie można przesłać pliku. Spróbuj jeszcze raz.';

  @override
  String get workWithUsErrNotEligible =>
      'Tylko aktywne konta klientów mogą wysłać ten wniosek.';

  @override
  String get workWithUsAreaAdminRole =>
      'Admin obszaru: opiekujesz się całym obszarem - odwiedzasz sklepy, rejestrujesz je, pokazujesz im aplikację i zgłaszasz problemy ze swojego obszaru. Zgłoszenie trafia do biura, które kontaktuje się z Tobą bezpośrednio.';

  @override
  String get workWithUsAreaAdminRegion =>
      'Obszar, którym będziesz się opiekować';

  @override
  String get workWithUsAreaAdminWhy => 'Dlaczego chcesz z nami pracować?';

  @override
  String get workWithUsAreaAdminWhyRequired =>
      'Napisz, dlaczego się zgłaszasz.';

  @override
  String get workWithUsAreaAdminTermsAccept => 'Akceptuję warunki roli';

  @override
  String get workWithUsAreaAdminTermsRequired => 'Najpierw zaakceptuj warunki.';

  @override
  String get workWithUsAreaAdminTermsClosed =>
      'Zgłoszenia na stanowisko admina obszaru nie są teraz otwarte. Spróbuj wkrótce.';

  @override
  String get workWithUsAreaAdminRegionRequired => 'Najpierw wybierz obszar.';

  @override
  String get workWithUsAreaAdminAlready => 'Jesteś już adminem obszaru.';

  @override
  String workWithUsRejectedReason(String reason) {
    return 'Uzasadnienie: $reason';
  }

  @override
  String get workApprovedTitle =>
      'Gratulacje! Twoja prośba została zatwierdzona.';

  @override
  String get workApprovedBody =>
      'Twoje konto jest aktywne. Pobierz pasującą aplikację i zaloguj się z tymi samymi szczegółami.';

  @override
  String get workApprovedDownload => 'Pobierz aplikację';

  @override
  String get workApprovedLater => 'Później.';

  @override
  String get authSignupClosedTitle => 'Wkrótce otwierają się nowe podpisy';

  @override
  String get authSignupClosedBody =>
      'Przygotowujemy się do powitania nowych członków. Jeśli masz już konto, podpisz w Belowie.';

  @override
  String get authSignupClosedGoogle =>
      'Możesz również kontynuować z Google z sign- w scenariuszu.';

  @override
  String get authSignupBusy =>
      'Wielu ludzi właśnie się zapisuje. Proszę spróbować jeszcze raz za kilka minut.';

  @override
  String get authSignupWait => 'Poczekaj chwilę, a potem spróbuj jeszcze raz.';

  @override
  String get linkExpiredTitle => 'Ten link nie może być już używany';

  @override
  String get linkExpiredBody =>
      'Połączenie wygasło lub zostało już wykorzystane. Jeśli Twoje konto nie jest jeszcze aktywne, zaloguj się, a my zaoferujemy wysłanie nowej wiadomości o aktywacji. W przypadku przesiedlenia hasła, poproś o nowe połączenie reset.';

  @override
  String get verifiedBadgeTitle => 'Zweryfikowana odznaka';

  @override
  String get verifiedBadgeGranted => 'Rachunek jest weryfikowany';

  @override
  String get verifiedBadgeNotGranted => 'Konto nie jest weryfikowane';

  @override
  String get verifiedBadgeGrant => 'Odznaka potwierdzona przez Granta';

  @override
  String get verifiedBadgeRevoke => 'Usuń zweryfikowaną odznakę';

  @override
  String get verifiedBadgeDone => 'Zweryfikowany identyfikator zaktualizowany';

  @override
  String get verifiedBadgeDocsMissing => 'Wymagane dokumenty nie są kompletne';

  @override
  String get verifiedBadgeReviewIncomplete =>
      'Przegląd rachunku nie jest jeszcze kompletny.';

  @override
  String get verifiedBadgeNoPermission => 'Nie masz pozwolenia na weryfikację';

  @override
  String get verifiedBadgeOwnerOnly =>
      'Tylko właściciel, lub admin właściciel alloyed, może udzielić weryfikacji';

  @override
  String get verifiedBadgeDocIdCard => 'Krajowy dowód tożsamości';

  @override
  String get verifiedBadgeDocDrivingLicense => 'Prawo jazdy';

  @override
  String get verifiedBadgeDocTradeLicense => 'Licencja handlowa';

  @override
  String get verifiedBadgeDocCommercialRegister => 'Rejestr handlowy';

  @override
  String verifiedBadgeMissingDocs(String docs) {
    return 'Brakujące dokumenty: $docs';
  }

  @override
  String get workApprovedRibbon => 'Gratulacje!';

  @override
  String get workApprovedLine => 'Twoja prośba została zaakceptowana.';

  @override
  String workApprovedAs(String role) {
    return 'Możesz teraz pracować z nami jako $role.';
  }

  @override
  String get workRoleDriver => 'Kurier dostawy';

  @override
  String get workRoleMerchant => 'kupca';

  @override
  String get workRoleProvider => 'kupca';

  @override
  String get workApprovedDownloadDriver => 'Pobierz aplikację Captain';

  @override
  String get workApprovedDownloadMerchant => 'Pobierz aplikację kupca';

  @override
  String get workApprovedDownloadProvider => 'Pobierz aplikację kupca';

  @override
  String get saveAccountPromptTitle => 'Zapisać to konto na tym urządzeniu?';

  @override
  String get saveAccountPromptMessage =>
      'Zapisywanie prosi również o odcisk palca lub zamek urządzenia za każdym razem, gdy otwierasz app. Następnym razem możesz się zapisać z zapisanych kont. Twoje hasło pozostaje zaszyfrowane tylko na tym urządzeniu.';

  @override
  String get saveAccountNoThanks => 'Nie, dzięki.';

  @override
  String get verifiedCelebrationLine => 'Twoje konto jest sprawdzone.';

  @override
  String verifiedCelebrationAs(String role) {
    return 'Twoje konto jest teraz weryfikowane jako $role.';
  }

  @override
  String get verifiedCelebrationBodyGeneric =>
      'Twoje konto jest teraz sprawdzone.';

  @override
  String get verifiedCelebrationGreat => 'Świetnie.';

  @override
  String get activatedCelebrationLine => 'Twoje konto jest aktywne.';

  @override
  String get activatedCelebrationBody =>
      'Twój email jest potwierdzony. Witamy w Delwaqty!';

  @override
  String get activatedCelebrationContinue => 'Kontynuuj';

  @override
  String get biometricNeedsPassword =>
      'Zalogowanie odcisków palców wymaga hasła. Twoje konto zalogowało się do Google lub Facebook i nie ma jeszcze: użyj Zapomnienia hasła na ekranie logowania, aby ustawić jeden, a następnie wróć.';

  @override
  String get biometricNeedsIdentifier =>
      'Dodaj najpierw nazwę użytkownika lub numer telefonu do swojego profilu, a następnie włącz logowanie odcisków palców.';

  @override
  String get adminHeroGmv => 'Łączna sprzedaż (GMV)';

  @override
  String get adminHeroAccrued => 'Naliczone (niezarobione)';

  @override
  String get adminAllActions => 'Wszystkie działania';

  @override
  String get adminHeroDelivered => 'zrealizowane zamówienia';

  @override
  String get adminHeroAllTime => 'Cały czas';

  @override
  String get opProofVisible => 'Kupiec zobaczy dowód, że jesteś attacherem.';

  @override
  String get opOwnerOnly => 'Tylko właściciel może zarządzać płatnościami.';

  @override
  String get adminNotifUnreadTab => 'Nieprzeczytane';

  @override
  String adminNotifUnreadCount(int count) {
    return '$count nieprzeczytane';
  }

  @override
  String get adminNotifAllRead => 'Wszystko złapane.';

  @override
  String get adminNavFinance => 'Finanse';

  @override
  String get adminNavMembers => 'Członkowie';

  @override
  String get adminNavMore => 'Więcej';

  @override
  String get savedAccountsTitle => 'Uratowane konta';

  @override
  String get savedAccountNeedsPassword => 'Zaloguj się hasłem';

  @override
  String get saveAccountOffNotice =>
      'Odcisk palca jest wyłączony na tym telefonie. Włącz go z powrotem od przełącznika na znak - w formie.';

  @override
  String get chooseSavedAccount => 'Wybierz konto';

  @override
  String get saveAccountPromptMessageV2 =>
      'Twoje logowanie jest przechowywane w tym telefonie i otwierane za pomocą odcisków palców. Kiedy się wylogujesz, to konto zostanie wpisane na ten telefon, dopóki go nie usuniesz.';

  @override
  String get saveAccountSwitchLabel =>
      'Zapisz to konto (logowanie odciskiem palca)';

  @override
  String get savedAccountStaysSignedIn =>
      'To konto zostaje wpisane na ten telefon. Usuń go z zapisanych kont, aby go wypisać.';

  @override
  String get accountRemovedPendingRevoke =>
      'Usunięty z tego telefonu. Zostanie on wypisany na serwerze, kiedy będziesz z powrotem włączony.';

  @override
  String get fingerprintSavedAccountsOff =>
      'Oszczędzone konta potrzebują odcisków palców na tym telefonie.';

  @override
  String get setPasswordPromptTitle => 'Ustaw hasło';

  @override
  String get setPasswordPromptMessage =>
      'Wpisałeś się do Googlea. Dodaj hasło, aby móc się zalogować za pomocą nazwy użytkownika lub numeru telefonu.';

  @override
  String get setPasswordLater => 'Później.';

  @override
  String get setPasswordNow => 'Ustaw hasło';

  @override
  String get signOutAllDevices => 'Zaloguj się ze wszystkich urządzeń';

  @override
  String get signOutAllDevicesConfirm =>
      'To zapisuje twoje konto wszędzie, łącznie z tym telefonem. Kontynuować?';

  @override
  String get passwordSetOthersSignedOut =>
      'Hasło ustawione. Inne urządzenia zostały wypisane.';

  @override
  String get welcomeBackLabel => 'Witaj z powrotem.';

  @override
  String get signInWithFingerprint => 'Zaloguj się odciskiem palca';

  @override
  String get usePasswordInstead => 'Zamiast tego użyj hasła';

  @override
  String get switchAccount => 'Przełącz konto';

  @override
  String get addAnotherAccount => 'Dodaj inne konto';

  @override
  String get removeFromThisPhone => 'Usuń to konto z tego telefonu';

  @override
  String get turnOnFingerprintTitle => 'Włączyć logowanie odcisków palców?';

  @override
  String get turnOnFingerprintYes => 'Tak, włącz.';

  @override
  String get turnOnFingerprintNotNow => 'Nie teraz.';

  @override
  String removeSessionConfirm(String name) {
    return 'Usuń $name Z tego telefonu? Zostanie on wypisany na ten telefon i wszystkie inne urządzenia, a logowanie odcisków palców będzie wyłączone.';
  }

  @override
  String get accountRemovedNotRevoked =>
      'Usunięty z tego telefonu, ale nie mógł być wypisany na serwerze. Aby zakończyć sesje na innych urządzeniach, zaloguj się i użyj Zaloguj się ze wszystkich urządzeń.';

  @override
  String get fingerprintLoginToggleTitle => 'Logowanie odcisków palców';

  @override
  String get fingerprintLoginToggleSubtitle =>
      'Zaloguj się na to konto na tym telefonie z odciskiem palca.';

  @override
  String get fingerprintLoginTurnedOff =>
      'Logowanie odcisków palców jest wyłączone. Ten telefon zostaje zapisany, dopóki się nie wylogujesz.';

  @override
  String get adminFinanceTools => 'Narzędzia finansowe';

  @override
  String get financeMerchantCommission => 'Prowizja Handlowa';

  @override
  String get commissionSpecificAccount => 'Konto specjalne';

  @override
  String get markDelivering => 'Mark Dostarcza';

  @override
  String adminOrdersToday(int count) {
    return 'Dzisiejsze zamówienia: $count';
  }

  @override
  String get adminOrderStatusUpdated => 'Aktualizacja statusu zamówienia';

  @override
  String get adminOrderMsgUnauthenticated => 'Proszę się jeszcze raz podpisać.';

  @override
  String get adminOrderMsgNotFound => 'Porządek nie został ustanowiony.';

  @override
  String get adminOrderMsgForbidden =>
      'Nie masz uprawnień do zmiany tego zamówienia.';

  @override
  String get adminOrderMsgInvalidStatus => 'Ten status nie jest ważny.';

  @override
  String get adminOrderMsgTerminal => 'To zamówienie jest już zamknięte.';

  @override
  String get adminOrderMsgCompletionFlow =>
      'Dostawa jest wypełniana przez kupca lub kierowcę, nie stąd.';

  @override
  String get adminOrderMsgInvalidTransition =>
      'To zamówienie nie może jeszcze przejść na ten status.';

  @override
  String get adminOrderMsgDriverRequired => 'Najpierw przydziel kierowcę.';

  @override
  String get adminOrderMsgAssignedFlow =>
      'Zarządzenie to jest zarządzane poprzez powiązane z nim dostawy.';

  @override
  String get adminDeliveryCancelTitle => 'Anuluj dostawę';

  @override
  String get adminOrderMsgReasonRequired => 'Najpierw wprowadź powód.';

  @override
  String get adminDeliveryMsgLinkedToOrder =>
      'Ta dostawa należy do zamówienia. Zmień to w zamówieniu.';

  @override
  String get adminDeliveryMsgNotDelivery => 'To nie jest wybawienie.';

  @override
  String get adminDeliveryMsgProofRequired =>
      'Dostawa potrzebuje zdjęcia dowodu lub najpierw zbierane pieniądze.';

  @override
  String get adminDeliveryMsgPaymentSettled =>
      'Ta dostawa jest już opłacona. Anuluj ją z zamówienia, aby kwota została zwrócona.';

  @override
  String get adminDeliveryMsgInCustody =>
      'Towary są z kierowcą. To przypadek, a nie odwołanie.';

  @override
  String get adminOrderMsgNotCancellable =>
      'Zlecenie to nie może być już anulowane. d';

  @override
  String get adminOrderMsgOutForDelivery =>
      'Zamówienie jest na dostawę i nie może zostać anulowane. d';

  @override
  String get adminOrderCancelConfirmTitle => 'Anulować to zamówienie?';

  @override
  String get adminOrderCancelConfirmBody =>
      'Jeśli klient już zapłacił, kwota jest zwracana do ich portfela. Zapasy są zwolnione. To nie może być cofnięte.';

  @override
  String get adminOrderKeepOrder => 'Zachować porządek';

  @override
  String adminActiveOrdersBadge(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count aktywnych zamówień',
      many: '$count aktywnych zamówień',
      few: '$count aktywne zamówienia',
      one: '$count aktywne zamówienie',
      zero: 'Brak aktywnych zamówień',
    );
    return '$_temp0';
  }

  @override
  String adminPendingMerchantsBadge(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sprzedawców w weryfikacji',
      many: '$count sprzedawców w weryfikacji',
      few: '$count sprzedawcy w weryfikacji',
      one: '$count sprzedawca w weryfikacji',
      zero: 'Brak sprzedawców w weryfikacji',
    );
    return '$_temp0';
  }

  @override
  String get homeSearchPill => 'Szukaj';

  @override
  String get homeSearchHint => 'Szukaj żywności, rynków...';

  @override
  String get homeSearchRecentTitle => 'Ostatnio wyszukane';

  @override
  String get homeSearchRecentClear => 'Czysto.';

  @override
  String get homeSearchSuggestTitle => 'Propozycje';

  @override
  String get homeSearchSectionCategories => 'Kategorie';

  @override
  String get homeSearchSectionMerchants => 'Usługi magazynowe';

  @override
  String get homeSearchRemoveRecent => 'Usuń z historii';

  @override
  String get homeLocationCollapse => 'Ukryj lokalizację';

  @override
  String get homeLocationShow => 'Pokaż moją lokalizację';

  @override
  String get homeSuggestRestaurants => 'Restauracje w pobliżu';

  @override
  String get homeSuggestSupermarkets => 'Supermarkety';

  @override
  String get homeSuggestFruitVeg => 'Owoce cykoria warzywna';

  @override
  String homeAreYouIn(String village) {
    return 'Wchodzisz w to $village?';
  }

  @override
  String get homeAreaSaved => 'Twój teren jest uratowany.';

  @override
  String get homeChange => 'Zmiana';

  @override
  String get homeChooseAnotherArea => 'Wybierz inny obszar';

  @override
  String get homeDismiss => 'Odmaszerować';

  @override
  String get homeCloseSearch => 'Zamknij wyszukiwanie';

  @override
  String get homeYourLocation => 'Twoja lokalizacja';

  @override
  String get homeSearchSeeAll => 'Zobacz wszystkie wyniki';

  @override
  String get orderChatWithStore => 'Dyskusja ze sklepem';

  @override
  String get orderChatWithDriver => 'Dyskusja z kierowcą';

  @override
  String get orderChatClosedMerchant =>
      'Sklep zamknął tę gadkę. Nadal możesz to przeczytać.';

  @override
  String get orderChatClosedDriver =>
      'Kierowca zamknął ten czat. Nadal możesz to przeczytać.';

  @override
  String get orderChatClosedAdmin =>
      'Wsparcie zamknęło ten czat. Nadal możesz to przeczytać.';

  @override
  String get orderChatClosedRated =>
      'Czat zamknięty: zamówienie zostało dostarczone i ocenione.';

  @override
  String get orderChatClosedAuto =>
      'Rozmowa została zamknięta automatycznie po jednym dniu.';

  @override
  String get orderChatClosedCancelled =>
      'Rozmowa została zamknięta, ponieważ zamówienie zostało anulowane. com';

  @override
  String get orderChatRate => 'Oceń ten czat';

  @override
  String get orderChatRatedThanks => 'Dzięki za informację.';

  @override
  String get orderChatComplain => 'Zgłoś problem';

  @override
  String get orderChatComplainSent => 'Twój raport został wysłany do drużyny.';

  @override
  String get orderChatCategoryConduct => 'Niewłaściwe zachowanie w czacie';

  @override
  String get orderChatCategoryNotAsExpected =>
      'Porządek nie tak jak oczekiwano';

  @override
  String get orderChatErrNotActive =>
      'Czat otwiera się, gdy sklep potwierdzi zamówienie.';

  @override
  String get orderChatErrClosed => 'Ten czat jest zamknięty.';

  @override
  String get orderChatErrForbidden => 'Nie wolno ci używać tego czatu.';

  @override
  String get orderChatErrNoDriver =>
      'Żaden kierowca nie jest jeszcze przypisany do tego zamówienia.';

  @override
  String get orderChatErrAlreadyClosed => 'Ten czat jest już zamknięty.';

  @override
  String get orderChatErrAlreadyComplained => 'Już zgłosiłeś tę rozmowę.';

  @override
  String get orderChatErrInvalidCategory =>
      'Proszę wybrać poprawny typ raportu.';

  @override
  String get orderChatErrInvalidRating => 'Proszę wybrać od 1 do 5 gwiazd.';

  @override
  String get orderChatErrNotRateable =>
      'Możesz ocenić czat po wydaniu zamówienia.';

  @override
  String get orderChatCloseConfirm =>
      'Zamknąć ten czat? Brak nowych wiadomości nie może być sent, ale każdy może to przeczytać.';

  @override
  String get checkoutPinHint =>
      'Zawleczka pozostaje w punkcie mapy. Użyj przycisku mapy, aby go przesunąć.';

  @override
  String get quickRateTitle => 'Jak oceniasz ostatnie zamówienie?';

  @override
  String get quickRateLater => 'Nie teraz.';

  @override
  String quickRateStarLabel(int n) {
    return '$n 5 gwiazdek';
  }

  @override
  String get orderChatClose => 'Zamknij czat';

  @override
  String get orderChatWithCustomer => 'Dyskusja z klientem';

  @override
  String get earningsToday => 'Dzisiaj';

  @override
  String get dailyTargetSet => 'Ustaw cel';

  @override
  String get dailyTargetEditButton => 'Edytuj cel';

  @override
  String get dailyTargetEdit => 'Docelowy dzienny';

  @override
  String get dailyTargetReached => 'Cel osiągnięty';

  @override
  String dailyTargetProgress(String earned, String target) {
    return '$earned z $target';
  }

  @override
  String get problemRadarTitle => 'Radar problemowy';

  @override
  String get problemRadarOwnerOnly => 'Ten ekran jest tylko dla właściciela.';

  @override
  String get problemRadarAllClear => 'Czysto.';

  @override
  String get problemRadarOverallGreen => 'Wszystko wygląda dobrze.';

  @override
  String get problemRadarOverallAmber => 'Potrzebuje uwagi.';

  @override
  String get problemRadarOverallRed => 'Coś się zepsuło.';

  @override
  String get problemRadarLevelGreen => 'OK';

  @override
  String get problemRadarLevelAmber => 'Oglądaj';

  @override
  String get problemRadarLevelRed => 'Problem';

  @override
  String get problemRadarWindow15 => '15 min';

  @override
  String get problemRadarWindow60 => '1 godzina';

  @override
  String get problemRadarWindow1440 => '24 godziny';

  @override
  String get problemRadarFilterAll => 'Wszystkie';

  @override
  String get problemRadarClassCode => 'Kod';

  @override
  String get problemRadarClassOps => 'Operacje';

  @override
  String get problemRadarClassUx => 'Projekt';

  @override
  String problemRadarWhere(String where) {
    return 'Gdzie: $where';
  }

  @override
  String get problemRadarSuggested => 'Proponowane działanie';

  @override
  String problemRadarTrend(String delta) {
    return '$delta w porównaniu z poprzednim okresem';
  }

  @override
  String get problemRadarDetailsTitle => 'Szczegóły';

  @override
  String problemRadarAgeMinutes(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n minut',
      many: '$n minut',
      few: '$n minuty',
      one: '$n minuta',
    );
    return '$_temp0';
  }

  @override
  String problemRadarAgeHours(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n godzin',
      many: '$n godzin',
      few: '$n godziny',
      one: '$n godzina',
    );
    return '$_temp0';
  }

  @override
  String problemRadarAgeDays(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n dni',
      many: '$n dni',
      few: '$n dni',
      one: '$n dzień',
    );
    return '$_temp0';
  }

  @override
  String get problemRadarStatusPending => 'Oczekiwanie';

  @override
  String get problemRadarStatusConfirmed => 'Potwierdzone';

  @override
  String get problemRadarStatusPreparing => 'Przygotowanie';

  @override
  String get problemRadarStatusReady => 'Gotowe';

  @override
  String get problemRadarStatusDelivering => 'W drodze';

  @override
  String get problemRadarStatusDelivered => 'Dostarczone';

  @override
  String get problemRadarStatusFailed => 'Nieudany';

  @override
  String get problemRadarStatusSent => 'Wysłany';

  @override
  String get problemRadarStatusLocked => 'Zablokowane';

  @override
  String get problemRadarStatusExpired => 'Wygasłe';

  @override
  String get problemRadarStatusWithinAllowance => 'W ramach dodatku';

  @override
  String get problemRadarStatusOverAllowance => 'Ponad zasiłek';

  @override
  String get problemRadarWhereMerchantConfirm =>
      'Zamówienia: czeka na potwierdzenie sprzedawcy';

  @override
  String get problemRadarWhereDispatch =>
      'Rozstrzyganie sporów: znalezienie kierowcy';

  @override
  String get problemRadarWhereRedispatch => 'Wysyłka: wysyłanie ponownie';

  @override
  String get problemRadarWherePreparing => 'Porządek: przygotowanie';

  @override
  String get problemRadarWhereInTransit => 'Dostawa: w drodze';

  @override
  String get problemRadarWhereCashCollection => 'Dostawa: zbieranie gotówki';

  @override
  String get problemRadarWhereTopupReview => 'Portfel: przegląd uzupełniający';

  @override
  String get problemRadarWhereDriverDelay => 'Realizacja: opóźnienie kierowcy';

  @override
  String get problemRadarWherePush => 'Powiadomienia: push';

  @override
  String get problemRadarWherePayment => 'Kontrola: płatność';

  @override
  String get problemRadarWhereVerifyOtp => 'Logowanie: sprawdzanie kodu';

  @override
  String get problemRadarWhereOtpSent => 'Logowanie: wysłany kod';

  @override
  String get problemRadarNoRows => 'Nic do pokazania dla tego znaku.';

  @override
  String problemRadarRef(String ref) {
    return '#$ref';
  }

  @override
  String get problemRadarRules => 'Zasady i progi';

  @override
  String get problemRadarThresholdAmber => 'Bursztyn z';

  @override
  String get problemRadarThresholdRed => 'Czerwony z';

  @override
  String get problemRadarRuleEnabled => 'Pokaż ten sygnał';

  @override
  String get problemRadarClassLabel => 'Klasa';

  @override
  String get problemRadarActionEn => 'Sugerowane działanie (angielski)';

  @override
  String get problemRadarActionAr => 'Sugerowane działanie (arabski)';

  @override
  String get problemRadarSaved => 'Zapisano';

  @override
  String get problemRadarInvalidThreshold =>
      'Czerwień musi być co najmniej bursztynową wartością.';

  @override
  String get problemRadarSignalOrderPendingUnconfirmed =>
      'Zamówienia czekają na sprzedawcę.';

  @override
  String get problemRadarSignalOrderReadyNoDriver =>
      'Gotowe zamówienia bez kierowcy';

  @override
  String get problemRadarSignalOrderDispatchFailed =>
      'Wysyłka nie powiodła się';

  @override
  String get problemRadarSignalOrderPrepLate => 'Późne przygotowanie';

  @override
  String get problemRadarSignalOrderDeliveryLate => 'Opóźnione dostawy';

  @override
  String get problemRadarSignalMerchantUnanswered =>
      'Sprzedawcy nie odpowiadają';

  @override
  String get problemRadarSignalCashNotCollected =>
      'Niepobrane środki pieniężne';

  @override
  String get problemRadarSignalTopupPendingLong => 'Top- ups czeka na recenzję';

  @override
  String get problemRadarSignalDriverDelays =>
      'Raporty o opóźnieniach kierowcy';

  @override
  String get problemRadarSignalPushFailed => 'Nieudane powiadomienia';

  @override
  String get problemRadarSignalPaymentFailed => 'Nieudane płatności';

  @override
  String get problemRadarSignalOtpLockouts => 'Telefony zablokowane z OTP';

  @override
  String get problemRadarSignalOtpExpiredUnverified =>
      'Kody wygasły niewykorzystane';

  @override
  String get orderAgain => 'Zamów jeszcze raz';

  @override
  String get orderAgainClosed =>
      'Ten sklep jest teraz zamknięty. Spróbuj jeszcze raz, kiedy się otworzy.';

  @override
  String get orderAgainNoneAvailable => 'Te przedmioty nie są teraz dostępne.';

  @override
  String orderAgainSomeUnavailable(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count produktów zostało pominiętych: są niedostępne lub wymagają wyboru na własnych stronach.',
      many:
          '$count produktów zostało pominiętych: są niedostępne lub wymagają wyboru na własnych stronach.',
      few:
          '$count produkty zostały pominięte: są niedostępne lub wymagają wyboru na własnych stronach.',
      one:
          '$count produkt został pominięty: jest niedostępny lub wymaga wyboru na własnej stronie.',
    );
    return '$_temp0';
  }

  @override
  String get directTitle => 'Przekazywanie bezpośrednie';

  @override
  String get directMethods => 'Metody płatności dla klientów';

  @override
  String get directEnable => 'Akceptuj transfery bezpośrednie';

  @override
  String get directExplain =>
      'Klienci płacą za twój sklep bezpośrednio. Wisisz platformie pełną kwotę dostawy, rozliczane miesięcznie po potwierdzeniu właściciela. To nie są szczegóły dotyczące bilansu.';

  @override
  String get directAdd => 'Dodaj metodę płatności';

  @override
  String get directPayee => 'Numer otrzymujący lub adres InstaPay';

  @override
  String get directLabel => 'Etykieta (opcjonalnie)';

  @override
  String get directWallet => 'Portfel komórkowy';

  @override
  String get directInsta => 'InstaPay';

  @override
  String get directEmpty => 'Brak metod płatności';

  @override
  String get directEmptyHelp =>
      'Dodać do 3 metod, a następnie włączyć bezpośrednie transfery, gdy platforma sprawia, że są one dostępne.';

  @override
  String get directError =>
      'Działania te nie mogły zostać zakończone. Odśwież i spróbuj ponownie.';

  @override
  String get directNotLive =>
      'Transfery bezpośrednie nie są jeszcze dostępne. Twoje metody płatności są oszczędne.';

  @override
  String get directNeedMethod => 'Dodaj najpierw metodę płatności.';

  @override
  String get directInvalid =>
      'Sprawdź szczegóły . Użyj 3X80 łacińskich liter , cyfr , spacji lub @ . _ + - dla adresatów otrzymujących.';

  @override
  String get directLimit => 'Możesz zapisać do 3 metod płatności.';

  @override
  String get directRate => 'Zbyt wiele zmian. Spróbuj później.';

  @override
  String get directDuplicate => 'Ta metoda płatności jest już zachowana.';

  @override
  String get directSaved => 'Zapisano';

  @override
  String get directRemove => 'Usuń metodę płatności?';

  @override
  String get directRemoveHelp =>
      'Istniejące zamówienia utrzymują swoje oryginalne szczegółowe informacje na temat odbioru.';

  @override
  String get directDues => 'Należności z tytułu dostawy';

  @override
  String get directDuesHelp =>
      'Pełne opłaty za dostawę wypełnionych zleceń bezpośredniego transferu. Oznakowanie płatności nie ureguluje jej, dopóki właściciel nie potwierdzi. Ostatnie 200 entries.';

  @override
  String get directDuesEmpty => 'Brak zaległych opłat za dostawę';

  @override
  String get directDueOpen => 'Płatność należna';

  @override
  String get directDueMarked => 'Czekając na potwierdzenie właściciela';

  @override
  String get directDueSettled => 'Rozliczone';

  @override
  String get directDueWaived => 'Umorzono';

  @override
  String get directDisputed => 'Przegląd właściciela';

  @override
  String get directDueDate => 'Termin płatności';

  @override
  String get directMarkDue => 'Zapłaciłem za platformę.';

  @override
  String get directMarkDueConfirm =>
      'Potwierdź tylko po zapłaceniu platformu. Właściciel sprawdzi przesyłkę.';

  @override
  String get directAwaitQuote => 'Oczekiwanie na opłatę za dostawę';

  @override
  String get directAwaitDriver => 'Czekając, aż kierowca zaakceptuje';

  @override
  String get directAcceptTotal => 'Akceptuj opłatę za dostawę i łącznie';

  @override
  String get directPay => 'Przeniesienie do sklepu';

  @override
  String get directMarkPaid => 'Przeniosłem całą kwotę.';

  @override
  String get directMarkPaidHelp =>
      'Potwierdź tylko po dokonaniu przelewu w aplikacji płatności. To nie robi transferu dla ciebie.';

  @override
  String get directPaidMarked =>
      'Zgłoszono transfer. Czekam na potwierdzenie odbioru ze sklepu.';

  @override
  String get directConfirmed => 'Potwierdzony pokwitowanie sklepu';

  @override
  String get directClosed => 'Zamknięte bez potwierdzonej płatności';

  @override
  String get directCancelledPaid =>
      'Anulowanie zamówienia. W przypadku przeniesienia jakiejkolwiek kwoty, skontaktuj się ze sklepem w celu uzyskania bezpośredniej refundacji.';

  @override
  String get directFee => 'Opłata za dostawę';

  @override
  String get directPropose => 'Propozycja opłaty za dostawę';

  @override
  String get directReceived => 'Otrzymałem pełną kwotę.';

  @override
  String get directNotReceived => 'Płatność nieotrzymana';

  @override
  String get directNotReceivedHelp =>
      'To otwiera spór dla właściciela. Nie stosuje się w nim kary.';

  @override
  String get directQuoteExpiry => 'Oferta wygasa';

  @override
  String get directConfirmDeadline => 'Termin potwierdzenia odbioru';

  @override
  String get directExpired =>
      'Oferta wygasła lub uległa zmianie. Odśwież przed kontynuowaniem.';

  @override
  String get directDecline => 'Odrzucenie oferty';

  @override
  String get directAcceptFee => 'Akceptuj opłatę za dostawę';

  @override
  String get directInactive =>
      'Brak przepływu bezpośredniego dla tego zlecenia';

  @override
  String get directUnknown =>
      'Status płatności niedostępny. Odśwież przed podjęciem działań.';

  @override
  String get directNoOffers =>
      'Brak zleceń bezpośredniego transferu oczekujących';

  @override
  String get directDriverQueue => 'Oferty opłat za przesyłkę do sklepu';

  @override
  String get directReceivedHelp =>
      'Potwierdź dopiero po pełnym transferze pojawia się na swoim koncie. Raport klienta nie jest dowodem odbioru.';

  @override
  String get directAcceptHelp =>
      'To blokuje wyświetlane opłaty za dostawę i całości. Transfer dopiero po zaakceptowaniu.';

  @override
  String get directDriverHelp =>
      'Akceptowanie poprawek tej dostawy fee. Sprzedawca jest winien platformie pełną opłatę za dostawę na polecenia bezpośredniego transferu.';

  @override
  String get directFeeInvalid =>
      'Wprowadź kwotę nieujemną z maksymalnie 2 decymalami. Serwer sprawdza ograniczenia właściciela.';

  @override
  String get directWaiting => 'Czekam na następny krok.';

  @override
  String get directCancelled =>
      'Bezpośredni transfer został zamknięty, ponieważ zamówienie zostało anulowane. d';

  @override
  String get directFeeBounds =>
      'Opłata za dostawę jest poza granicami właściciela. Poproś o wsparcie dla dozwolonej rangi.';

  @override
  String get directNoDriver =>
      'Kierowca musi zostać przydzielony przed zaproponowaniem zapłaty.';

  @override
  String get directLimitsMissing =>
      'Właściciel nie ustalił jeszcze limitów opłat za dostawę.';

  @override
  String directExpiresIn(String time) {
    return 'Wygasa w $time min.';
  }

  @override
  String directDeadlineIn(String time) {
    return 'Potwierdź odbiór w $time h';
  }

  @override
  String get directTimeExpired => 'Wygasłe. Odśwież dla najnowszego stanu.';

  @override
  String get directDriverOffer => 'Sklep oferuje tę opłatę za dostawę';

  @override
  String get directDuesShort => 'Należności z tytułu opłat';

  @override
  String get directCustomerExplain =>
      'Płacisz za sklep bezpośrednio po zaakceptowaniu opłaty za dostawę i całości. Żadne pieniądze nie są przekazywane automatycznie.';

  @override
  String get directOffersShort => 'Oferty dostawy';

  @override
  String get podTitle => 'Dowód dostawy';

  @override
  String get podNoCode => 'Nie można użyć kodu dostawy?';

  @override
  String get podPhoto => 'Zrób zdjęcie dostawy.';

  @override
  String get podPhotoHint =>
      'Fotografować paczkę w punkcie dostawy. Unikaj twarzy, identyfikatorów i prywatnych dokumentów.';

  @override
  String get podReason => 'Dlaczego nie użyto kodu?';

  @override
  String get podAbsent => 'Klient nieobecny';

  @override
  String get podCodeFailed => 'Kod niedziałający';

  @override
  String get podOther => 'Inny powód';

  @override
  String get podReasonText => 'Krótkie wyjaśnienie';

  @override
  String get podFlag =>
      'Uzupełnienie to będzie oznaczane do przeglądu. Zbieranie gotówki pozostaje osobnym etapem.';

  @override
  String get podSubmit => 'Kompletny ze zdjęciem';

  @override
  String get podRetryPhoto => 'Zrób zdjęcie ponownie';

  @override
  String get podReady => 'Zdjecie gotowe';

  @override
  String get podError =>
      'Nie można zapisać dowodu dostawy. Twoja dostawa nie została potwierdzona. Spróbuj jeszcze raz.';

  @override
  String get podInvalidPhoto => 'Użyj obrazu JPEG, PNG lub WebP poniżej 10 MB.';

  @override
  String get podReasonRequired => 'Wybierz powód, lub napisać 3AM 300 cecha.';

  @override
  String get podCode => 'Uzupełniony zweryfikowanym kodem';

  @override
  String get podFallback =>
      'Ukończenie zdjęcia bez kodu. Potrzebuje przeglądu.';

  @override
  String get podUnknown => 'Nie zarejestrowano zweryfikowanego dowodu';

  @override
  String get podViewPhoto => 'Zobacz zdjęcie dostawy';

  @override
  String get podReadError => 'Dowód dostawy jest niedostępny. Odwrót.';

  @override
  String get podPhotoError =>
      'Nie można załadować zdjęcia. Zamknij i otwórz jeszcze raz.';

  @override
  String get podCustomerDone => 'Dostarczone ze zdjęciem potwierdzającym';

  @override
  String get podCameraDenied =>
      'Zezwalaj na dostęp do aparatu w ustawieniach urządzenia, a następnie spróbuj ponownie.';

  @override
  String get podWrongState =>
      'Ta dostawa nie jest już w postępie. Wracaj i odśwież się.';

  @override
  String get podNotAssigned =>
      'Ta przesyłka nie jest wam przydzielona. Wracaj i odśwież się.';

  @override
  String get podDisabledHint =>
      'Zrób zdjęcie i wybierz powód, aby umożliwić ukończenie.';

  @override
  String get adminOwnerOnly => 'Tylko właściciel konta może to zrobić teraz.';

  @override
  String get walletTitle => 'Prowizja';

  @override
  String get walletOwed => 'Jesteś winien platformie.';

  @override
  String get walletAvailable => 'Dostępne';

  @override
  String get walletAvailableUnknown => 'Dotychczas niedostępny';

  @override
  String get walletDues => 'Jesteś winien.';

  @override
  String walletDuesLine(String amount) {
    return 'Masz do zapłaty $amount';
  }

  @override
  String get walletDuesUnknown => 'Jeszcze nie ostateczna.';

  @override
  String get walletCompensations => 'Wynagrodzenia';

  @override
  String get walletPrepaidCredit => 'Kredyt przedpłacony';

  @override
  String get walletCredit => 'Twoja zasługa';

  @override
  String get walletSettled => 'Brak zaległości';

  @override
  String get walletStateGrace =>
      'Zapłać w okresie karencji, aby kontynuować przyjmowanie zamówień.';

  @override
  String get walletStateWarning =>
      'Twój sklep wkrótce się zamknie, chyba że będziesz na górze.';

  @override
  String get walletStateLocked =>
      'Twój sklep nie przyjmuje nowych zamówień, dopóki nie uzupełnisz salda. Zamówienia, które już trwają, zostaną dokończone.';

  @override
  String walletGraceEnds(String date) {
    return 'Zapłać przed $date';
  }

  @override
  String walletDebtCap(String amount) {
    return 'Zamyka się automatycznie przy zadłużeniu $amount';
  }

  @override
  String get walletTopupAction => 'Wysłałem list gończy.';

  @override
  String get walletTopupHelp =>
      'Wyślij kwotę do platformy, a następnie powiedz nam kwotę i referencji transferu. Platforma to sprawdza i przypisuje do twojego konta.';

  @override
  String get walletTopupHelpNoDestination =>
      'Już wysłałeś top- up? Proszę podać kwotę i adres przelewu. Platforma to sprawdza i przypisuje do twojego konta. Wyślij nowe dodatki dopiero po wyświetleniu szczegółów płatności.';

  @override
  String get walletTopupAmount => 'Kwota';

  @override
  String get walletTopupRef => 'Numer referencyjny transferu';

  @override
  String get walletTopupSent =>
      'Żądanie dot- up sent. Zostanie to zapisane po przeglądzie.';

  @override
  String get walletTopupPending => 'Oczekiwanie na przegląd';

  @override
  String get walletTopupApproved => 'Kredytowane';

  @override
  String get walletTopupRejected => 'Odrzucone';

  @override
  String get commissionTopupsTitle => 'Uzupełnienie Prowizji';

  @override
  String get commissionTopupsEmpty => 'Nie ma tu żadnych dodatkowych prowizji.';

  @override
  String get commissionTopupApproveTitle => 'Uzupełnienie zatwierdzenia';

  @override
  String get commissionTopupRejectTitle => 'Wycofaj górną część';

  @override
  String commissionTopupRequestedLine(Object amount, Object symbol) {
    return 'Zażądano: $amount $symbol';
  }

  @override
  String get commissionTopupCreditedAmount => 'Kwota ujęta';

  @override
  String get commissionTopupReason => 'Powód';

  @override
  String get commissionTopupReasonHint =>
      'Wymagane przy uznawaniu mniej lub odrzuceniu';

  @override
  String get commissionTopupReasonRequired =>
      'Dodać powód przy uznawaniu mniej lub odrzuceniu';

  @override
  String commissionTopupReasonLine(Object reason) {
    return 'Notatka: $reason';
  }

  @override
  String get commissionTopupReplyAttach =>
      'Dołącz parametr odpowiedzi ( support )';

  @override
  String get commissionTopupReplyChange => 'Zmień zrzut odpowiedzi';

  @override
  String commissionTopupCreditedOf(
    Object credited,
    Object requested,
    Object symbol,
  ) {
    return 'Kredytowane $credited z $requested $symbol';
  }

  @override
  String commissionTopupPriorClaims(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Ten sam numer był już użyty w $count wcześniej sprawdzonych zgłoszeniach',
      many:
          'Ten sam numer był już użyty w $count wcześniej sprawdzonych zgłoszeniach',
      few:
          'Ten sam numer był już użyty w $count wcześniej sprawdzonych zgłoszeniach',
      one:
          'Ten sam numer był już użyty w $count wcześniej sprawdzonym zgłoszeniu',
    );
    return '$_temp0';
  }

  @override
  String get commissionTopupProofView => 'Pokaż dowód';

  @override
  String get commissionTopupProofTitle => 'Dowód';

  @override
  String get commissionTopupCreditScale =>
      'Stosować maksymalnie 2 decymalny. zy';

  @override
  String get commissionTopupCreditTooHigh =>
      'Kredyt nie może być więcej niż żądana kwota.';

  @override
  String get commissionTopupErrInvalidAmount =>
      'Ta kwota nie jest ważna. Sprawdź i spróbuj jeszcze raz.';

  @override
  String get commissionTopupErrReasonRequired => 'Najpierw dodaj powód.';

  @override
  String get commissionTopupErrInvalidProof =>
      'Zrzut ekranu odpowiedzi nie mógł zostać zweryfikowany. Przyłącz to jeszcze raz.';

  @override
  String get commissionTopupErrForbidden => 'Nie możesz przejrzeć tej prośby.';

  @override
  String get commissionTopupReplyView => 'Wyświetl odpowiedź';

  @override
  String get commissionTopupSaved => 'Przegląd zapisany';

  @override
  String get commissionTopupConfirmTitle => 'Potwierdzenie przeglądu';

  @override
  String commissionTopupConfirmShop(Object name) {
    return 'Przechowywanie: $name';
  }

  @override
  String commissionTopupConfirmRef(Object reference) {
    return 'Referencja: $reference';
  }

  @override
  String commissionTopupConfirmRequested(Object requested, Object symbol) {
    return 'Zażądano: $requested $symbol';
  }

  @override
  String commissionTopupConfirmCredit(Object credited, Object symbol) {
    return 'Kredyt dla magazynu: $credited $symbol';
  }

  @override
  String commissionTopupConfirmCreditLower(Object credited, Object symbol) {
    return 'Uznanie sklepu: $credited $symbol (mniej niż wnioskowano)';
  }

  @override
  String get commissionTopupConfirmRejectNote =>
      'To uzupełnienie zostanie odrzucone.';

  @override
  String get commissionTopupProofFailed =>
      'Nie mogłem otworzyć dowodu. Spróbuj jeszcze raz.';

  @override
  String commissionTopupFailed(Object code) {
    return 'Przegląd nie powiódł się ($code)';
  }

  @override
  String get walletTopupsTitle => 'Prośby o podłączenie do góry';

  @override
  String walletTopupCreditedOf(Object credited, Object requested) {
    return 'Kredytowane $credited żądane $requested';
  }

  @override
  String walletTopupReason(Object reason) {
    return 'Notatka: $reason';
  }

  @override
  String get walletTopupViewReply => 'Zobacz odpowiedź';

  @override
  String get walletTopupReplyUnavailable => 'Nie można otworzyć odpowiedzi';

  @override
  String get walletLedgerTitle => 'Historia konta';

  @override
  String get walletLedgerEmpty => 'Brak wpisów';

  @override
  String get walletKindTopup => 'Top- up';

  @override
  String get walletKindCommission => 'Prowizja zamawiająca';

  @override
  String get walletKindDelivery => 'Prowizja Dostaw';

  @override
  String get walletKindReversal => 'Prowizja powróciła';

  @override
  String get walletKindAdjust => 'Dostosowanie';

  @override
  String get walletLocked =>
      'Twój sklep jest zamknięty, ponieważ konto prowizji jest przekroczone.';

  @override
  String get walletDebt => 'Wyczyść swoje konto prowizji przed zmianą tego.';

  @override
  String get handoffConfirm => 'Przekazałem opłatę za dostawę.';

  @override
  String get handoffConfirmDriver => 'Otrzymałem opłatę za dostawę.';

  @override
  String get handoffConfirmBody =>
      'Potwierdź tylko wtedy, gdy pieniądze się zmieniły.';

  @override
  String get handoffComplain => 'Zgłoś problem';

  @override
  String get handoffReasonHint => 'Co poszło nie tak?';

  @override
  String get handoffDone => 'Uratowana';

  @override
  String get handoffComplaintSent => 'Raport przesłany do platformy.';

  @override
  String get handoffUnderReview => 'Raport sent. Platforma to przegląda.';

  @override
  String get handoffWaitingOther =>
      'Potwierdziłeś. Czekam na potwierdzenie drugiej strony.';

  @override
  String get handoffAwaitDriver =>
      'Czekam na ciebie: potwierdź, gdy kupiec zapłaci ci za dostawę.';

  @override
  String get handoffAwaitMerchant =>
      'Czekając na Ciebie: potwierdzić po zapłaceniu kierowcy opłaty dostawczej.';

  @override
  String get handoffLoadFailed =>
      'Nie można wczytać potwierdzenia opłat dostawczych.';

  @override
  String get handoffErrNotFound =>
      'Ten zapis opłat za dostawę nie został znaleziony.';

  @override
  String get handoffErrState =>
      'Ten zapis opłat za dostawę już się zmienił. Pokazuje najnowszy stan.';

  @override
  String get handoffReasonShort => 'Co najmniej 3 cechy.';

  @override
  String handoffShopLabel(String shop) {
    return 'Sklep: $shop';
  }

  @override
  String get handoffScopeUnknown =>
      'Potwierdzenia opłat za dostawę są aktualizowane. Odwrót za chwilę.';

  @override
  String get walletAmountInvalid =>
      'Wpisać kwotę powyżej zera, np. 200 lub 150.50.';

  @override
  String get walletErrPending =>
      'Masz już kilka dodatkowych żądań czekania. Najpierw czekaj na recenzję.';

  @override
  String get walletErrProof => 'Załączony dowód nie jest ważny.';

  @override
  String get walletErrNoMerchant => 'Nie znaleziono sklepu dla tego konta.';

  @override
  String get walletAccountInstapay => 'InstaPay';

  @override
  String get walletAccountVodafone => 'Vodafone Cash';

  @override
  String get walletAccountsUnavailable =>
      'Szczegóły płatności niedostępne. Pociągnij do odświeżenia.';

  @override
  String get walletErrKeyStore =>
      'Nie można bezpiecznie zapisać tej prośby na tym urządzeniu, więc nic nie było sentymentalne. Uwolnij trochę zapasów i spróbuj jeszcze raz.';

  @override
  String get walletPayeeCopy => 'Kopiuj';

  @override
  String get walletPayeeCopied => 'Kopiowane';

  @override
  String get walletGraceNeutral =>
      'Zapłać tyle, ile jesteś winien, żeby mieć otwarty sklep.';

  @override
  String get merchantRemoved => 'Usunął kupca';

  @override
  String get complaintDelete => 'Usuń skargę';

  @override
  String get complaintDeleteConfirmTitle => 'Usunąć ten zarzut?';

  @override
  String get complaintDeleteConfirmBody =>
      'Skarga i jej powiadomienia zostaną usunięte na dobre. Połączony czat lub sankcje stays, ale nie jest już związane z.';

  @override
  String get complaintDeleted => 'Skarga skreślona';

  @override
  String get complaintDeleteFailed =>
      'Nie można usunąć skargi. Proszę spróbować jeszcze raz.';

  @override
  String get complaintStatusSaved => 'Aktualizacja statusu';

  @override
  String get complaintNoteAdded => 'Dodano uwagę';

  @override
  String get complaintDeleteNoPermission =>
      'Nie masz pozwolenia na usunięcie tej skargi.';

  @override
  String get complaintDecisionLabel => 'Decyzja dla klienta';

  @override
  String get complaintDecisionHint =>
      'Klient widzi ten tekst. Wewnętrzne notatki admin pozostają prywatne.';

  @override
  String get complaintResolutionNote => 'Rozdzielczość';

  @override
  String get complaintUnderReview => 'W trakcie przeglądu';

  @override
  String get myRolesTitle => 'Twoje konta';

  @override
  String get myRolesExplain =>
      'Możesz użyć Delwaqty w więcej niż jeden sposób z tym samym loginem. Aby przełączyć, otworzyć drugi Delwaqty aplikacja i zaloguj się z tym samym rachunkiem.';

  @override
  String get myRolesSignInWith => 'Zaloguj się wraz z:';

  @override
  String get myRolesMainAccount => 'To twoje główne konto.';

  @override
  String myRolesOpenApp(String app) {
    return 'Otwórz $app aplikacja';
  }

  @override
  String get myRolesAppCustomer => 'Delwaqty';

  @override
  String get myRolesAppDriver => 'Delwaqty Dostawa';

  @override
  String get myRolesAppProvider => 'Delwaqty Sprzedawca';

  @override
  String myRolesOpenAppStore(String app) {
    return 'Otwórz $app app. Twoja deska rozdzielcza jest tam.';
  }

  @override
  String get permMemberView => 'Patrz: członkowie';

  @override
  String get permMemberViewTimeline => 'Zobacz historię członków';

  @override
  String get permMemberViewComplaints => 'Zobacz skargi członków';

  @override
  String get permMemberViewDocuments => 'Zobacz dokumenty członków';

  @override
  String get permMemberViewLocation => 'Zobacz lokalizację członków';

  @override
  String get permMemberViewChatHistory => 'Czytaj czaty członków';

  @override
  String get permMemberWarn => 'Członkowie ostrzegający';

  @override
  String get permMemberRestrict => 'Ogranicz członków';

  @override
  String get permMemberSuspend => 'Zawieszenie członkostwa';

  @override
  String get permMemberModerate => 'Wnioski o dokonanie przeglądu członków';

  @override
  String get permMemberBan => 'Zakaz';

  @override
  String get permMemberDelete => 'Usuń członków';

  @override
  String get permOrderView => 'Patrz: zamówienia';

  @override
  String get permOrderManage => 'Zarządzanie zleceniami';

  @override
  String get permOrderDispatch => 'Wysyłanie zamówień do kierowców';

  @override
  String get permOrderCancel => 'Anuluj zamówienia';

  @override
  String get permMerchantView => 'Zobacz kupców';

  @override
  String get permMerchantEdit => 'Edytuj kupców';

  @override
  String get permMerchantApprove => 'Zatwierdzanie kupców';

  @override
  String get permMerchantSuspend => 'Zawieszenie sprzedaży';

  @override
  String get permPharmacyLicenseApprove => 'Zatwierdzenie licencji apteki';

  @override
  String get permDriverView => 'Zobacz sterowniki';

  @override
  String get permDriverApprove => 'Zatwierdzanie kierowców';

  @override
  String get permDriverVerify => 'Sprawdzić sterowniki';

  @override
  String get permDriverSuspend => 'Zawieszenie sterownika';

  @override
  String get permOfferCreate => 'Tworzenie ofert';

  @override
  String get permOfferReview => 'Oferty przeglądowe';

  @override
  String get permOfferApprove => 'Zatwierdzenie ofert';

  @override
  String get permOfferPublish => 'Publikuj oferty';

  @override
  String get permFinancialView => 'Zobacz ekrany finansowe';

  @override
  String get permFinancialSettlementApprove => 'Zatwierdzaj rozliczenia';

  @override
  String get permFinancialTopupApprove => 'Zatwierdzanie uzupełnień';

  @override
  String get permFinancialWalletManage => 'Zarządzanie portfelami';

  @override
  String get permFinancialCollect => 'Zbieraj gotówkę';

  @override
  String get permPlatformRevenue => 'Zob. dochody z platformy';

  @override
  String get permEscalationView => 'Zob. eskalowane przypadki';

  @override
  String get permEscalationResolve => 'Rozwiązywanie eskalacji spraw';

  @override
  String get permEmergencyView => 'Zobacz sytuacje awaryjne';

  @override
  String get permEmergencyAudio => 'Słuchać awaryjnego dźwięku';

  @override
  String get permAdminCreate => 'Utwórz admin';

  @override
  String get permAdminAssign => 'Przypisz admin';

  @override
  String get permAdminRoleAssign => 'Zmień role administratora';

  @override
  String get permAdminRegionAssign => 'Ustaw obszary admin';

  @override
  String get permAdminSupervisorAssign => 'Ustaw, do kogo zgłaszają się admin';

  @override
  String get permAdminSuspend => 'Zawieszanie admin';

  @override
  String get permAnalyticsView => 'Patrz sprawozdania';

  @override
  String get permAuditLogView => 'Patrz dziennik aktywności';

  @override
  String get permSettingsView => 'Zobacz ustawienia';

  @override
  String get permSettingsEdit => 'Zmień ustawienia';

  @override
  String get permVerificationGrant => 'Podaj zweryfikowaną odznakę.';

  @override
  String get permGroupMembers => 'Członkowie';

  @override
  String get permGroupOrders => 'Zamówienia';

  @override
  String get permGroupMerchants => 'Sprzedawcy';

  @override
  String get permGroupDrivers => 'Sterowniki';

  @override
  String get permGroupOffers => 'Oferty';

  @override
  String get permGroupFinance => 'Pieniądze';

  @override
  String get permGroupSupport => 'Wsparcie i sytuacje kryzysowe';

  @override
  String get permGroupAdmins => 'Podawanie';

  @override
  String get permGroupPlatform => 'Sprawozdania i ustawienia';

  @override
  String permGroupCount(int granted, int total) {
    return '$granted z $total włączonych';
  }

  @override
  String get permOwnerOnlyHint =>
      'Niektóre uprawnienia (pieniądze, bany, usuwanie, zarządzanie administratorami i inne) może zmienić tylko właściciel konta.';

  @override
  String get permNeedAreaFirst =>
      'Wybierz najpierw ten obszar administracyjny, a następnie spróbuj ponownie.';

  @override
  String get permNothingToRevoke =>
      'Nie możesz usunąć tego pozwolenia. Właściciel to ustawił, albo jest poza twoim obszarem.';

  @override
  String get permNotHeld => 'Możesz tylko dać pozwolenie, że masz siebie.';

  @override
  String get permAreaOutOfScope => 'Ten obszar jest poza twoim obszarem.';

  @override
  String get permNotYourAdmin => 'Ten admin nie jest pod tobą.';

  @override
  String permPartialFail(int count, String names) {
    return 'Rola została zbawiona, ale $count zmiany pozwoleń nie przechodziły przez: $names.';
  }

  @override
  String permGroupCountLocked(int granted, int total, int locked) {
    return '$granted z $total na · $locked tylko właściciel';
  }

  @override
  String get permStateOn => 'Włączony';

  @override
  String get permStateOff => 'Wyłączony';

  @override
  String get permStateOwnerOnly => 'Tylko właściciel';

  @override
  String get permLockedReason =>
      'Tylko właściciel konta może zmienić to pozwolenie.';

  @override
  String get permSearchEmpty =>
      'Żadne pozwolenie nie pasuje do twojego przeszukania.';

  @override
  String get permConfirmTitle => 'Dasz mi to pozwolenie?';

  @override
  String permConfirmBody(String name) {
    return 'Zawiadomienie${name}Zapewnia dostęp do pieniędzy lub do zarządzania innymi administracjami. Jesteś pewien?';
  }

  @override
  String get permConfirmYes => 'Tak, daj to.';

  @override
  String permGroupAllLocked(int locked) {
    return '$locked tylko właściciel';
  }

  @override
  String get permDifferentScope =>
      'Zezwolenie to istnieje już dla tego administratora w innym obszarze. Najpierw ją usuń.';

  @override
  String get permStateOnOwnerOnly => 'Włączony · tylko właściciel';

  @override
  String get idVerificationTitle => 'Weryfikacja tożsamości';

  @override
  String get idVerificationNone => 'Nieprzedłożone';

  @override
  String get idVerificationNoneSubtitle =>
      'Zrób zdjęcie swojego dowodu i wyślij go.';

  @override
  String get idVerificationPending => 'W trakcie przeglądu';

  @override
  String get idVerificationPendingSubtitle => 'Przeanalizuj swoją prośbę.';

  @override
  String get idVerificationVerified => 'Zweryfikowane';

  @override
  String get idVerificationVerifiedSubtitle => 'Twoje konto jest zweryfikowane';

  @override
  String get idVerificationRejected => 'Odrzucone';

  @override
  String idVerificationRejectedReason(String reason) {
    return 'Odrzucone: $reason';
  }

  @override
  String get idVerificationSheetIntro =>
      'Zrób zdjęcie swojego krajowego identyfikatora, a twoje konto zostanie zweryfikowane.';

  @override
  String get idVerificationPickPhoto => 'Fotografuj identyfikator';

  @override
  String get idVerificationRetakePhoto => 'Odtwarzaj zdjęcie';

  @override
  String get idVerificationPrivacy =>
      'Tylko zespół administracyjny może zobaczyć zdjęcie';

  @override
  String get idVerificationSubmit => 'Wyślij zapytanie';

  @override
  String get idVerificationSuccessTitle => 'Otrzymany wniosek';

  @override
  String get idVerificationSuccessBody =>
      'Przejrzymy zdjęcie i oddzwonimy do ciebie.';

  @override
  String get idVerificationAlreadyPending =>
      'Masz już wniosek w trakcie przeglądu';

  @override
  String get idVerificationAlreadyVerified =>
      'Twoje konto jest już zweryfikowane.';

  @override
  String get idVerificationSubmitFailed =>
      'Prośba nie przeszła. Spróbuj jeszcze raz';

  @override
  String get idVerificationUnsupportedType =>
      'Ten typ pliku nie jest obsługiwany. Wybierz zdjęcie';

  @override
  String get idVerificationTooLarge =>
      'Plik jest zbyt duży. Musi być 10 MB lub mniej';

  @override
  String get workRequestsTabApplications => 'Wnioski';

  @override
  String get workRequestsTabIdVerifications => 'Weryfikacja tożsamości';

  @override
  String get idVerificationsEmpty => 'Brak wniosków o weryfikację';

  @override
  String get idVerificationRejectReasonHint => 'Napisz tu powód odrzucenia.';

  @override
  String get idVerificationReasonShownToCustomer => 'Klient zobaczy ten powód';

  @override
  String get driverNotOperational =>
      'Twoje konto nie może teraz dokonywać dostaw. Skontaktuj się ze wsparciem.';

  @override
  String get rolesMatrixTitle => 'Role i uprawnienia';

  @override
  String get rolesMatrixIntro =>
      'Właściciel ma każde pozwolenie. Inni administratorzy posiadają domyślny zestaw dla własnego poziomu w obrębie własnego regionu i branch. plus niezależnie od tego, kto jest właścicielem lub jego nadzorcą grantów. Domyślne różnice między poziomami: admin wsi otrzymuje zamówienia w swojej miejscowości, centrum lub zarządzają administracją zestaw operacyjny, więc domyślna kolumna jest dla własnego poziomu. Zaprzeczenie właściciela usuwa pozwolenie nawet wtedy, gdy wartość domyślna go daje, a dotacja nie oczyszcza zaprzeczenia. Serwer wymusza to wszystko; ta strona pokazuje tylko to.';

  @override
  String get rolesMatrixColPermission => 'Zezwolenie';

  @override
  String get rolesMatrixColOwner => 'Właściciel';

  @override
  String get rolesMatrixColAdmin => 'Domyślnie dla Twojego poziomu';

  @override
  String get rolesMatrixColGrant => 'Kto może to przyznać?';

  @override
  String get rolesMatrixColYouHold => 'Trzymaj się.';

  @override
  String get rolesMatrixYouHoldYes => 'Tak.';

  @override
  String get rolesMatrixYouHoldNo => 'Nie.';

  @override
  String get rolesMatrixYouHoldFailed =>
      'Twoje własne uprawnienia nie mogły być odczytane, więc kolumna pokazująca to, co trzymasz jest hiddenem.';

  @override
  String get permissionReachMemberChanged =>
      'Członek zmienił się, gdy to było otwarte, więc nic się nie zmieniło. Otwórz go jeszcze raz dla członka, którego masz na myśli.';

  @override
  String get permissionReachReplaceEverywhere =>
      'Niniejsze zezwolenie ma obecnie zastosowanie wszędzie. Dodanie regionu zastępuje to: admin trzyma go tylko w tym regionie, nie wszędzie.';

  @override
  String get permissionReachReplaceFailedRestored =>
      'Obwód grantu upadł, więc wszędzie granty zostały odłożone z powrotem. Nic się nie zmieniło.';

  @override
  String get permissionReachReplaceFailedLost =>
      'Dotacja regionalna nie powiodła się, a dotacja wszędzie nie mogła zostać zwrócona. Ten admin stracił uprawnienia; daj go jeszcze raz.';

  @override
  String get permissionReachChanged =>
      'Te granty się zmieniły, więc nic nie zostało usunięte. Sprawdź listę i potwierdź ponownie.';

  @override
  String get rolesMatrixYes => 'Tak.';

  @override
  String get rolesMatrixIfGranted => 'Tylko w przypadku przyznania';

  @override
  String get rolesMatrixOwnerOnly => 'Wyłącznie właściciel';

  @override
  String get rolesMatrixOwnerOrSupervisor => 'Właściciel lub nadzorca';

  @override
  String get rolesMatrixLoadFailed =>
      'Nie można wczytać tabeli uprawnień. Spróbuj jeszcze raz.';

  @override
  String get extraRolesTitle => 'Dodatkowe role aplikacji';

  @override
  String get extraRoleMerchant => 'Sprzedawca';

  @override
  String get extraRoleDriver => 'Kierowca';

  @override
  String get extraRoleDelivery => 'Kurier dostawy';

  @override
  String get extraRoleProvider => 'Sprzedawca (usługi)';

  @override
  String get extraRoleRemoveTitle => 'Usunąć tę rolkę?';

  @override
  String get extraRoleRemoveBody =>
      'Członek nie będzie już w stanie przejść do tej kwestii.';

  @override
  String get extraRoleAdded => 'Dodana rola';

  @override
  String get extraRoleRemoved => 'Usunięta rola';

  @override
  String get extraRoleRemoveConfirm => 'Usuń';

  @override
  String get permAdminCreateNotGranted =>
      'Właściciel musi dać ci pozwolenie na stworzenie najpierw adminsów.';

  @override
  String get capEditorOpen => 'Role i możliwości';

  @override
  String get capEditorTitle => 'Role i możliwości';

  @override
  String get capEditorRolesTitle => 'Role';

  @override
  String get capEditorCapsTitle => 'Możliwości';

  @override
  String get capEditorDefaultNote =>
      'Możliwości, które pochodzą z roli admin domyślnie są wyświetlane jako na i nie można wyłączyć tutaj.';

  @override
  String get capEditorNotAdmin =>
      'Ten członek nie jest jeszcze administratorem. Najpierw zrób z nich admina, a potem udziel im Kapabilii.';

  @override
  String get capEditorNoAccess =>
      'Nie możesz zobaczyć tego członka Capabilities.';

  @override
  String get capEditorLoadFailedTitle =>
      'Nie można określić możliwości obciążenia';

  @override
  String get capEditorLoadFailedBody =>
      'Sprawdź połączenie i spróbuj ponownie.';

  @override
  String capEditorScopeArea(String area) {
    return 'Zmiany mają zastosowanie do: $area';
  }

  @override
  String get capEditorScopeAll => 'Zmiany mają zastosowanie wszędzie';

  @override
  String capEditorSave(int count) {
    return 'Zapisz zmiany ($count)';
  }

  @override
  String get capEditorSaveNone => 'Brak zmian';

  @override
  String get capEditorDiscard => 'Wyrzucić';

  @override
  String get capEditorSaved => 'Aktualizacja możliwości';

  @override
  String capEditorPartial(int failed, int total) {
    return '$failed z $total zmian zostało odrzuconych. Reszta została zapisana.';
  }

  @override
  String capEditorPending(int count) {
    return '$count niezapisany';
  }

  @override
  String get capEditorLeaveTitle => 'Odejść bez oszczędzania?';

  @override
  String get capEditorLeaveBody => 'Twoje niezapisane zmiany będą stracone.';

  @override
  String get capEditorLeaveYes => 'Wyjdź.';

  @override
  String get capEditorStateDefault => 'Domyślnie';

  @override
  String get storeShareTitle => 'Podziel się sklepem';

  @override
  String get storeShareScan => 'Przeskanuj kod, aby otworzyć sklep w Delwaqty';

  @override
  String get storeShareCopyLink => 'Kopiuj odnośnik';

  @override
  String get storeShareCopied => 'Powiązanie skopiowane';

  @override
  String get acceptDeliveries => 'Akceptuj dostawy';

  @override
  String get acceptingDeliveries => 'Akceptujesz nowe dostawy.';

  @override
  String get notAcceptingDeliveries => 'Nie akceptujesz nowych dostaw.';

  @override
  String get driverApplicationTitle => 'Wniosek o kierowcę';

  @override
  String get plateOnRegistration => 'Tablica rejestracyjna';

  @override
  String get plateOnProfile => 'Płyta na profilu';

  @override
  String get plateMismatch =>
      'Płyta na profilu nie pasuje do zdjęcia rejestracyjnego';

  @override
  String get duplicateIdentityBanner => 'Możliwy duplikat kuriera';

  @override
  String get duplicatePhoneMatches => 'Inny kurier ma ten sam numer telefonu.';

  @override
  String get duplicateNationalIdMatches =>
      'Inny kurier ma ten sam krajowy identyfikator.';

  @override
  String get identityReviewTitle => 'Tożsamość przeglądu';

  @override
  String get nationalIdHint => '14 cyfr, napisanych ze zdjęcia';

  @override
  String get nationalIdInvalid => 'Krajowy identyfikator musi wynosić 14 cyfr.';

  @override
  String get nationalIdRequired =>
      'Zarejestruj krajowy numer identyfikacyjny przed zatwierdzeniem';

  @override
  String get identityDocumentMissing => 'Brak dokumentu tożsamości w pliku';

  @override
  String get duplicateNationalId =>
      'Ten krajowy dowód należy już do innego kuriera.';

  @override
  String get duplicateIdentity =>
      'Inny kurier ma już ten telefon lub krajowy dowód tożsamości.';

  @override
  String get identityOnFile => 'Dokument tożsamości';

  @override
  String get identityGraceUntil => 'Znaki identyfikacyjne do czasu';

  @override
  String get identitySuspended =>
      'Nowe oferty są zatrzymywane do czasu zatwierdzenia tożsamości';

  @override
  String get backgroundCheckTitle => 'Kontrola w tle';

  @override
  String get backgroundCheckNotChecked => 'Niesprawdzone';

  @override
  String get backgroundCheckInProgress => 'W toku';

  @override
  String get backgroundCheckClean => 'Sprawdzone - jasne';

  @override
  String get backgroundCheckNotClean => 'Sprawdzone - niejasne';

  @override
  String get backgroundCheckRecord => 'Sprawdzanie tła zapisu';

  @override
  String get backgroundCheckStatus => 'Wynik';

  @override
  String get backgroundCheckNote => 'Uwaga';

  @override
  String get backgroundNoteMissing =>
      'Do sprawdzenia tła wymagana jest notatka';

  @override
  String get rejectReasonMissing => 'Powód jest wymagany, aby odrzucić';

  @override
  String get insuranceExpires => 'Wygasa';

  @override
  String get insuranceExpired => 'Ubezpieczenie wygasło';

  @override
  String get readyToApproveHint => 'Brak wymaganych dokumentów.';

  @override
  String get activeVehicleRequired => 'Wymagany jest pojazd aktywny';

  @override
  String get driverNotFound => 'Nie znaleziono kuriera.';

  @override
  String get noPermission => 'Nie masz na to pozwolenia.';

  @override
  String get backgroundStatusInvalid =>
      'Wybierz poprawny wynik sprawdzania tła';

  @override
  String get notRecorded => 'Niezapisane';

  @override
  String get rereviewRequired => 'Ponowna ocena potrzeb';

  @override
  String get expiryRequired =>
      'Ustaw termin ważności dokumentu przed zatwierdzeniem';

  @override
  String get plateShared => 'Ta płyta jest również na innym pojeździe kuriera';

  @override
  String get documentExpiryMissing => 'Brak zestawu do ważności';

  @override
  String get offersOnHold =>
      'Dodaj numer telefonu lub odnowij dokument, aby włączyć oferty';

  @override
  String get addPhoneNumber => 'Dodaj numer telefonu';

  @override
  String get renewDocument => 'Odnowienie dokumentu';

  @override
  String get setExpiryDate => 'Ustaw termin ważności';

  @override
  String get missingDocuments => 'Brakujące dokumenty';

  @override
  String homeMoreCategories(int count) {
    return '+$count';
  }

  @override
  String get customerRefusedAction => 'Klient odmówił dostawy';

  @override
  String get customerRefusedTitle => 'Klient odmówił dostawy';

  @override
  String get customerRefusedBody =>
      'Klient nie przyjmie zamówienia. Opłata za dostawę zostaje u nich, reszta jest nieskazitelna, a platforma płaci za dostawę.';

  @override
  String get customerRefusedNoteHint => 'Uwaga (opcjonalnie, do 300 znaków)';

  @override
  String get customerRefusedRecorded =>
      'Zapisuj. Opłata za dostawę jest liczona dla Ciebie i platforma płaci.';

  @override
  String get customerRefusedAlready =>
      'Odmowa ta została już zgłoszona. Nic innego nie zostało zrobione.';

  @override
  String get customerRefusedFeeHeld =>
      'Zgłoszono. Opłata za dostawę jest utrzymywana w oczekiwaniu na decyzję, więc nie jest ona policzona dla Ciebie jeszcze.';

  @override
  String get customerRefusedDeliveryProven =>
      'Klient skanował kod dostawy, więc zamówienie liczy się jako dostarczone. Odmowa nie może zostać zgłoszona.';

  @override
  String get customerRefusedFailed =>
      'Nie można nagrać odmownego. Spróbuj jeszcze raz.';

  @override
  String get insInsuranceIsStoppedRightNow =>
      'Ubezpieczenie zostało natychmiast zatrzymane.';

  @override
  String get insTheAmountIsNotValid => 'Kwota nie jest ważna.';

  @override
  String get insAddTheTransferScreenshotFirst =>
      'Dodaj najpierw zrzut ekranu transferu.';

  @override
  String get insTheTransferImageWasNot =>
      'Obraz transferu nie został zaakceptowany. Prześlij to jeszcze raz.';

  @override
  String get insTheAmountIsBelowThe =>
      'Kwota ta jest niższa od minimalnego ubezpieczenia.';

  @override
  String get insYouHaveTooManyTop =>
      'Masz zbyt wiele próśb o dopełnienie jeszcze pod przeglądem. Poczekaj, aż skończą.';

  @override
  String get insThereIsNoFreeBalance => 'Nie ma wolnej równowagi.';

  @override
  String get insYouAlreadyHaveASettlement =>
      'Masz już wniosek o rozliczenie w trakcie przeglądu.';

  @override
  String get insEnterTheAccountNumberThe =>
      'Wpisz numer konta, na który powinny pójść pieniądze.';

  @override
  String get insTheTimeYouPickedHas => 'Czas, który wybrałeś już minął.';

  @override
  String get insTheHalfHourForEditing => 'Kończy się pół godziny edycji.';

  @override
  String get insThisOrderHasNoCaptain =>
      'To zamówienie nie ma jeszcze kuriera.';

  @override
  String get insThisOrderIsInsideA =>
      'To zamówienie jest w torbie. Zaakceptuj to ze scenariusza partii.';

  @override
  String get insNotAMerchant => 'To konto nie jest kupcem.';

  @override
  String get insNotACaptain => 'To konto nie jest kurierem.';

  @override
  String get insTheOrderChangedRefreshThe =>
      'Zamówienie się zmieniło. Odśwież scenariusz.';

  @override
  String get insSomethingWentWrongTryAgain =>
      'Coś poszło nie tak. Spróbuj jeszcze raz.';

  @override
  String get insCaptain => 'Kapitanie.';

  @override
  String get insMerchant => 'Sprzedawca';

  @override
  String get insCancel => 'Anuluj';

  @override
  String get insConfirm => 'Potwierdź';

  @override
  String get insInsuranceManagement => 'Zarządzanie ubezpieczeniami';

  @override
  String get insTryAgain => 'Spróbuj jeszcze raz';

  @override
  String get insInsuranceIsOn => 'Ubezpieczenie jest włączone';

  @override
  String get insStoppedBalancesStillOut =>
      'Ubezpieczenie jest zatrzymane (salda można nadal wypłacić w ramach rozliczenia)';

  @override
  String insCaptainsMoneyEgpMerchantsMoney(String p1, String p2) {
    return 'Captainspresentation money: $p1 EGP · MerchantsbehaveyMoney: $p2 EGP';
  }

  @override
  String get insTopUpRequests => 'Prośby o podłączenie do góry';

  @override
  String get insOnlyTheOwnerCanApprove =>
      'Tylko właściciel może zatwierdzić top @-@ up.';

  @override
  String insPartyLine(String p1, String p2, String p3) {
    return '$p1: $p2 · $p3 EGP';
  }

  @override
  String insReferenceNumber(String p1) {
    return 'Numer referencyjny: $p1';
  }

  @override
  String get insTopUpApproved => 'Zatwierdzone.';

  @override
  String get insRejectTopUp => 'Wycofaj górną część';

  @override
  String get insReason => 'Powód';

  @override
  String get insTopUpRejected => 'Odrzucone.';

  @override
  String get insSettlementRequests => 'Wnioski o rozliczenie';

  @override
  String insAccountRequestedTime(String p1, String p2) {
    return 'Konto: $p1\nŻądany czas: $p2';
  }

  @override
  String get insApproveSettlement => 'Zatwierdź rozliczenie';

  @override
  String get insTransferTimeForExampleToday =>
      'Czas przelewu (na przykład: dziś po popołudniowej modlitwie)';

  @override
  String get insSettlementApproved => 'Rozliczenie zatwierdzone.';

  @override
  String get insPostponeSettlement => 'Odrocz rozliczenie';

  @override
  String get insReasonForPostponing => 'Powód odroczenia';

  @override
  String get insSettlementPostponed => 'Rozliczenie odroczone.';

  @override
  String get insTransfersWaiting => 'Transfery oczekujące';

  @override
  String insAccountPromisedTime(String p1, String p2) {
    return 'Konto: $p1\nObiecany czas: $p2';
  }

  @override
  String get insTransferRecorded => 'Transfer record. d';

  @override
  String get insRejectTransfer => 'Odrzucenie transferu';

  @override
  String get insTransferRejected => 'Transfer odrzucony.';

  @override
  String get insOrdersWithoutFullCover14 =>
      'Zamówienia bez pełnego pokrycia (14 dni)';

  @override
  String insOrdersShortByEgp(String p1, String p2) {
    return '$p1 zamówienia · krótkie o $p2 EGP';
  }

  @override
  String get insCaptainInsurance => 'Ubezpieczenie kuriera';

  @override
  String get insShopInsurance => 'Ubezpieczenie sklepu';

  @override
  String get insInsurance => 'Ubezpieczenie';

  @override
  String insBalanceEgp(String p1) {
    return 'Równowaga $p1 EGP';
  }

  @override
  String insStoppedYourBalanceIsEgp(String p1) {
    return 'Zatrzymać się. Twoja równowaga jest $p1 EGP i można go wycofać';
  }

  @override
  String insMoneyEgp(String p1) {
    return '$p1 EGP';
  }

  @override
  String get insTopUp => 'Top- up';

  @override
  String get insWithdrawal => 'Wycofanie';

  @override
  String get insHeldForAnOrder => 'Posiadane na zlecenie';

  @override
  String get insHoldReleased => 'Wstrzymać zwolnienie';

  @override
  String get insGuaranteePaidToTheMerchant => 'Gwarancja wypłacona kupującemu';

  @override
  String get insRefundToACustomer => 'Zwrot do klienta';

  @override
  String get insSettlement => 'Rozliczenie';

  @override
  String get insUnderReview => 'W trakcie przeglądu';

  @override
  String get insApproved => 'Zatwierdzone';

  @override
  String get insRejected => 'Odrzucone';

  @override
  String get insTransferred => 'Przeniesiony';

  @override
  String get insPostponed => 'Odkładane';

  @override
  String get insEnterAValidAmount => 'Wprowadź poprawną kwotę.';

  @override
  String get insAttachTheTransferImageFirst =>
      'Najpierw załącz obraz transferu.';

  @override
  String get insTheTopUpRequestWas =>
      'Prośba o uzupełnienie została wysłuchana. Po przejrzeniu równowagi idzie w górę.';

  @override
  String get insSettlementRequestTitle => 'Wniosek o rozliczenie';

  @override
  String insAmountLine(String p1) {
    return 'Kwota: $p1';
  }

  @override
  String get insAccountNumberForTheTransfer => 'Numer rachunku dla transferu';

  @override
  String get insNow => 'Teraz.';

  @override
  String get insTomorrow => 'Jutro';

  @override
  String get insAnotherDay => 'Kolejny dzień.';

  @override
  String get insContinue => 'Kontynuuj';

  @override
  String get insConfirmTheNumber => 'Potwierdź numer';

  @override
  String insTheMoneyWillBeSent(String p1) {
    return 'Pieniądze zostaną wysłane dokładnie do tego numeru:\n$p1\nCzy to prawda?';
  }

  @override
  String get insFinalConfirmation => 'Ostateczne potwierdzenie';

  @override
  String insYouAreAskingToSettle(String p1) {
    return 'Prosisz o rozliczenie $p1. Po przelewie masz okres karencji na ponowne doładowanie, w przeciwnym razie konto zostanie zatrzymane.';
  }

  @override
  String get insTheSettlementRequestWasSent =>
      'Wniosek o rozliczenie został wysłany. Możesz edytować numer w ciągu pół godziny.';

  @override
  String get insNo => 'Nie.';

  @override
  String get insYes => 'Tak.';

  @override
  String get insEditAccountNumber => 'Edytuj numer konta';

  @override
  String get insSave => 'Zapisz';

  @override
  String get insTheNumberWasUpdated => 'Numer został zaktualizowany.';

  @override
  String get insThisServiceIsNotAvailable =>
      'Usługa ta nie jest teraz dostępna.';

  @override
  String get insStoppedBanner =>
      'Ubezpieczenie zostało natychmiast zatrzymane. Twoje pieniądze są bezpieczne i możesz poprosić o ugodę, aby je wycofać. Nie ma nowej okładki, dopóki nie zacznie działać ponownie.';

  @override
  String get insInsuranceBalance => 'Saldo ubezpieczeniowe';

  @override
  String insHeldForActiveOrders(String p1) {
    return 'Posiadane dla aktywnych zamówień: $p1';
  }

  @override
  String insFreeForNewOrders(String p1) {
    return 'Darmowe dla nowych zamówień: $p1';
  }

  @override
  String insMinimum(String p1) {
    return 'Minimum: $p1';
  }

  @override
  String get insBelowMinimumCaptain =>
      'Waga jest poniżej minimum. Dopełnij, aby przyjmować zamówienia gotówkowe.';

  @override
  String get insBelowMinimumMerchant =>
      'Waga jest poniżej minimum. Dopełnij, żeby utrzymać ubezpieczenie.';

  @override
  String get insAfterTheLastSettlementThe =>
      'Po ostatnim rozliczeniu okres karencji na doładowanie minął. Doładuj do minimum.';

  @override
  String get insTopUpInsurance => 'Uzupełniające ubezpieczenie';

  @override
  String get insInstapay => 'InstaPay';

  @override
  String get insVodafoneCash => 'Vodafone Cash';

  @override
  String get insSendTheAmountToOne =>
      'Wyślij kwotę na jedno z tych kont i wgraj screenshot transferu. Równowaga wzrasta po recenzji właściciela.';

  @override
  String get insAmountEgp => 'Kwota (EGP)';

  @override
  String get insReferenceNumberOptional => 'Numer referencyjny (opcjonalnie)';

  @override
  String get insAddTheTransferScreenshot => 'Dodaj zrzut ekranu transferu';

  @override
  String insScreenshotAdded(String p1) {
    return 'Zrzut ekranu dodany: $p1';
  }

  @override
  String get insSendTheTopUpRequest => 'Wyślij wniosek o dopełnienie';

  @override
  String get insWithdrawBalance => 'Wycofaj saldo';

  @override
  String get insYouCanRequestASettlement =>
      'Możesz poprosić o rozliczenie wolnego salda. Właściciel je przegląda i ustala czas przelewu.';

  @override
  String get insRequestASettlement => 'Poproś o rozliczenie';

  @override
  String insSettlementRequestAmount(String p1) {
    return 'Wniosek o rozliczenie $p1';
  }

  @override
  String get insEditTheNumber => 'Edytuj numer';

  @override
  String get insTransfers => 'Transfery';

  @override
  String get insOrdersDeliveredToYouWithout =>
      'Zamówienia dostarczone bez pełnego pokrycia';

  @override
  String insShortBy(String p1) {
    return 'Brakuje $p1';
  }

  @override
  String insFromGoodsValue(String p1, String p2) {
    return 'Od $p1 · $p2';
  }

  @override
  String get insActivity => 'Działalność';

  @override
  String get insNoActivityYet => 'Jeszcze nie było aktywności.';

  @override
  String get insAcceptedTheShortfallIsOn =>
      'Przyjęłam. Brak jest na tobie, jeśli kurier dostarczy mniej.';

  @override
  String get insCaptainCoverIncomplete =>
      'Ubezpieczenie kurierów nie obejmuje całego zamówienia';

  @override
  String insCoverLine(String p1, String p2, String p3) {
    return 'Pokrywa $p1 z $p2 EGP. Brakuje $p3 EGP.';
  }

  @override
  String get insYouAcceptedThisDifference => 'Zaakceptowałaś tę różnicę.';

  @override
  String get insAcceptAndCarryTheDifference => 'Zaakceptuj i ponieś różnicę';

  @override
  String pswitchTurnOnQuestion(String p1) {
    return 'Włącz $p1?';
  }

  @override
  String pswitchStopQuestion(String p1) {
    return 'Zatrzymać $p1?';
  }

  @override
  String get pswitchReasonRequired => 'Powód (wymagany)';

  @override
  String get pswitchTurnOnAction => 'Włącz';

  @override
  String get pswitchStopAction => 'Zatrzymaj';

  @override
  String pswitchCaptainsHoldEgp(String p1, String p2) {
    return '$p1 Kapitanowie trzymają $p2 EGP';
  }

  @override
  String pswitchMerchantsHoldEgp(String p1, String p2) {
    return '$p1 Handlarze trzymają $p2 EGP';
  }

  @override
  String get pswitchPeopleStillHoldMoneyInside =>
      'Ludzie wciąż trzymają pieniądze w tej służbie.';

  @override
  String pswitchIfYouStopItTheir(String p1) {
    return '$p1\n\nJeśli zatrzymasz to: ich portfel znika z aplikacji i nie ma uzupełniania lub nowe pokrycie. Ich pieniądze nie są dotknięte, a każdy z nich może jeszcze otworzyć swój portfel, poprosić o ugodę i wycofać ich bilans.\n\nKontynuować?';
  }

  @override
  String get pswitchNoKeepItRunning => 'Nie, nie przestawaj.';

  @override
  String pswitchStopNamed(String p1) {
    return 'Zatrzymaj $p1';
  }

  @override
  String pswitchTurnedOnDone(String p1) {
    return '$p1 włączone';
  }

  @override
  String pswitchStoppedDone(String p1) {
    return '$p1 przerwane';
  }

  @override
  String get pswitchNothingChangedTryAgain =>
      'Nic się nie zmieniło. Spróbuj jeszcze raz.';

  @override
  String pswitchLastChange(String p1, String p2) {
    return 'Ostatnia zmiana: $p1, $p2';
  }

  @override
  String get pswitchPlatformSwitches => 'Przełączniki platformowe';

  @override
  String get pswitchRefresh => 'Odśwież';

  @override
  String get pswitchCouldNotLoadTheSwitches =>
      'Nie można wczytać przełączników';

  @override
  String get pswitchOn => 'On';

  @override
  String get pswitchStopped => 'Zatrzymany';

  @override
  String pswitchWhenOn(String p1) {
    return 'Kiedy on: $p1';
  }

  @override
  String pswitchWhenStopped(String p1) {
    return 'Po zatrzymaniu: $p1';
  }

  @override
  String pswitchMoneyHeldRightNowEgp(String p1, String p2) {
    return 'Pieniądze są teraz przechowywane: $p1 EGP w $p2 rachunki';
  }

  @override
  String get denialCardTitle => 'Odmawiane uprawnienia';

  @override
  String get denialCardEmpty => 'Nie odmówiono zgody temu administratorowi.';

  @override
  String get denialDeny => 'Odmów pozwolenia';

  @override
  String get denialDenyTitle => 'Odmów pozwolenia';

  @override
  String get denialDenied => 'Pozwolenie zaprzeczone.';

  @override
  String get denialLift => 'Podnieść';

  @override
  String get denialLiftTitle => 'Podnieś zaprzeczenie';

  @override
  String denialLiftBody(String permission) {
    return 'Zaprzeczenie $permission bo ten admin będzie żywy. Kontynuować?';
  }

  @override
  String get denialLifted => 'Zaprzeczam.';

  @override
  String get denialReasonLabel => 'Uzasadnienie';

  @override
  String get denialReasonHelper =>
      'Napisz dlaczego, aby decyzja mogła być zrozumiana później';

  @override
  String get denialPermissionLabel => 'Zezwolenie';

  @override
  String get denialReplaced =>
      'Nowsze zaprzeczenie istnieje dla tego samego prawa. Przejrzyj to i podnieś ponownie.';

  @override
  String get denialNotIdentified =>
      'Wypieranie się, które podnosisz, nie jest zidentyfikowane. Otwórz ekran jeszcze raz.';

  @override
  String get denialOwnerCannotBeDenied =>
      'Nie można odmówić pozwolenia właścicielowi.';

  @override
  String get denialUnknownPermission => 'To pozwolenie nie istnieje.';

  @override
  String get appointmentCardTitle => 'Prawa do mianowania';

  @override
  String get appointmentCardEmpty => 'Ten admin nie ma prawa do umawiania się.';

  @override
  String get appointmentGrant => 'Przyznaj prawo';

  @override
  String get appointmentGrantTitle => 'Przyznanie prawa do mianowania';

  @override
  String get appointmentGranted => 'Dobrze powiedziane.';

  @override
  String get appointmentRevokePathMissing =>
      'Serwer ten nie może przyjąć jeszcze umówionego spotkania, więc przyznanie go byłoby nieodwracalne. Najpierw uaktualnij serwer.';

  @override
  String get appointmentRevoke => 'Cofnij';

  @override
  String get appointmentRevokeTitle => 'Odrodzenie prawa do umówienia się';

  @override
  String appointmentRevokeBody(String permission, String region) {
    return 'Prawo do $permission zamiast $region zostanie wycofany z tej administracji. Kontynuować?';
  }

  @override
  String get appointmentRevoked => 'W porządku, odwołano.';

  @override
  String get appointmentAllRegions => 'Każdy region';

  @override
  String get appointmentUnknownRegion => 'Nieznany region';

  @override
  String get appointmentGrantChanged =>
      'Ten grant został zastąpiony, odkąd go otworzyłeś. Lista została odświeżona; sprawdź ją przed odwołaniem ponownie.';

  @override
  String get ownerCheckFailed =>
      'Nie można sprawdzić, czy jest to konto właściciela.';

  @override
  String get appointmentChooseRegion => 'Wybierz region';

  @override
  String get appointmentRightLabel => 'Racja.';

  @override
  String get appointmentNoSuchRight => 'To prawo już minęło.';

  @override
  String get posCustomersTitle => 'Klienci i zadłużenie';

  @override
  String get posCustomersEmpty =>
      'Jeszcze nie ma klientów. Dodaj pierwszą belową.';

  @override
  String get posCustomersSearchHint => 'Szukaj po nazwisku lub telefonie';

  @override
  String get posCustomerNew => 'Nowy klient';

  @override
  String get posCustomerSaved => 'Zapisane przez klienta';

  @override
  String get posCustomerOwes => 'Owce';

  @override
  String get posCustomerTotalOutstanding => 'Ogółem niespłacone';

  @override
  String get posDebtLedgerTitle => 'Działalność związana z rachunkiem';

  @override
  String get posDebtEmpty => 'Brak aktywności na tym koncie';

  @override
  String get posDebtCharge => 'Na kredyt';

  @override
  String get posDebtPayment => 'Płatność';

  @override
  String get posDebtReversal => 'Odwrócone';

  @override
  String get posCustomerErrorGeneric =>
      'Nie można wczytać klientów. Spróbuj jeszcze raz.';

  @override
  String get posCustomerErrorSave =>
      'Nie można zapisać klienta. Spróbuj jeszcze raz.';

  @override
  String get posCustomerErrorNoShop =>
      'Żaden sklep nie jest powiązany z twoim rachunkiem.';

  @override
  String get posCustomerErrorForbidden =>
      'Ekran klientów i długów jest dla właściciela sklepu.';

  @override
  String payoutErrorOverRequestLimit(String amount) {
    return 'Żądanie wypłaty może być co najwyżej $amount.';
  }

  @override
  String payoutErrorOverDailyLimit(String limit, String remaining) {
    return 'Wypłaty Todayhavesa by minęły $limit. Masz $remaining Wyszedł dzisiaj.';
  }

  @override
  String adminPayoutCapsLine(String perRequest, String perDay) {
    return 'Ograniczenie: $perRequest na wniosek, $perDay za dzień.';
  }

  @override
  String get supplyReceiptsTotalLabel => 'Ogółem otrzymane';

  @override
  String get supplyReceiptsTotalNote =>
      'Skomputeryzowane z paragonów w czasie odczytu nie jest przechowywane saldo';

  @override
  String get supplyReceiptsRangeToday => 'Dzisiaj';

  @override
  String get supplyReceiptsRangeMonth => 'W tym miesiącu';

  @override
  String get supplyReceiptsRangeAll => 'Wszystkie';

  @override
  String get supplyReceiptsFresh => 'Aktualny';

  @override
  String get supplyReceiptsStale => 'Nieaktualna';

  @override
  String supplyReceiptsLastSync(String when) {
    return 'Ostatni sync: $when';
  }

  @override
  String get supplyReceiptsSection => 'Przychody';

  @override
  String supplyReceiptsCount(int count) {
    return '$count wpływy';
  }

  @override
  String get supplyReceiptsEmptyTitle => 'Brak wpływów w tym okresie';

  @override
  String get supplyReceiptsEmptyBody =>
      'Nie otrzymano jeszcze żadnych pieniędzy w tym okresie. To nie znaczy, że nie było żadnej sprzedaży, tylko to, że nie zarejestrowano tu jeszcze żadnego paragonu.';

  @override
  String supplyReceiptsOrderRef(String ref) {
    return 'Spokój!$ref';
  }

  @override
  String supplyReceiptsInvoiceRef(String ref) {
    return 'Faktura #$ref';
  }

  @override
  String get supplyReceiptsNoReference => 'Brak odniesienia';

  @override
  String supplyReceiptsReference(String ref) {
    return 'Referencja: $ref';
  }

  @override
  String get supplyReceiptsWithCaptain => 'Nadal z kurierem.';

  @override
  String get supplyReceiptsCaptainTotal => 'Nadal z kurierem.';

  @override
  String get supplyReceiptsWithCaptainNote =>
      'Opłaty za dostawę jeszcze nie zapłacone kurierowi. Potwierdź, gdy im zapłacisz.';

  @override
  String get supplyReceiptsDriverHeading =>
      'Opłaty za dostawę nadal należne do Ciebie';

  @override
  String get supplyReceiptsDriverNote =>
      'Opłaty za dostawę nie zostały jeszcze zapłacone przez sklep. Potwierdź, gdy je otrzymasz.';

  @override
  String get supplyReceiptsMethodVodafoneCash => 'Vodafone Cash';

  @override
  String get supplyReceiptsTotalMixed =>
      'Okres ten obejmuje więcej niż jedną przyszłość, więc nie istnieje jedna całość.';

  @override
  String get supplyReceiptsRangeFailed =>
      'Nie można przeczytać tego periodyka receipts. column To nie to samo, co żadne przylot.';

  @override
  String get supplyReceiptsRefreshFailed =>
      'Ostatnie odświeżenie zawiodło. To, co widzisz, to ostatni udany odczyt.';

  @override
  String get supplyReceiptsAmountUnspecified => 'Nie podano';

  @override
  String get supplyReceiptsPayerCounter => 'Kasjer';

  @override
  String supplyReceiptsCaptainName(String name) {
    return 'Kapitanie. $name';
  }

  @override
  String get adminPayoutCapsUnknown =>
      'Limit wypłat nie mógł być odczytywany, więc limit na tym zatwierdzeniu jest nieznany.';

  @override
  String get reversalReasonRequired => 'Powód cofnięcia (wymagany)';

  @override
  String get reversalReasonHint =>
      'Co się zmieniło od czasu odmówienia? Jest to zapisane w audycie.';

  @override
  String get remittanceExtNoPendingRequest =>
      'W odniesieniu do tego obowiązku nie ma wniosku o przedłużenie terminu. Pokazuje najnowszy stan.';

  @override
  String get remittanceExtOverdueRefusal =>
      'Termin już minął, więc przedłużenie nie jest już możliwe. Daj kasę do sklepu tak szybko jak to możliwe.';

  @override
  String get remittanceExtAlreadyRequestedToday =>
      'Poprosiłeś o przedłużenie terminu. Jedna prośba za dzień.';

  @override
  String get remittanceExtNotFound =>
      'Ten obowiązek nie został znaleziony lub nie jest twój. Pokazuje najnowszy stan.';

  @override
  String get remittanceExtInvalidState =>
      'Obowiązek ten został zamknięty lub już zmieniony. Pokazuje najnowszy stan.';

  @override
  String get remittanceExtNotMerchant =>
      'Tylko konto właściciela sklepu może udzielić przedłużenia.';

  @override
  String get remittanceExtNotDriver =>
      'Tylko kurier może poprosić o przedłużenie.';

  @override
  String get remittanceExtUnauthenticated => 'Zaloguj się jeszcze raz.';

  @override
  String get remittanceExtFailed =>
      'Coś poszło nie tak i prośba nie została zrealizowana. Odwrót.';

  @override
  String remittanceDueOverdue(String due) {
    return 'Był $due i jest spóźniony';
  }

  @override
  String remittanceDueBy(String due) {
    return 'Przekazane przez $due';
  }

  @override
  String remittanceDueByMinutes(String due, int minutes) {
    return 'Przekazane przez $due · $minutes Pozostały minuty';
  }

  @override
  String get remittanceExtGrantConfirmTitle => 'Dać jeszcze jedną godzinę?';

  @override
  String get remittanceExtRequestConfirmTitle =>
      'Poprosić sklep o jeszcze jedną godzinę?';

  @override
  String get remittanceExtGrantConfirmBody =>
      'Kurier dostaje dodatkową godzinę za przekazanie gotówki. Nowy termin pokaże się tutaj, po tym jak to przyznasz.';

  @override
  String get remittanceExtRequestConfirmBody =>
      'Sklep decyduje, a termin nie porusza się bez jego zatwierdzenia. Jedna prośba za dzień i tylko przed upływem terminu.';

  @override
  String get remittanceExtGranted =>
      'Wydłużenie o godzinę. Nowy termin to termin.';

  @override
  String get remittanceExtRequestSent =>
      'Prośba wysłana do sklepu. Termin pozostaje taki, jaki jest, dopóki nie zostanie zaakceptowany.';

  @override
  String get remittanceObligationsLoadFailed =>
      'Nie można załadować zobowiązania przekazania gotówki.';

  @override
  String get remittanceCashWithCaptain => 'Gotówka wciąż z kurierem';

  @override
  String get remittanceCashToHandShop => 'Gotówka do przekazania do sklepu';

  @override
  String get remittanceCashMerchantHint =>
      'Kurier przekazuje pieniądze w ciągu dwóch godzin. Jeśli poprosi o jeszcze jedną godzinę, przyznasz ją tutaj przed upływem terminu.';

  @override
  String get remittanceCashDriverHint =>
      'Daj mi kasę w ciągu dwóch godzin. Jeśli potrzebujesz jeszcze jednej godziny, zapytaj sklep przed upływem terminu.';

  @override
  String remittanceCaptainName(String name) {
    return 'Kurier: $name';
  }

  @override
  String remittanceShopName(String name) {
    return 'Sklep: $name';
  }

  @override
  String get remittanceOverdueMerchant =>
      'Termin minął, więc nie jest możliwe przedłużenie. Kurier nie dostanie nowej pracy, dopóki nie przekaże gotówki.';

  @override
  String get remittanceOverdueDriver =>
      'Termin minął, więc nie jest możliwe przedłużenie. Daj kasę do sklepu, żeby znów wziąć pracę.';

  @override
  String get remittanceExtNotRequested =>
      'Kurier nie poprosił o przedłużenie tego obowiązku.';

  @override
  String get remittanceExtWaitingShop =>
      'Przedłużenie żądane; czeka na sklep. Termin pozostaje taki, jaki jest, dopóki nie zostanie zaakceptowany.';

  @override
  String get remittanceExtCaptainAsked =>
      'Kurier poprosił o jeszcze jedną godzinę.';

  @override
  String get remittanceExtGrantButton => 'Daj mi jeszcze godzinę.';

  @override
  String get remittanceExtRequestButton =>
      'Poproś sklep o jeszcze jedną godzinę.';

  @override
  String get remittanceQrTitle => 'Przekaż gotówkę kupcowi.';

  @override
  String get remittanceScanHint =>
      'Przeskanuj QR, który kupiec pokazuje po policzeniu kasy lub wpisz kod. Ten skan zamyka twoje zobowiązanie.';

  @override
  String get remittanceEnterCode => 'Kod przekazywania informacji';

  @override
  String get remittanceSuccess =>
      'Przekazana gotówka i obowiązek jest niedostępny.';

  @override
  String get remittanceTokenInvalid =>
      'Ten kod nie jest ważny. Poproś kupca, aby pokazał nowy QR';

  @override
  String get remittanceTokenExpired =>
      'Ta osoba z QR. Poproś kupca, żeby pokazał nowy.';

  @override
  String get remittanceNoObligations =>
      'Nie ma teraz obowiązku rozliczania się w gotówce.';

  @override
  String get remittanceAmountTooHigh =>
      'Kwota ta jest większa niż otwarty obowiązek. Zapamiętaj to z kupcem.';

  @override
  String get remittanceNotDriver => 'To konto nie jest rachunkiem kuriera.';

  @override
  String get remittanceMerchantTitle => 'Otrzymuj gotówkę od kuriera.';

  @override
  String get remittanceAmountHint =>
      'Policz gotówkę, którą dał kurier, wprowadź rzeczywistą kwotę, a potem pokaż mu QR do skanowania.';

  @override
  String get remittanceCreateQr => 'Utwórz przekaz QR';

  @override
  String get remittanceQrValidHint =>
      'QR jest ważny przez 10 minut i jest używany pojedynczo.';

  @override
  String get pickupQrTitle => 'Pickup QR dla sklepu';

  @override
  String get pickupQrShow => 'Pokaż pickup QR do sklepu';

  @override
  String get pickupQrCreate => 'Utwórz pickup QR';

  @override
  String get pickupQrHint =>
      'Pokaż ten QR sklepowi. Kasjer, lub kupca od kupca app, skanuje go i dostawy startuje.';

  @override
  String get pickupQrValidHint => 'QR jest ważny przez 5 minut i jednorazowo.';

  @override
  String get pickupQrNotReady =>
      'Zamówienie nie jest jeszcze gotowe do odbioru.';

  @override
  String get pickupQrNotYours => 'Ta przesyłka nie jest wam przydzielona.';

  @override
  String get pickupQrNoRide => 'Nie ma aktywnej dostawy do rozpoczęcia teraz.';

  @override
  String get pickupQrSuspended =>
      'Twoje konto jest teraz zawieszone, więc dostawa nie może się rozpocząć.';

  @override
  String get pickupQrUseCashierScan =>
      'W tym sklepie dostawa zaczyna się, gdy sklep skanuje swój odbiór QR, w kasjerze lub od kupca app. Pokaż QR sklepowi.';

  @override
  String get pickupQrOrderNotFound =>
      'Postanowienie o tej dostawie nie zostało sformułowane.';

  @override
  String pickupQrExpiresIn(String time) {
    return 'QR wygasa w $time';
  }

  @override
  String get pickupQrExpired => 'To QR. Stwórz nowy i pokaż go sklepowi.';

  @override
  String get pickupQrStarted => 'Dostawa się zaczęła.';

  @override
  String get merchantScanCaptainQr => 'Kurier skanowania QR';

  @override
  String get merchantScanCaptainQrTitle => 'Przeskanuj kurierów pickup QR';

  @override
  String get merchantScanCaptainQrAim =>
      'Wyceluj kamerę w QR na telefon kurierów.';

  @override
  String get merchantScanCaptainQrManual => 'Kod według kurierów QR';

  @override
  String get merchantPickupStarted =>
      'Dostawa się zaczęła. Zamówienie jest gotowe do wydania.';

  @override
  String get merchantPickupNotFound =>
      'To zamówienie nie należy do twoich klientów. Odśwież listę i spróbuj ponownie.';

  @override
  String get merchantPickupNotAllowed =>
      'To konto nie może wydawać zamówień kurierom w tym sklepie.';

  @override
  String get merchantPickupTokenInvalid =>
      'Ten QR nie jest ważny. Poproś kuriera, żeby pokazał nowy QR i przeskanował go ponownie.';

  @override
  String get merchantPickupTokenUsed =>
      'Ten QR był już używany. Odśwież listę, aby zobaczyć stan nakazów.';

  @override
  String get merchantPickupTokenExpired =>
      'To QR. Poproś kuriera, żeby pokazał nowy i zeskanował go od razu.';

  @override
  String get merchantPickupTokenOrderMismatch =>
      'Ten QR jest dla innego zleceniodawcy. Otwórz właściwą kolejność i skanuj jego kurierów QR';

  @override
  String get merchantPickupCaptainMismatch =>
      'Kurier pokazujący ten kod QR nie jest przypisany do tego zamówienia.';

  @override
  String get merchantPickupRideNotReady =>
      'Podróż kurierów nie może się teraz rozpocząć. Poczekaj, aż kurier przybędzie, a potem skanuj ponownie.';

  @override
  String get merchantPickupOrderNotReady =>
      'Zamówienie nie jest jeszcze gotowe do wydania. Najpierw zacznij je przygotowywać, a potem zeskanuj kod QR kuriera.';

  @override
  String get merchantPickupPriceNotAgreed =>
      'Kurier nie zaakceptował jeszcze ceny dostawy. Czekać na zgodę, potem skanować.';

  @override
  String get merchantPickupCaptainSuspended =>
      'Konto tego kuriera jest zawieszone, więc dostawa nie może się rozpocząć. Zamówienie zostaje u Ciebie.';

  @override
  String get merchantPickupUseCashier =>
      'Ten sklep zaczyna dostawy w kasie. Przeskanuj kurierów QR na zainstalowanym programie kasjerskim.';

  @override
  String get pharmacyLicenseTitle => 'Licencja farmaceutyczna';

  @override
  String get pharmacyLicenseOpen => 'Licencja farmaceutyczna';

  @override
  String get pharmacyLicenseIntro =>
      'Tylko apteka z zatwierdzonym dowodem licencji może sprzedawać leki lub korzystać z kasjera na to. Prześlij tutaj dowód licencji; aprobata otwiera bramę, a odrzucenie mówi dlaczego.';

  @override
  String get pharmacyLicenseStatusNone =>
      'Nie przedstawiono jeszcze żadnego dowodu.';

  @override
  String get pharmacyLicenseStatusSubmitted => 'W trakcie przeglądu';

  @override
  String get pharmacyLicenseStatusApproved => 'Zatwierdzone';

  @override
  String get pharmacyLicenseStatusRevoked => 'Odwołany';

  @override
  String get pharmacyLicenseStatusRejected =>
      'Odrzucony wniosek przedłożyć nowy dowód';

  @override
  String get pharmacyLicenseStatusExpired =>
      'Wygaszony wniosek o przedłożenie nowego dowodu';

  @override
  String get pharmacyLicenseStatusInactive =>
      'Zatwierdzenie nie obowiązuje w tej chwili. Przedstaw nowy dowód.';

  @override
  String get pharmacyLicenseNumber => 'Numer licencji';

  @override
  String pharmacyLicenseNumberValue(String number) {
    return 'Numer licencji: $number';
  }

  @override
  String pharmacyLicenseExpiresOn(String date) {
    return 'Wygasa $date';
  }

  @override
  String pharmacyLicenseReason(String reason) {
    return 'Uzasadnienie: $reason';
  }

  @override
  String get pharmacyLicensePickProof => 'Wybierz plik dowodu licencji';

  @override
  String get pharmacyLicensePickProofFirst =>
      'Wprowadź numer licencji i najpierw wybierz plik dowodowy';

  @override
  String get pharmacyLicenseSubmit => 'Przekazanie do przeglądu';

  @override
  String get pharmacyLicenseSubmitted => 'Dowód przedłożony do przeglądu';

  @override
  String get pharmacyLicenseSubmitConfirmTitle => 'Przegląd przed wysłaniem';

  @override
  String pharmacyLicenseSubmitConfirmFile(String file) {
    return 'Plik: $file';
  }

  @override
  String get pharmacyLicenseSubmitConfirmBody =>
      'Oni zostaną wysłani do ponownego rozpoznania. Na pewno?';

  @override
  String get pharmacyLicenseViewProof => 'Pokaż dowód';

  @override
  String get pharmacyLicenseInvalidNumber => 'Numer licencji jest za krótki.';

  @override
  String get pharmacyLicenseInvalidDocument =>
      'Plik dowodowy nie mógł zostać zaakceptowany';

  @override
  String get pharmacyLicenseProofTypeNotAllowed =>
      'Ten plik nie jest akceptowany — dowód musi być plikiem PDF lub obrazem (JPG, PNG lub WebP)';

  @override
  String get pharmacyLicenseProofTooBig =>
      'Plik jest większy niż 10 MB Wybierz mniejszy plik';

  @override
  String get pharmacyLicenseNotAllowed =>
      'Tylko właściciel sklepu może przedstawić dowód';

  @override
  String get pharmacyLicenseFailed => 'Coś poszło nie tak. Spróbuj jeszcze raz';

  @override
  String get pharmacyLicenseAdminTitle => 'Licencje na aptekę';

  @override
  String get pharmacyLicenseAdminNone => 'Nic w tej kolejce.';

  @override
  String get pharmacyLicenseAdminApprove => 'Zatwierdzenie';

  @override
  String get pharmacyLicenseAdminReject => 'Odrzuć';

  @override
  String get pharmacyLicenseAdminRevoke => 'Cofnij';

  @override
  String get pharmacyLicenseAdminReason => 'Uzasadnienie';

  @override
  String get pharmacyLicenseAdminReasonOptional => 'Powód (opcjonalnie)';

  @override
  String get pharmacyLicenseAdminExpiryOptional =>
      'Data ważności (opcjonalnie)';

  @override
  String get pharmacyLicenseAdminDone => 'Gotowe';

  @override
  String get pharmacyLicenseAdminNotAllowed =>
      'Nie możesz decydować o dowodach ze sklepu.';

  @override
  String get pharmacyLicenseAdminReasonRequired => 'Powód jest wymagany';

  @override
  String get pharmacyLicenseAdminInvalidExpiry => 'Termin ważności już minął.';

  @override
  String get pharmacyLicenseAdminAlreadyDecided =>
      'Ten dowód został już rozstrzygnięty.';

  @override
  String get pharmacyLicenseAdminNotSubmitted =>
      'Żaden dowód nie czeka na ten sklep.';

  @override
  String get pharmacyLicenseAdminNotApproved =>
      'Ta licencja nie jest zatwierdzona';

  @override
  String get pharmacyLicenseAdminFailed =>
      'Coś poszło nie tak. Spróbuj jeszcze raz';

  @override
  String get pharmacyLicenseAdminVersionChanged =>
      'Dowód zmienił się po tym, jak go zobaczyłeś.';

  @override
  String get typePharmacy => 'Apteka';

  @override
  String get typeJuiceShop => 'Sklep z sokami';

  @override
  String get typeFood => 'Przetwory spożywcze';

  @override
  String get typeGeneral => 'Magazyn ogólny';

  @override
  String get shopTypeRequestsTitle => 'Prośby o typ sklepu';

  @override
  String get shopTypeRequestsSubtitle =>
      'Sprzedawcy, którzy napisali swoją działalność ręką, czekając na decyzję typu';

  @override
  String get shopTypeCurrentType => 'Bieżący typ:';

  @override
  String get shopTypeRequestedActivity => 'Wymagane działania';

  @override
  String shopTypeRequestedNameValue(String name) {
    return 'Wymagane działania: $name';
  }

  @override
  String shopTypeSubmittedAt(String date) {
    return 'Zgłoszone $date';
  }

  @override
  String shopTypeReviewedAt(String date) {
    return 'Przegląd $date';
  }

  @override
  String shopTypeApprovedType(String type) {
    return 'Zatwierdzony typ: $type';
  }

  @override
  String shopTypeReviewNote(String note) {
    return 'Notatka przeglądowa: $note';
  }

  @override
  String get shopTypeApproveTitle => 'Zatwierdzenie typu sklepu';

  @override
  String get shopTypeRejectTitle => 'Żądanie odrzucenia';

  @override
  String get shopTypeSearchType => 'Typy wyszukiwarek';

  @override
  String get shopTypeNoTypeMatches => 'Brak typu sklepu pasuje do wyszukiwania';

  @override
  String get shopTypeNoteOptional => 'Uwaga (opcjonalnie)';

  @override
  String get shopTypePickTypeRequired => 'Wybierz typ sklepu, aby kontynuować';

  @override
  String get shopTypeConfirmApprove => 'Potwierdź zatwierdzenie';

  @override
  String get shopTypeConfirmReject => 'Potwierdź odrzucenie';

  @override
  String get shopTypeApprovedDone => 'Zatwierdzony wniosek';

  @override
  String get shopTypeRejectedDone => 'Wniosek odrzucony';

  @override
  String get shopTypeEmptyPending => 'Brak oczekujących wniosków o typ sklepu';

  @override
  String get shopTypeEmptyApproved =>
      'Brak jeszcze zatwierdzonych wniosków o typ sklepu';

  @override
  String get shopTypeEmptyRejected =>
      'Brak odrzuconych wniosków o typ sklepu jeszcze';

  @override
  String get shopTypeUnavailableTitle => 'Dotychczas niedostępny';

  @override
  String get shopTypeUnavailableBody =>
      'Prośby o typ sklepu nie są jeszcze włączone. Spróbuj później.';

  @override
  String get shopTypeLoadFailed => 'Nie można wczytać żądań typu sklepu';

  @override
  String get shopTypeLoadMore => 'Wczytaj więcej';

  @override
  String get shopTypeNotCashierType =>
      'Ten typ nie może być używany z żebrami. Wybierz inny typ.';

  @override
  String get shopTypeAlreadyDecided =>
      'Wniosek ten został już rozpatrzony i usunięty z listy.';

  @override
  String get shopTypeNotFound =>
      'Wniosek ten nie istnieje i został usunięty z listy.';

  @override
  String get shopTypeMerchantNotFound =>
      'Kupiec już nie istnieje, więc wniosek ten został usunięty z listy.';

  @override
  String get shopTypeDecideFailed =>
      'Nie udało się uratować decyzji. Spróbuj jeszcze raz.';

  @override
  String get merchantPenaltiesTitle => 'Captain- przyjazdu anulowanie grzywien';

  @override
  String get merchantPenaltiesSubtitle =>
      'Kary za anulowanie zamówień po przybyciu kuriera. Potwierdź lub złóż sprzeciw przed upływem terminu.';

  @override
  String get merchantPenaltiesEntryHint =>
      'Przegląd grzywien oraz potwierdzenie lub sprzeciw przed upływem terminu';

  @override
  String get merchantPenaltiesEmpty => 'Brak grzywien';

  @override
  String get merchantPenaltiesEmptyHint =>
      'Nie masz captain @-@ przyjazd anulowanie grzywny.';

  @override
  String get mpStatePendingAck => 'Czekam na potwierdzenie.';

  @override
  String get mpStateDisputed =>
      'Twój sprzeciw jest pod kontrolą administratora';

  @override
  String get mpStateEscalated =>
      'Pod przeglądem administracyjnym po upływie terminu potwierdzenia';

  @override
  String get mpStateOutstanding => 'Niezgromadzone jeszcze niezgromadzone';

  @override
  String get mpStateExecuted => 'Wykonane';

  @override
  String get mpStateCollected => 'Kolekcjonowane';

  @override
  String get mpStateRejected => 'Odrzucone';

  @override
  String get mpStateWaived => 'Umorzono';

  @override
  String get mpAckButton => 'Potwierdzenie grzywny';

  @override
  String get mpObjectButton => 'Obiekt';

  @override
  String get mpAckConfirmTitle => 'Potwierdzić to?';

  @override
  String get mpAckConfirmBody =>
      'Potwierdzenie wykonania grzywny z twojego portfela. Możesz się sprzeciwić, jeśli się nie zgadzasz.';

  @override
  String get mpObjectTitle => 'Sprzeciw wobec tej grzywny';

  @override
  String get mpObjectNoteHint =>
      'Dlaczego się sprzeciwiasz? (wysyłane do przeglądu administratora)';

  @override
  String get mpObjectSubmit => 'Wyślij sprzeciw';

  @override
  String mpDeadlineRemaining(Object hours, Object minutes) {
    return '${hours}h ${minutes}m lewo do potwierdzenia lub obiektu';
  }

  @override
  String get mpDeadlinePassed => 'Termin potwierdzenia minął.';

  @override
  String mpOrderLabel(Object order) {
    return 'Zamówienie $order';
  }

  @override
  String get mpRecordedAt => 'Nagrywane';

  @override
  String get mpReasonLabel => 'Uzasadnienie';

  @override
  String get mpCodeExecuted => 'Grzywna została wykonana.';

  @override
  String get mpCodeDisputed =>
      'Twój sprzeciw został wysłany do administratora przeglądu';

  @override
  String get mpCodeEscalatedObjectionRecorded =>
      'Twój sprzeciw został nagrany i zostanie zrewidowany wraz z eskalacją';

  @override
  String get mpCodeInAdminReview =>
      'Ta grzywna jest pod kontrolą administracyjną';

  @override
  String get mpCodeNotPending => 'Ta grzywna nie czeka teraz na decyzję.';

  @override
  String get mpCodeGenericError =>
      'Coś poszło nie tak. Proszę spróbować jeszcze raz.';

  @override
  String get adminMerchantPenaltiesTitle => 'Przegląd cenowy handlowca';

  @override
  String get adminMpFilterDisputed => 'Sprzeciw';

  @override
  String get adminMpFilterEscalated => 'Eskalowane';

  @override
  String get adminMpFilterAll => 'Wszystkie';

  @override
  String get adminMpEmpty => 'Nic do przeglądania.';

  @override
  String get adminMpEmptyHint => 'Żaden kupiec nie pasuje do tego filtra.';

  @override
  String get adminMpAccept => 'Utrzymaj karę';

  @override
  String get adminMpReject => 'Odrzuć fine';

  @override
  String get adminMpDecisionNoteHint => 'Notatka decyzyjna (opcjonalnie)';

  @override
  String get adminMpDecisionDone => 'Decyzja zachowana';

  @override
  String get adminMpDecisionFailed => 'Decyzja nie mogła zostać zachowana.';

  @override
  String get adminMpTotalAmount => 'Całkowita grzywna';

  @override
  String get adminMpCaptainShare => 'Podziel się kurierem.';

  @override
  String get adminMpPlatformShare => 'Udział w platformie';

  @override
  String get adminMpObjectionNote => 'Uwaga o sprzeciwie';

  @override
  String get adminMpEscalationEvidence => 'Dowody eskalacji';

  @override
  String get adminMpAckDeadline => 'Termin ack';

  @override
  String get adminMpObjectedAt => 'Odrzucona';

  @override
  String get adminMpEscalatedAt => 'Eskalowano o';

  @override
  String get adminMpAckTimeoutLabel =>
      'Termin potwierdzenia sprzedawcy (godziny)';

  @override
  String adminMpAckTimeoutCurrent(Object hours) {
    return 'Bieżący deadlinee: $hours godziny';
  }

  @override
  String get adminMpAckTimeoutUnknown => 'Bieżący termin nie jest ustalony';

  @override
  String get adminMpAckTimeoutHint => 'Godziny, np. 48';

  @override
  String get adminMpAckTimeoutSave => 'Zapisz termin';

  @override
  String adminMpAckTimeoutSaved(Object hours) {
    return 'Ostateczny termin: $hours godziny';
  }

  @override
  String get adminMpAckTimeoutInvalid => 'Wprowadź poprawną liczbę godzin';

  @override
  String get captainCompensationsTitle => 'Rekompensaty z tytułu anulowania';

  @override
  String get captainCompensationsEmpty =>
      'Jeszcze żadnych rekompensat. Kiedy kupiec odwoła się po twoim przybyciu, twoja rekompensata pojawi się tutaj.';

  @override
  String get capStatePendingAck => 'Czekając na potwierdzenie kupca';

  @override
  String get capStateDisputed => 'Pod przeglądem administracyjnym';

  @override
  String get capStateEscalated =>
      'Pod przeglądem administracyjnym po upływie terminu handlowego';

  @override
  String get capStateOutstanding => 'Potwierdzone oczekiwania do pobrania';

  @override
  String get capStateExecuted => 'Wykonane';

  @override
  String get capStateRejected => 'Odrzucone';

  @override
  String get capStateWaived => 'Odstąpiony kupca';

  @override
  String get adminMpMerchant => 'Sprzedawca';

  @override
  String get adminMpAcceptedDistance => 'Zaakceptowana odległość';

  @override
  String get adminMpArrivalDistance =>
      'Odległość przylotu przy anulowaniu rezerwacji';

  @override
  String get adminMpEvidenceOrder => 'Kolejność';

  @override
  String get adminMpEvidenceAmount => 'Ogółem kara';

  @override
  String get adminMpEvidenceCaptainShare => 'Podziel się kurierem.';

  @override
  String get adminMpEvidencePlatformShare => 'Udział w platformie';

  @override
  String get adminMpEvidenceReason => 'Powód anulowania';

  @override
  String get adminMpEvidenceCreatedAt => 'Kara odnotowana w:';

  @override
  String get adminMpEvidenceDeadline => 'Termin ack';

  @override
  String get adminMpEvidenceReminderAt => 'Nagłówek wysłany w';

  @override
  String get adminMpEvidenceEscalatedAt => 'Eskalowano o';

  @override
  String get adminMpEvidenceNotifications =>
      'Powiadomienia przesłane handlowcowi';

  @override
  String adminMpEvidenceDistanceKm(String value) {
    return '$value km';
  }

  @override
  String adminMpEvidenceDistanceM(String value) {
    return '$value m';
  }

  @override
  String get adminHandoffFollowups =>
      'Działania następcze w zakresie przekazywania danych';

  @override
  String get handoffFollowupsEmpty => 'Nic nie wymaga obserwacji.';

  @override
  String get handoffFollowupsEmptyBody =>
      'Pojawia się tu skarga, albo przekazanie jednej strony potwierdzone, a drugiej pozostawione na więcej niż 24 godziny.';

  @override
  String get handoffFollowupOrder => 'Kolejność';

  @override
  String get handoffFollowupResolve => 'Zamknij kontynuację- up';

  @override
  String get handoffFollowupResolveHint => 'Uwaga (opcjonalnie)';

  @override
  String get handoffFollowupResolved => 'Follow- up zamknięty';

  @override
  String get handoffStatePending => 'Czekając na obie strony';

  @override
  String get handoffStateMerchantConfirmed =>
      'Sklep potwierdzony, czeka na kuriera';

  @override
  String get handoffStateDriverConfirmed =>
      'Kurier potwierdził, czeka na sklep.';

  @override
  String get handoffStateComplaint => 'Skarga zostaje wniesiona';

  @override
  String get handoffComplaintFromDriver => 'Skarga złożona przez kuriera';

  @override
  String get handoffComplaintFromMerchant => 'Skarga złożona przez sklep';

  @override
  String get handoffStateBothConfirmed => 'Oba potwierdzone';

  @override
  String get handoffStateResolved => 'Zamknięte';

  @override
  String get languagePhoneOption => 'Język telefonu';

  @override
  String get languageFirstRunTitle => 'Wybierz język';

  @override
  String get authSignInCancelled => 'Sygnał został anulowany.';

  @override
  String get locationLatitudeLabel => 'Lokalizacja (szerokość geogr.)';

  @override
  String get locationLongitudeLabel => 'Lokalizacja (długość geogr.)';

  @override
  String get unitKilo => 'Kilo';

  @override
  String unitKilos(int count) {
    return '$count kg';
  }

  @override
  String get unitKiloAndQuarter => 'Kilo i ćwiartka';

  @override
  String get unitKiloAndHalf => 'Kilo i pół';

  @override
  String get unitThreeQuarterKilo => 'Trzy czwarte kilo';

  @override
  String unitGrams(int count) {
    return '$count g';
  }

  @override
  String unitForAmount(String amount) {
    return 'Za $amount EGP';
  }

  @override
  String get unitBundle => 'Pęczek';

  @override
  String get unitOnePiece => 'Jedna sztuka';

  @override
  String unitPack(int count) {
    return 'Opakowanie: $count';
  }

  @override
  String get unitCarton => 'Karton';

  @override
  String get unitLiter => 'Litr';

  @override
  String unitLiters(String count) {
    return '$count l';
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
