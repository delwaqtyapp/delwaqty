// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for German (`de`).
class AppLocalizationsDe extends AppLocalizations {
  AppLocalizationsDe([String locale = 'de']) : super(locale);

  @override
  String get noSavedAddressesMessage =>
      'Speichern Sie Ihr Zuhause, Ihre Arbeit oder einen beliebigen Ort, um beim nächsten Mal schneller zu bestellen.';

  @override
  String get accuracyApproximate =>
      'Ihr Standort ist ungefähr. Passen Sie die Pin auf der Karte, wenn nötig.';

  @override
  String get appTitle => 'Delwaqty';

  @override
  String get home => 'Start';

  @override
  String get hello => 'Hallo';

  @override
  String helloName(String name) {
    return 'Hallo, $name 👋';
  }

  @override
  String get goodEvening => 'Guten Abend';

  @override
  String get fastestWayToOrder => 'Schnellster Weg zur Bestellung';

  @override
  String get places => 'Orte';

  @override
  String get freeDeliveryPromoSub => 'Bei Bestellungen über 200 EGP';

  @override
  String get offersPromoSub => 'Exklusive Angebote für ausgewählte Stores';

  @override
  String get welcome => 'Willkommen';

  @override
  String get login => 'Anmelden';

  @override
  String get signIn => 'Anmelden';

  @override
  String get emailOrPhone => 'E-Mail oder Telefon';

  @override
  String get emailOrUsername => 'E-Mail oder Benutzername';

  @override
  String get rememberMe => 'Erinnere dich an mich';

  @override
  String get or => 'oder';

  @override
  String get logout => 'Abmelden';

  @override
  String get confirmLogout => 'Bist du sicher, dass du dich ausloggen willst?';

  @override
  String get register => 'Registrieren';

  @override
  String get createAccount => 'Konto erstellen';

  @override
  String get fillDetailsToStart => 'Füllen Sie Ihre Daten aus, um zu beginnen';

  @override
  String get preferencesTitle => 'Präferenzen';

  @override
  String get customizeExperience => 'Passen Sie Ihre Erfahrung an';

  @override
  String get receiveUpdatesOffers => 'Erhalten Sie Updates und Angebote';

  @override
  String get findNearbyServices => 'Finden Sie in der Nähe Dienstleistungen';

  @override
  String get reviewAndConfirm => 'Prüfen & bestätigen';

  @override
  String get reviewSummaryHint =>
      'Stellen Sie sicher, dass alles korrekt ist, bevor Sie Ihr Konto erstellen';

  @override
  String get accountTypeLabel => 'Kontotyp';

  @override
  String get documentsAttached => 'Beiliegende Unterlagen';

  @override
  String get noDocumentsRequired => 'Keine Unterlagen erforderlich';

  @override
  String get email => 'E-Mail';

  @override
  String get location => 'Standort';

  @override
  String get password => 'Passwort';

  @override
  String get forgotPassword => 'Passwort vergessen?';

  @override
  String get resetPassword => 'Passwort zurücksetzen';

  @override
  String get settings => 'Einstellungen';

  @override
  String get openSettings => 'Offene Einstellungen';

  @override
  String get profile => 'Profil';

  @override
  String get language => 'Sprache';

  @override
  String get theme => 'Thema';

  @override
  String get darkMode => 'Dunkelmodus';

  @override
  String get lightMode => 'Lichtmodus';

  @override
  String get systemMode => 'System';

  @override
  String get save => 'Speichern';

  @override
  String get merchantDeliveryPolicyTitle => 'Lieferfristen';

  @override
  String get merchantDeliveryPolicySaved => 'Lieferbedingungen aktualisiert';

  @override
  String get merchantDeliveryPolicyFailed =>
      'Kann die Lieferbedingungen nicht aktualisieren';

  @override
  String merchantDeliveryPolicyOpenGroup(int otherStoreCount) {
    return 'Dieser Laden gehört zu einer offenen Checkout-Gruppe. Weitere Läden darin: $otherStoreCount. Warte, bis der Checkout abgeschlossen ist, bevor du die Lieferart änderst, oder wende dich an den Support, falls er offen bleibt.';
  }

  @override
  String merchantDeliveryPolicyOpenGroupsWithOthers(int groupCount) {
    return 'Dieser Laden ist Teil von $groupCount offenen Checkout-Gruppen, an denen auch andere Läden beteiligt sind. Warte, bis sie abgeschlossen sind, bevor du die Lieferart änderst, oder wende dich an den Support, falls sie offen bleiben.';
  }

  @override
  String merchantDeliveryPolicyOpenGroupsOwnStore(int groupCount) {
    return 'Dieser Laden ist Teil von $groupCount offenen Checkout-Gruppen, die nur diesen Laden enthalten. Warte, bis sie abgeschlossen sind, bevor du die Lieferart änderst, oder wende dich an den Support, falls sie offen bleiben.';
  }

  @override
  String merchantDeliveryPolicyRange(String min, String max) {
    return '$min auf $max eingeben';
  }

  @override
  String get merchantDeliveryPolicyMinutes => 'min.';

  @override
  String get merchantDeliveryPolicyReasonOptional => 'Fakultativ';

  @override
  String get cancel => 'Abbrechen';

  @override
  String get delete => 'Löschen';

  @override
  String get edit => 'Bearbeiten';

  @override
  String get submit => 'Absenden';

  @override
  String get loading => 'Lädt...';

  @override
  String get error => 'Fehler';

  @override
  String get success => 'Erfolgreich';

  @override
  String get noData => 'Keine Daten verfügbar';

  @override
  String get retry => 'Erneut versuchen';

  @override
  String get confirm => 'Bestätigen';

  @override
  String get yes => 'Ja';

  @override
  String get no => 'Nein';

  @override
  String get ok => 'OK';

  @override
  String get appName => 'Delwaqty';

  @override
  String get share => 'Anteil';

  @override
  String get appNameAr => 'دلوقتي';

  @override
  String get splashTagline => 'Jeder Bedarf. Eine App.';

  @override
  String get splashTaglineAlt => 'Every need. One app.';

  @override
  String get egyptStatementLead => 'Ägypten.';

  @override
  String get egyptStatementBody => 'Bewegt die Welt immer vorwärts.';

  @override
  String get egyptStatementLeadAlt => 'Egypt.';

  @override
  String get egyptStatementBodyAlt => 'Always moving the world forward.';

  @override
  String get madeInEgypt => 'Hergestellt in Ägypten';

  @override
  String get madeInEgyptAlt => 'Made in Egypt 🇪🇬';

  @override
  String get splashLoading => 'Bereite deine Erfahrungen vor...';

  @override
  String get onboardingNext => 'Nächster Artikel';

  @override
  String get onboardingSkip => 'Überspringen';

  @override
  String get onboardingDone => 'Beginnen Sie';

  @override
  String get onboardingTitle1 => 'All deine Bedürfnisse... In einer App';

  @override
  String get onboardingDesc1 =>
      'Bestellen Sie Lebensmittel, buchen Sie Dienstleistungen und kaufen Sie online in Geschäften in Ihrer Nähe ein. Alles, was Sie brauchen, direkt an Ihren Fingerspitzen.';

  @override
  String get onboardingTitle2 => 'Bestellung Lebensmittel';

  @override
  String get onboardingDesc2 =>
      'Durchsuchen Sie Restaurants, erkunden Sie Menüs, passen Sie Ihre Mahlzeit an und lassen Sie sie schnell an Ihre Tür liefern.';

  @override
  String get onboardingTitle3 => 'Buchdienste';

  @override
  String get onboardingDesc3 =>
      'Reinigung, Elektriker, Klempner, AC-Reparatur - Buchen Sie vertrauenswürdige Profis in Sekunden.';

  @override
  String get onboardingTitle4 => 'Verfolgen Sie Ihre Bestellung';

  @override
  String get onboardingDesc4 =>
      'Echtzeit-Tracking, Live-Karte, Fahrer-ETA und sofortige Benachrichtigungen für jede Bestellung.';

  @override
  String get onboardingTitle5 => 'Starten Sie jetzt';

  @override
  String get onboardingDesc5 =>
      'Alles dreht sich um Delwaqty. Ihre super App für den Alltag.';

  @override
  String get welcomeTitle => 'Willkommen bei Delwaqty';

  @override
  String get welcomeSubtitle => 'Bestellung. Shop. Alles in Delwaqty.';

  @override
  String get welcomeLoginButton => 'Ich habe bereits ein Konto';

  @override
  String get welcomeRegisterButton => 'Erstellen Sie ein neues Konto';

  @override
  String get welcomeGuestButton => 'Weiter als Gast';

  @override
  String get fullName => 'Vollständiger Name';

  @override
  String get confirmPassword => 'Password bestätigen';

  @override
  String get alreadyHaveAccount => 'Haben Sie bereits ein Konto?';

  @override
  String get dontHaveAccount => 'Sie haben kein Konto?';

  @override
  String get resetEmailSent =>
      'Ihr Passwort wurde geändert. Sie können sich jetzt anmelden.';

  @override
  String get resetEmailHint =>
      'Geben sie ihre telefonnummer ein und überprüfen sie sie über whatsapp und wählen sie dann ein neues passwort.';

  @override
  String get backToLogin => 'Zurück zu Login';

  @override
  String get noConnection => 'Keine Internetverbindung';

  @override
  String get connectionRestored => 'Internetverbindung wiederhergestellt';

  @override
  String get continueAsGuest => 'Weiter als Gast';

  @override
  String get getStarted => 'Beginnen Sie';

  @override
  String get appearance => 'Aussehen';

  @override
  String get notifications => 'Benachrichtigungen';

  @override
  String get rewards => 'Prämien';

  @override
  String get rewardsHint => 'Geburtstags- und Jubiläumsprämien';

  @override
  String get noRewards => 'Noch keine Belohnungen';

  @override
  String get noRewardsMessage =>
      'Belohnungen werden an Ihrem Geburtstag und an Ihrem Konto Jahrestag gewährt.';

  @override
  String get rewardBirthday => 'Geburtstagsprämie';

  @override
  String get rewardAnniversary => 'Jubiläums-Belohnung';

  @override
  String rewardPeriodBirthday(int year) {
    return 'Geburtstagsgeschenk für $year';
  }

  @override
  String rewardPeriodAnniversary(int years) {
    return 'Mit uns für $years Jahre';
  }

  @override
  String get rewardStatusGranted => 'Gewährt';

  @override
  String get rewardStatusClaimed => 'Beantragt';

  @override
  String get rewardStatusExpired => 'Abgelaufen';

  @override
  String get benefitNone => 'Vielen Dank Geschenk';

  @override
  String get benefitCoupon => 'Coupon';

  @override
  String get benefitPromoCode => 'Promo-Code';

  @override
  String get benefitOffer => 'Angebot';

  @override
  String get benefitCodeCopy => 'Promo-Code';

  @override
  String get benefitFreeDelivery => 'Kostenlose Lieferung';

  @override
  String get back => 'Zurück';

  @override
  String get requiredField => 'erforderlich';

  @override
  String get search => 'Suche';

  @override
  String get searchHint => 'Suche ...';

  @override
  String get searchNoResults => 'Keine Ergebnisse gefunden';

  @override
  String get searchNoResultsMessage =>
      'Probieren Sie einen anderen Suchbegriff aus oder suchen Sie nach Kategorien.';

  @override
  String get sortBy => 'Sortieren nach';

  @override
  String get sortByDistance => 'Entfernung';

  @override
  String get sortByRating => 'Bewertung';

  @override
  String get sortByPrice => 'Preis';

  @override
  String get popular => 'Populär';

  @override
  String get restaurants => 'Restaurants';

  @override
  String get grocery => 'Lebensmittel';

  @override
  String get supermarket => 'Supermarkt';

  @override
  String get fruits => 'Obst und Gemüse';

  @override
  String get meat => 'Fleisch und Geflügel';

  @override
  String get seafood => 'Meeresfrüchte';

  @override
  String get bakery => 'Backwaren';

  @override
  String get sweets => 'Süßigkeiten & Desserts';

  @override
  String get flowers => 'Blumen & Geschenke';

  @override
  String get clothing => 'Bekleidung';

  @override
  String get shoes => 'Schuhe';

  @override
  String get electronics => 'Elektronik';

  @override
  String get mobile => 'Mobiltelefone';

  @override
  String get furniture => 'Möbel';

  @override
  String get fashion => 'Mode';

  @override
  String get appliances => 'Heimgeräte';

  @override
  String get homeServices => 'Heimdienste';

  @override
  String get cafe => 'Cafés & Getränke';

  @override
  String get petShop => 'Heimtierläden';

  @override
  String get fitness => 'Fitness & Fitnessstudios';

  @override
  String get gas => 'Tankstellen';

  @override
  String get carwash => 'Autowaschanlage';

  @override
  String get delivery => 'Lieferung';

  @override
  String get offers => 'Angebote';

  @override
  String get recommended => 'Empfohlen';

  @override
  String get nearby => 'In der Nähe';

  @override
  String get recentOrders => 'Kürzliche Bestellungen';

  @override
  String get viewAll => 'Alle ansehen';

  @override
  String get mainCategories => 'Hauptkategorien';

  @override
  String get discoverNearby => 'Entdecken Sie um sich herum';

  @override
  String get homeHeadline => 'Delwaqty Alles, was Sie brauchen';

  @override
  String get homeHeadlineSub =>
      'Restaurants • Geschäfte • Dienstleistungen .. und mehr';

  @override
  String get discoverBest => 'Entdecken Sie das Beste';

  @override
  String get nearbySubtitle => 'Beste Optionen in der Nähe Ihres Standorts';

  @override
  String get closest => 'nächstgelegen';

  @override
  String get topRated => 'Bestbewertet';

  @override
  String get egyptStatementTitle => 'Ägypten';

  @override
  String get egyptStatementTagline => 'Immer die Welt vorwärts bewegen';

  @override
  String get greetingSubtitle =>
      'Immer bei dir... Alle Ihre Bedürfnisse an einem Ort';

  @override
  String get addToCart => 'Hinzufügen zum Warenkorb';

  @override
  String get cart => 'Warenkorb';

  @override
  String get checkout => 'Zur Kasse';

  @override
  String get placeOrder => 'Ort der Bestellung';

  @override
  String get orderPlaced => 'Bestellung erteilt!';

  @override
  String get orderTracking => 'Auftragsverfolgung';

  @override
  String get orderHistory => 'Auftragshistorie';

  @override
  String get myOrders => 'Meine Bestellungen';

  @override
  String get deliveryAddress => 'Lieferanschrift';

  @override
  String get paymentMethod => 'Zahlungsmethode';

  @override
  String get orderSummary => 'Bestellzusammenfassung';

  @override
  String get subtotal => 'Zwischensumme';

  @override
  String get deliveryFee => 'Liefergebühr';

  @override
  String get tax => 'Steuersatz';

  @override
  String get total => 'Gesamt';

  @override
  String get estimatedTime => 'Geschätzte Zeit';

  @override
  String get estimatedArrival => 'Geschätzte Ankunft';

  @override
  String get minutes => 'min.';

  @override
  String get orderStatus => 'Auftragsstatus';

  @override
  String get deliveryStatus => 'Lieferstatus';

  @override
  String get driverAssignedPending => 'Der Fahrer wird in Kürze zugeteilt';

  @override
  String get driverSearchRetried => 'Wieder einen Fahrer suchen';

  @override
  String get dispatchStuckMessage =>
      'Noch hat kein Fahrer akzeptiert. Stellen Sie sicher, dass Sie eine Internetverbindung haben und versuchen Sie es erneut.';

  @override
  String get deliveryAddressNotFound =>
      'Konnte diese Adresse nicht finden. Bitte geben Sie eine genauere Adresse ein.';

  @override
  String get loginRequired => 'Bitte zuerst einloggen';

  @override
  String get thisDevice => 'Diese Vorrichtung';

  @override
  String get accountDeletionInfo =>
      'Sie wurden abgemeldet. Wenn die Kontolöschung fehlschlägt, kontaktieren Sie uns unter delwaqty.app@gmail.com';

  @override
  String get emptyCart => 'Ihr Wagen ist leer';

  @override
  String get emptyCartMessage =>
      'Fügen Sie Artikel aus Restaurants und Geschäften hinzu, um zu beginnen.';

  @override
  String get clearCart => 'Klarer Warenkorb';

  @override
  String get browseMerchants => 'Händler durchsuchen';

  @override
  String get proceedToCheckout => 'Weiter zum Checkout';

  @override
  String get noOrders => 'Noch keine Bestellungen';

  @override
  String get noOrdersMessage => 'Ihre Bestellhistorie wird hier angezeigt.';

  @override
  String get categoriesTitle => 'Kategorien';

  @override
  String get workingHours => 'Arbeitszeiten';

  @override
  String get deliveryTime => 'Lieferzeit';

  @override
  String get rating => 'Bewertung';

  @override
  String get reviews => 'Bewertungen';

  @override
  String get menu => 'Menü';

  @override
  String get details => 'Einzelheiten';

  @override
  String get gallery => 'Galerie';

  @override
  String get offersTab => 'Angebote';

  @override
  String get branches => 'Zweigstellen';

  @override
  String get addBranch => 'Zweigstelle hinzufügen';

  @override
  String get branchName => 'Zweigstelle';

  @override
  String get phone => 'Telefon';

  @override
  String get address => 'Adresse';

  @override
  String get selectBranch => 'Filiale auswählen';

  @override
  String get applyCoupon => 'Coupon anwenden';

  @override
  String get couponCode => 'Couponcode';

  @override
  String get removeCoupon => 'Coupon entfernen';

  @override
  String get couponApplied => 'Coupon angewendet!';

  @override
  String get couponInvalid => 'Ungültiger Kuponcode';

  @override
  String get quantity => 'Menge';

  @override
  String get specialInstructions => 'Besondere Anweisungen';

  @override
  String get specialInstructionsHint => 'Allergien oder Vorlieben?';

  @override
  String get orderConfirmed => 'Bestellung bestätigt';

  @override
  String get orderConfirmedMessage =>
      'Ihre Bestellung wurde bestätigt und der Händler bereitet sie vor.';

  @override
  String get preparing => 'Vorbereitung';

  @override
  String get ready => 'Fertig';

  @override
  String get outForDelivery => 'In Zustellung';

  @override
  String get delivered => 'Geliefert';

  @override
  String get cancelled => 'Storniert';

  @override
  String get rateOrder => 'Bestellung bewerten';

  @override
  String get reorder => 'Übermittlung';

  @override
  String get callDriver => 'Fahrer rufen';

  @override
  String get chatDriver => 'Chat mit dem Fahrer';

  @override
  String get shareLocation => 'Aktienstandort';

  @override
  String get thankYou => 'Vielen Dank!';

  @override
  String get orderSuccessMessage =>
      'Ihre Bestellung wurde erfolgreich aufgegeben. Sie können es in Echtzeit verfolgen.';

  @override
  String get backToHome => 'Zurück zu Hause';

  @override
  String get trackYourOrder => 'Verfolgen Sie Ihre Bestellung';

  @override
  String get itemAddedToCart => 'Artikel zum Warenkorb hinzugefügt';

  @override
  String get viewCart => 'Ansichtswagen';

  @override
  String get selectDeliveryAddress => 'Lieferanschrift';

  @override
  String get addNewAddress => 'Neue Adresse hinzufügen';

  @override
  String get addressLabel => 'Etikett (z.B.) Zuhause';

  @override
  String get addressLocationRequired =>
      'Wählen Sie den Standort auf der Karte, um diese Adresse zu speichern.';

  @override
  String get addressSaved => 'Adresse gespeichert.';

  @override
  String get savedAddresses => 'Gespeicherte Adressen';

  @override
  String get myAddresses => 'Meine Anschriften';

  @override
  String get addAddress => 'Adresse hinzufügen';

  @override
  String get addressLabelHint => 'Name (Zuhause, Arbeit ...)';

  @override
  String get setAsDefaultAddress => 'Setz als Standard';

  @override
  String get defaultAddressBadge => 'Ausfall';

  @override
  String get deleteAddressConfirm => 'Löschen Sie diese gespeicherte Adresse?';

  @override
  String get addressDeleted => 'Adresse gelöscht';

  @override
  String get addressUpdated => 'Adressdaten aktualisiert';

  @override
  String get noSavedAddresses => 'Noch keine gespeicherten Adressen';

  @override
  String get addressLine1 => 'Adresszeile 1';

  @override
  String get addressLine2 => 'Adresszeile 2';

  @override
  String get city => 'Stadt';

  @override
  String get postalCode => 'Postleitzahl';

  @override
  String get cashOnDelivery => 'Barzahlung bei Lieferung';

  @override
  String get cashOnDeliveryHint => 'Gesammelt vom Kurier bei Lieferung';

  @override
  String get totalIncludesDelivery => 'Total, Lieferung inklusive';

  @override
  String get creditCard => 'Kreditkarte';

  @override
  String get digitalWallet => 'Digitale Wallet';

  @override
  String get selectPaymentMethod => 'Wählen Sie die Zahlungsmethode';

  @override
  String get apply => 'Übernehmen';

  @override
  String get orderDetails => 'Bestelldetails';

  @override
  String get orderTimeline => 'Bestellzeitleiste';

  @override
  String itemCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Artikel',
      one: '$count Artikel',
      zero: 'Keine Artikel',
    );
    return '$_temp0';
  }

  @override
  String get itemCountOther => 'Positionen';

  @override
  String get egp => 'EGP';

  @override
  String get provTabCashier => 'Kassierer';

  @override
  String get provTabMenu => 'Menü';

  @override
  String get provManageMenu => 'Menü verwalten';

  @override
  String get provTabItems => 'Positionen';

  @override
  String get provManageItems => 'Verwaltung von Items';

  @override
  String get provTabTableBookings => 'Tabellenbuchungen';

  @override
  String get provTabJobs => 'Arbeitsplätze';

  @override
  String get provServiceRequests => 'Serviceanfragen';

  @override
  String get provTabLessonRequests => 'Unterrichtsanfragen';

  @override
  String get provTabAppointments => 'Ernennungen';

  @override
  String get provTabMyServices => 'Meine Dienste';

  @override
  String get provTabMyLessons => 'Meine Lektionen';

  @override
  String get provMyServicesPrices => 'Meine Dienstleistungen & Preise';

  @override
  String get provMyLessonsPrices => 'Meine Lektionen & Preise';

  @override
  String get provPricesAdminManaged =>
      'Die Preise werden vom Admin-Team festgelegt. Kontaktieren Sie den Support, um sie zu ändern.';

  @override
  String get provEmptyServices =>
      'Noch sind keine Dienste auf Ihrem Konto registriert';

  @override
  String get provEmptyLessons =>
      'Noch sind keine Lektionen auf Ihrem Konto registriert';

  @override
  String get provHourlyRate => 'Stundensatz';

  @override
  String get provFixedPrice => 'Festpreis';

  @override
  String get provPriceNotSet => 'Preis noch nicht von admin festgelegt';

  @override
  String get searchRestaurants => 'Restaurants durchsuchen...';

  @override
  String get searchProducts => 'Suchprodukte...';

  @override
  String get filters => 'Filter';

  @override
  String get openNow => 'Jetzt geöffnet';

  @override
  String get priceRange => 'Preisspanne';

  @override
  String get freeDelivery => 'Kostenlose Lieferung';

  @override
  String get minOrder => 'Min.';

  @override
  String addMoreToReachMinOrder(String amount, String currency) {
    return '$amount $currency mehr hinzufügen, um die Mindestreihenfolge zu erreichen';
  }

  @override
  String get highestRated => 'Höchste Bewertung';

  @override
  String get discount => 'Rabatt';

  @override
  String get enterCouponCode => 'Kuponcode eingeben';

  @override
  String get resolved => 'Aufgelöst';

  @override
  String get pending => 'Ausstehend';

  @override
  String get confirmed => 'Bestätigt';

  @override
  String get pickedUp => 'Aufgenommen';

  @override
  String get inTransit => 'Durchfuhr';

  @override
  String get onboardingTitle6 => 'Online Shoppen';

  @override
  String get onboardingDesc6 =>
      'Von Lebensmitteln über Elektronik, Mode bis hin zu Möbeln - kaufen Sie in Hunderten von Geschäften und erhalten Sie eine schnelle Lieferung.';

  @override
  String get loginWithGoogle => 'Weiter mit Google';

  @override
  String get loginWithApple => 'Weiter mit Apple';

  @override
  String get loginWithFacebook => 'Weiter mit Facebook';

  @override
  String get loginWithPhone => 'Weiter mit dem Telefon';

  @override
  String get orContinueWith => 'Oder weiter mit';

  @override
  String get agreementPrefix => 'Indem Sie fortfahren, stimmen Sie unserem zu';

  @override
  String get termsOfService => 'Nutzungsbedingungen';

  @override
  String get and => 'und';

  @override
  String get privacyPolicy => 'Datenschutzpolitik';

  @override
  String get superAppTagline => 'Deine alltägliche Super-App';

  @override
  String get allServicesInOneApp => 'Alle Dienste in einer App';

  @override
  String get fastDelivery => 'Schnelle Lieferung';

  @override
  String get fastDeliveryDesc =>
      'Erhalten Sie Ihre Bestellungen in Minuten geliefert';

  @override
  String get trustedMerchants => 'Vertrauenswürdige Händler';

  @override
  String get trustedMerchantsDesc => 'Nur verifizierte und bestbewertete Shops';

  @override
  String get liveTracking => 'Live-Tracking';

  @override
  String get liveTrackingDesc => 'Verfolgen Sie Ihre Bestellungen in Echtzeit';

  @override
  String get guestMode => 'Gastmodus';

  @override
  String get guestModeHint =>
      'Melden Sie sich an, um auf Ihre Bestellungen, Favoriten und Profile zuzugreifen.';

  @override
  String get noResults => 'Keine Ergebnisse gefunden';

  @override
  String get errorLoading =>
      'Irgendetwas ging schief. Bitte versuchen Sie es noch einmal.';

  @override
  String get nearbyEmptyHint =>
      'Keine Händler in der Nähe gefunden. Versuchen Sie, Ihre Suche zu erweitern.';

  @override
  String get nearbyServiceEmptyHint =>
      'Keine Dienstleister in der Nähe. Erweitern Sie Ihre Suche.';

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
      'Nicht viele Orte in der Nähe, also sind diese die nächsten.';

  @override
  String get checkYourEmail => 'Überprüfen Sie Ihre E-Mail';

  @override
  String emailConfirmationSent(Object email) {
    return 'Wir haben einen Bestätigungslink an $email gesendet. Bitte überprüfen Sie Ihren Posteingang und klicken Sie auf den Link, um Ihr Konto zu aktivieren.';
  }

  @override
  String get goToLogin => 'Gehe zu Login';

  @override
  String get admin => 'Admin';

  @override
  String get discover => 'Entdecken';

  @override
  String get searchMerchantsProducts => 'Suchen Sie Händler, Produkte...';

  @override
  String get all => 'alle';

  @override
  String get featured => 'Ausgezeichnet';

  @override
  String get allMerchants => 'Alle Händler';

  @override
  String get noMerchantsFound => 'Keine Händler gefunden';

  @override
  String get open => 'Öffnen';

  @override
  String get closed => 'Geschlossen';

  @override
  String get markAllRead => 'Markieren Sie alle lesen';

  @override
  String get noNotifications => 'Keine Meldungen';

  @override
  String get noNotificationsMessage =>
      'Ihr seid alle gefangen! Neue Benachrichtigungen werden hier erscheinen.';

  @override
  String get totalUsers => 'Nutzer insgesamt';

  @override
  String get totalMerchants => 'Händler';

  @override
  String get totalOrders => 'Bestellungen insgesamt';

  @override
  String get revenue => 'Einnahmen';

  @override
  String get activeDrivers => 'Aktive Fahrer';

  @override
  String get recentActivity => 'Jüngste Tätigkeit';

  @override
  String get noDataAvailable => 'Keine Daten verfügbar';

  @override
  String get noRecentActivity => 'Keine aktuellen Aktivitäten';

  @override
  String get errorLoadingMetrics => 'Parameter für die Fehlerbeladung';

  @override
  String get errorLoadingActivity => 'Fehler-Ladeaktivität';

  @override
  String get userManagement => 'Benutzerverwaltung';

  @override
  String get searchUsers => 'Suchen Sie Benutzer...';

  @override
  String get addUser => 'Admin-Benutzer hinzufügen';

  @override
  String get noUsersFound => 'Keine Nutzer gefunden';

  @override
  String get activate => 'Aktivieren';

  @override
  String get suspend => 'Suspendieren';

  @override
  String get role => 'Rolle';

  @override
  String get create => 'Schaffen';

  @override
  String get orderManagement => 'Auftragsverwaltung';

  @override
  String get searchOrders => 'Suchanweisungen ...';

  @override
  String get filterOrders => 'Filteraufträge';

  @override
  String get noOrdersFound => 'Keine Bestellungen gefunden';

  @override
  String get noOrdersFoundHint => 'Neue Bestellungen werden hier angezeigt';

  @override
  String get markInTransit => 'Markierung im Versandverfahren';

  @override
  String get markDelivered => 'Mark ausgeliefert';

  @override
  String get cancelOrder => 'Annullierung des Auftrags';

  @override
  String get merchantManagement => 'Händlerverwaltung';

  @override
  String get searchMerchantsAdmin => 'Suchen Sie Händler...';

  @override
  String get noMerchantsAdmin => 'Keine Händler gefunden';

  @override
  String get filter => 'Filter';

  @override
  String get verify => 'Prüfen';

  @override
  String get setPending => 'Ausstehender Satz';

  @override
  String get platformSettings => 'Bahnsteigeinstellungen';

  @override
  String get generalSettings => 'Allgemeine Einstellungen';

  @override
  String get supportEmail => 'Support E-Mail';

  @override
  String get maxDriversPerZone => 'Maximale Fahrer pro Zone';

  @override
  String get defaultDeliveryRadiusKm =>
      'Standardabweichung max. Lieferradius (km)';

  @override
  String get maintenanceMode => 'Wartungsmodus';

  @override
  String get maintenanceModeDesc => 'Vorübergehend die App deaktivieren';

  @override
  String get saveSettings => 'Speichereinstellungen';

  @override
  String get settingsSaved => 'Gespeicherte Einstellungen';

  @override
  String get settingsFailed => 'Fehler beim Speichern von Einstellungen';

  @override
  String get account => 'Konto';

  @override
  String get privacySecurity => 'Privatsphäre & Sicherheit';

  @override
  String get helpCenter => 'Hilfezentrum';

  @override
  String get about => 'Über';

  @override
  String get version => 'Version 1.0.0';

  @override
  String get legal => 'Rechtlich';

  @override
  String get verified => 'Geprüft';

  @override
  String get riyadhSaudiArabia => 'Riad, Saudi-Arabien';

  @override
  String get searchingForLocation => 'Auf der Suche nach dem Standort...';

  @override
  String get locationUnavailable => 'Standort nicht verfügbar';

  @override
  String get dineIn => 'Vor Ort essen';

  @override
  String get takeaway => 'Take-Ahead';

  @override
  String get reserveATable => 'Reservieren Sie einen Tisch';

  @override
  String get noBranches => 'Keine Zweigstellen verfügbar';

  @override
  String get primaryBranch => 'Hauptbestandteil';

  @override
  String get distanceAway => 'weg';

  @override
  String get km => 'km';

  @override
  String get prepTime => 'Vorbereitungszeit';

  @override
  String avgPrepTime(Object minutes) {
    return 'Ø $minutes Min.';
  }

  @override
  String opensAt(Object time) {
    return 'Geöffnet bei $time';
  }

  @override
  String closesAt(Object time) {
    return 'Schließt bei $time';
  }

  @override
  String get closedToday => 'Heute geschlossen';

  @override
  String get openToday => 'Heute geöffnet';

  @override
  String get selectDate => 'Auswähldatum';

  @override
  String get selectTime => 'Auswählzeit';

  @override
  String get partySize => 'Größe der Partei';

  @override
  String get guests => 'Gäste';

  @override
  String get availableSlots => 'verfügbare Slots';

  @override
  String get noSlotsAvailable => 'Keine verfügbaren Slots für dieses Datum';

  @override
  String get confirmReservation => 'Reservierung bestätigen';

  @override
  String get reservationConfirmed => 'Reservierung bestätigt!';

  @override
  String get reservationPending => 'Reservierung noch ausstehend';

  @override
  String get reservationCancelled => 'Reservierung abgesagt';

  @override
  String get cancelReservation => 'Reservierung stornieren';

  @override
  String get modifyReservation => 'Ändern der Reservierung';

  @override
  String get specialRequests => 'Sonderanträge';

  @override
  String get specialRequestsHint =>
      'Irgendwelche diätetischen Bedürfnisse oder Sitzpräferenzen?';

  @override
  String get duration => 'Dauer';

  @override
  String minutesValue(Object value) {
    return '$value Min.';
  }

  @override
  String get myReservations => 'Meine Reservierungen';

  @override
  String get noReservations => 'Noch keine Reservierungen';

  @override
  String get noReservationsMessage =>
      'Buchen Sie einen Tisch in Ihrem Lieblingsrestaurant.';

  @override
  String get upcomingReservations => 'Kommend';

  @override
  String get pastReservations => 'Vergangenheit';

  @override
  String get activeOffers => 'Aktive Angebote';

  @override
  String get noOffersAvailable => 'Keine Angebote verfügbar';

  @override
  String validUntil(Object date) {
    return 'Gültig bis $date';
  }

  @override
  String minOrderRequired(Object amount, Object currency) {
    return 'Min. Bestellung $amount $currency';
  }

  @override
  String get useOffer => 'Nutzungsangebot';

  @override
  String get offerExpired => 'Angebot abgelaufen';

  @override
  String get automaticOffers => 'Auto-appled Angebote';

  @override
  String percentageOff(Object value) {
    return '$value % Rabatt';
  }

  @override
  String fixedOff(Object amount, Object currency) {
    return '$amount $currency Rabatt';
  }

  @override
  String get deliveryZones => 'Lieferzonen';

  @override
  String get deliveryAvailableFeeAtCheckout =>
      'Die Lieferung ist für diesen Shop verfügbar - die Liefergebühr und die Uhrzeit werden an der Kasse angezeigt';

  @override
  String get deliversTo => 'Lieferungen an';

  @override
  String zoneDeliveryFee(Object currency, Object fee) {
    return 'Lieferung: $fee $currency';
  }

  @override
  String zoneMinOrder(Object amount, Object currency) {
    return 'Min. Bestellung: $amount $currency';
  }

  @override
  String estimatedDeliveryTime(Object minutes) {
    return '~$minutes Min.';
  }

  @override
  String get chooseOptions => 'Wählen Sie Optionen';

  @override
  String get requiredOption => 'erforderlich';

  @override
  String get optionalOption => 'Fakultativ';

  @override
  String get selectOne => 'Wählen Sie eine';

  @override
  String selectUpTo(Object count) {
    return 'Wählen Sie bis zu $count';
  }

  @override
  String additionalCost(Object amount, Object currency) {
    return '+$amount $currency';
  }

  @override
  String get searchMenu => 'Suchmenü ...';

  @override
  String get noProductsInCategory => 'Keine Artikel in dieser Kategorie';

  @override
  String get popularItems => 'Beliebte Artikel';

  @override
  String get mostRequested => 'Am häufigsten angefordert';

  @override
  String get allCategories => 'alle';

  @override
  String get outOfStock => 'Außerhalb des Lagers';

  @override
  String get inStock => 'Vorratslager';

  @override
  String get writeReview => 'Schreibe einen Review';

  @override
  String get ratingBreakdown => 'Ratingaufgliederung';

  @override
  String ratingBreakdownIncludesProducts(Object count) {
    return 'Restaurant- und Produktbewertungen enthalten ($count)';
  }

  @override
  String basedOnReviews(Object count) {
    return 'Basierend auf $count Bewertungen';
  }

  @override
  String get noReviewsYet => 'Noch keine Reviews';

  @override
  String get noComment => 'Kein Kommentar';

  @override
  String get beTheFirst => 'Seien Sie der Erste, der überprüft!';

  @override
  String get yourRating => 'Dein Rating';

  @override
  String get yourReview => 'Dein Review';

  @override
  String get submitReview => 'Überprüfung der Übermittlung';

  @override
  String get reviewAlreadySubmitted =>
      'Sie haben diese Bestellung bereits überprüft.';

  @override
  String get reviewSubmitted => 'Review eingereicht! Vielen Dank.';

  @override
  String get reviewNeedsDeliveredOrder =>
      'Sie können diesen Shop bewerten, nachdem Sie Ihre erste Bestellung erhalten haben.';

  @override
  String get reviewAlreadyRatedStore =>
      'Sie haben diesen Laden bereits bewertet.';

  @override
  String get serviceReviewNeedsCompletedBooking =>
      'Sie können diesen Service bewerten, nachdem Ihre erste Buchung abgeschlossen ist.';

  @override
  String get selectBranchFirst => 'Bitte wählen Sie zuerst einen Branch';

  @override
  String get today => 'Heute';

  @override
  String get tomorrow => 'Morgen';

  @override
  String get fullMenu => 'Volles Menü';

  @override
  String get viewFullMenu => 'Vollständiges Menü ansehen';

  @override
  String get allOffers => 'Alle Angebote';

  @override
  String get allReviews => 'Alle Reviews';

  @override
  String get contactInfo => 'Kontaktinformationen';

  @override
  String get directions => 'Richtungen';

  @override
  String get shareRestaurant => 'Aktienrestaurant';

  @override
  String get reportRestaurant => 'Bericht';

  @override
  String get merchantDashboard => 'Dashboard';

  @override
  String get overview => 'Übersicht';

  @override
  String get days => 'Tage';

  @override
  String get analytics => 'Analytik';

  @override
  String get quickActions => 'Schnelle Aktionen';

  @override
  String get todayOrders => 'Die heutigen Befehle';

  @override
  String get viewOrders => 'Bestellungen ansehen';

  @override
  String get manageProducts => 'Verwalten von Produkten';

  @override
  String get createOffer => 'Angebot erstellen';

  @override
  String get manageOffers => 'Verwalten Sie Angebote';

  @override
  String get yourOffers => 'Ihre Angebote';

  @override
  String get addOffer => 'Add-Angebot';

  @override
  String get editOffer => 'Edit-Angebot';

  @override
  String get deleteOffer => 'Angebot löschen';

  @override
  String get offerTitle => 'Titel des Angebots';

  @override
  String get enterOfferTitle => 'Titel des Angebots eingeben';

  @override
  String get offerDescription => 'Beschreibung (fakultativ)';

  @override
  String get enterOfferDescription => 'Beschreibung des Eingangsangebots';

  @override
  String get discountType => 'Abzinsungsart';

  @override
  String get percentage => 'Prozentsatz';

  @override
  String get fixedAmount => 'Festbetrag';

  @override
  String get discountValue => 'Abzinsungsbetrag';

  @override
  String get enterDiscountValue => 'Geben Sie den Diskontwert ein';

  @override
  String get minimumOrder => 'Min. Bestellung';

  @override
  String get enterMinimumOrder => 'Mindestauftragsbetrag eingeben';

  @override
  String get maximumDiscount => 'Maximaler Rabatt (optional)';

  @override
  String get enterMaximumDiscount => 'Maximaler Abschlag angeben';

  @override
  String get startDate => 'Datum des Beginns';

  @override
  String get endDate => 'Enddatum';

  @override
  String get activateOffer => 'Aktivieren des Angebots';

  @override
  String get deactivateOffer => 'Angebot deaktivieren';

  @override
  String get confirmDeleteOffer =>
      'Sind Sie sicher, dass Sie dieses Angebot löschen möchten?';

  @override
  String get offerCreated => 'Angebot erfolgreich erstellt';

  @override
  String get offerUpdated => 'Angebot erfolgreich aktualisiert';

  @override
  String get offerDeleted => 'Angebot erfolgreich gelöscht';

  @override
  String get noOffersYet => 'Noch keine Angebote';

  @override
  String get noOffersMessage =>
      'Erstellen Sie Ihr erstes Angebot, um Kunden zu gewinnen';

  @override
  String get searchOffers => 'Suchangebote...';

  @override
  String get orders => 'Bestellungen';

  @override
  String get accepted => 'Akzeptiert';

  @override
  String get customer => 'Kunde';

  @override
  String get accept => 'Akzeptieren';

  @override
  String get reject => 'Ablehnen';

  @override
  String get startPreparing => 'Beginn der Vorbereitung';

  @override
  String get markReady => 'Als bereit markieren';

  @override
  String get editProduct => 'Edit-Produkt';

  @override
  String get addProduct => 'Additionsprodukt';

  @override
  String get productPrice => 'Preis';

  @override
  String get comparePrice => 'Alter Preis (vergleichen-at)';

  @override
  String get productDescription => 'Beschreibung';

  @override
  String get productCategory => 'Kategorie';

  @override
  String get productStock => 'Bestandsmenge';

  @override
  String get productAvailable => 'Verfügbar für Kunden';

  @override
  String get productImageUrl => 'Bild-URL (optional)';

  @override
  String get saveProduct => 'Sparen Sie Produkt';

  @override
  String get productSaved => 'Gespartes Produkt';

  @override
  String get productSaveFailed =>
      'Speichern fehlgeschlagen, versuchen Sie es noch einmal';

  @override
  String get saveChanges => 'Änderungen speichern';

  @override
  String get invalidImageUrl => 'URL des ungültigen Bildes';

  @override
  String get addProductImage => 'Produktbild hinzufügen';

  @override
  String get productName => 'Produktbezeichnung';

  @override
  String get enterProductName => 'Name des Produkts eingeben';

  @override
  String get fieldRequired => 'Dieses Feld ist erforderlich';

  @override
  String get description => 'Beschreibung';

  @override
  String get enterDescription => 'Beschreibung des Eintrags';

  @override
  String get price => 'Preis';

  @override
  String get invalidPrice => 'Bitte geben Sie einen gültigen Preis ein';

  @override
  String get category => 'Kategorie';

  @override
  String get enterCategory => 'Eintragskategorie';

  @override
  String get imageUrl => 'Bild-URL';

  @override
  String get available => 'Verfügbar';

  @override
  String get unavailable => 'Nicht verfügbar';

  @override
  String get productAvailableHint => 'Produktverfügbarkeit umschalten';

  @override
  String get featuredProductHint =>
      'Zeigen Sie dieses Produkt auf der Homepage';

  @override
  String get productUpdated => 'Produkt erfolgreich aktualisiert';

  @override
  String get productCreated => 'Erfolgreich erstelltes Produkt';

  @override
  String get noProductsFound => 'Keine Produkte gefunden';

  @override
  String get noResultsFound => 'Keine Ergebnisse gefunden';

  @override
  String get deleteProduct => 'Löschen des Produkts';

  @override
  String get areYouSureYouWantToDelete =>
      'Sind Sie sicher, dass Sie löschen möchten';

  @override
  String get areYouSureYouWantToLogout =>
      'Bist du sicher, dass du dich ausloggen willst?';

  @override
  String get productDeleted => 'Gelöschtes Produkt';

  @override
  String get reservationDetails => 'Reservierung Details';

  @override
  String partyOf(Object count) {
    return 'Partei von $count';
  }

  @override
  String atTime(Object time) {
    return 'um $time';
  }

  @override
  String onDate(Object date) {
    return 'über $date';
  }

  @override
  String table(Object number) {
    return 'Tabelle $number';
  }

  @override
  String get seatInfo => 'Sitzende Informationen';

  @override
  String get noItems => 'Keine Artikel';

  @override
  String get addItem => 'Artikel hinzufügen';

  @override
  String get removeItem => 'Entfernt';

  @override
  String maxQuantity(Object quantity) {
    return 'Max. $quantity';
  }

  @override
  String minQuantity(Object quantity) {
    return 'Min. $quantity';
  }

  @override
  String get monday => 'Montag';

  @override
  String get tuesday => 'Dienstag';

  @override
  String get wednesday => 'Mittwoch';

  @override
  String get thursday => 'Donnerstag';

  @override
  String get friday => 'Freitag';

  @override
  String get saturday => 'Samstag';

  @override
  String get sunday => 'Sonntag';

  @override
  String get tryDifferentDate =>
      'Versuchen sie ein anderes datum oder eine andere partygröße.';

  @override
  String get perGuest => 'pro Gast';

  @override
  String get myFavorites => 'Meine Favoriten';

  @override
  String get favoriteMerchants => 'Händler';

  @override
  String get favoriteProviders => 'Händler (Dienstleistungen)';

  @override
  String get favoriteProducts => 'Produkte';

  @override
  String get noFavorites => 'Noch keine Favoriten';

  @override
  String get noFavoritesMessage =>
      'Tippen Sie auf das Herzsymbol eines Händlers oder Produkts, um es hier zu speichern.';

  @override
  String get noFavoriteProvidersMessage =>
      'Tippen Sie das Herz auf jeden Händler, um es hier zu retten.';

  @override
  String get noFavoriteMerchantsMessage =>
      'Tippen Sie auf das Herz in einem beliebigen Geschäft, um es hier zu retten.';

  @override
  String get noFavoriteProductsMessage =>
      'Tippen Sie das Herz auf jedes Produkt, um es hier zu speichern.';

  @override
  String get addedToFavorites => 'Zu den Favoriten hinzugefügt';

  @override
  String get removedFromFavorites => 'Aus Favoriten entfernt';

  @override
  String get favoritesTab => 'Favoriten';

  @override
  String get noGalleryImages =>
      'Es sind noch keine Bilder von Galerien verfügbar.';

  @override
  String get addOns => 'Extras';

  @override
  String get orderCompletedTitle => 'Bestellung erteilt!';

  @override
  String get orderCompletedMessage =>
      'Ihre Bestellung wurde erfolgreich aufgegeben. Sie können es in Echtzeit verfolgen.';

  @override
  String estimatedArrivalTime(Object minutes) {
    return 'Geschätzte Ankunft: $minutes min';
  }

  @override
  String get glassCardLabel => 'Glaskarte';

  @override
  String get skeletonLoading => 'Beladung...';

  @override
  String get menuCategories => 'Kategorien';

  @override
  String get popularFirst => 'Beliebter First';

  @override
  String get priceLowToHigh => 'Preis: niedrig bis hoch';

  @override
  String get priceHighToLow => 'Preis: hoch bis niedrig';

  @override
  String get filterByCategory => 'Filter nach Kategorie';

  @override
  String itemAddedToCartSuccess(Object name) {
    return '$name zum Warenkorb hinzugefügt';
  }

  @override
  String get viewFullMenuHint => 'Durchsuchen des kompletten Menüs';

  @override
  String get restaurantGallery => 'Restaurantgalerie';

  @override
  String get shareThisRestaurant => 'Teilen Sie dieses Restaurant mit Freunden';

  @override
  String get reportIssue => 'Melden Sie ein Problem';

  @override
  String get callRestaurant => 'Restaurant anrufen';

  @override
  String get wallet => 'Wallet';

  @override
  String get availableBalance => 'Verfügbarer Saldo';

  @override
  String get topUp => 'Aufladen';

  @override
  String get transactions => 'Transaktionen';

  @override
  String get recentTransactions => 'Jüngste Transaktionen';

  @override
  String get noTransactions => 'Noch keine Transaktionen';

  @override
  String get topUpToGetStarted =>
      'Füllen Sie Ihre Brieftasche auf, um zu beginnen';

  @override
  String get walletNoActivity => 'Ihre Brieftasche hat noch keine Aktivität.';

  @override
  String get selectAmount => 'Ausgewählter Betrag';

  @override
  String get bankTransfer => 'Banküberweisung';

  @override
  String get confirmTopUp => 'Bestätigt Top Up';

  @override
  String get loginToViewWallet =>
      'Bitte melden Sie sich an, um Ihre Brieftasche zu sehen';

  @override
  String get loginToViewFavorites =>
      'Bitte melden Sie sich an, um Ihre Favoriten zu sehen';

  @override
  String get loginToViewReservations =>
      'Bitte melden Sie sich an, um Ihre Reservierungen zu sehen';

  @override
  String get loginToViewServiceBookings =>
      'Bitte melden Sie sich an, um Ihre Servicebuchungen zu sehen';

  @override
  String get loginToViewOrders =>
      'Bitte melden Sie sich an, um Ihre Bestellungen zu sehen';

  @override
  String get loginToViewAddresses =>
      'Bitte melden Sie sich an, um Ihre gespeicherten Adressen zu sehen';

  @override
  String get driverDashboard => 'Dashboard';

  @override
  String get deliveryAccess => 'Ihr Zugang';

  @override
  String get deliveryAccessSubtitle => 'operatives Lieferprofil';

  @override
  String get accessManagedInAdmin =>
      'Die Rollen- und Berechtigungsverwaltung wird in Delwaqty Admin verwaltet.';

  @override
  String get ownerFullControl =>
      'Eigentümer - volle Lieferung Betriebskontrolle.';

  @override
  String get accessRole => 'Aktuelle Rolle';

  @override
  String get accessStatus => 'Status';

  @override
  String get accessUnavailable =>
      'Zugangsdetails sind derzeit nicht verfügbar.';

  @override
  String get online => 'Online';

  @override
  String get offline => 'Offline';

  @override
  String get totalDeliveries => 'Lieferungen insgesamt';

  @override
  String get earnings => 'Einnahmen';

  @override
  String get vehicleInfo => 'Fahrzeuginformationen';

  @override
  String get availableDeliveries => 'Verfügbare Lieferungen';

  @override
  String get todayRevenue => 'Die heutigen Einnahmen';

  @override
  String get pendingOrders => 'Ausstehende Bestellungen';

  @override
  String get inProgress => 'Im Gange';

  @override
  String fieldRequiredWithName(Object field) {
    return '$field ist erforderlich';
  }

  @override
  String get emailRequired => 'E-Mail ist erforderlich';

  @override
  String get emailInvalid => 'Geben Sie eine gültige E-Mail-Adresse ein';

  @override
  String get phoneRequired => 'Telefonnummer ist erforderlich';

  @override
  String get phoneInvalid => 'Geben Sie eine gültige Telefonnummer ein';

  @override
  String get passwordRequired => 'Passwort ist erforderlich';

  @override
  String get passwordTooShort => 'Das Passwort muss mindestens 8 Zeichen haben';

  @override
  String fieldMustBeAtLeast(Object field, Object min) {
    return '$field muss mindestens $min Zeichen haben';
  }

  @override
  String fieldMustBeAtMost(Object field, Object max) {
    return '$field muss höchstens $max Zeichen sein';
  }

  @override
  String get passwordsDoNotMatch => 'Passwörter passen nicht zusammen';

  @override
  String get security => 'Sicherheit';

  @override
  String get privacy => 'Datenschutz';

  @override
  String get changePassword => 'Passwort ändern';

  @override
  String get loginActivity => 'Login-Aktivität';

  @override
  String get dataPrivacy => 'Daten & Privatsphäre';

  @override
  String get locationSharing => 'Standort-Sharing';

  @override
  String get notificationPreferences => 'Anmeldepräferenzen';

  @override
  String get sharePhoneWithCaptain => 'Teilen Sie meine Nummer mit dem Kurier';

  @override
  String get sharePhoneWithCaptainSubtitle =>
      'Standardmäßig ausgeschaltet. Schalten sie es ein, um ihre nummer dem kapitän und dem laden zu zeigen, während eine bestellung unterwegs ist.';

  @override
  String get phoneShareTitle => 'Teilen Sie Ihre Nummer mit dem Kurier?';

  @override
  String get phoneShareBody =>
      'Der Kurier kann Sie anrufen, wenn er die Adresse nicht finden kann. Wir teilen es nur für diesen Auftrag.';

  @override
  String get phoneShareAction => 'Teilen Sie meine Nummer';

  @override
  String get phoneShareNotNow => 'Nicht jetzt';

  @override
  String get phoneShareDone =>
      'Ihre Nummer wird mit dem Kurier für diese Bestellung geteilt.';

  @override
  String get captainSharePhoneSetting =>
      'Teilen Sie meine Nummer mit dem Kunden';

  @override
  String get captainSharePhoneSettingSubtitle =>
      'Standardmäßig ausgeschaltet. Schalten Sie es ein, um dem Kunden Ihre Nummer anzuzeigen, während Sie liefern.';

  @override
  String get captainPhoneShareTitle => 'Teilen Sie Ihre Nummer mit dem Kunden?';

  @override
  String get captainPhoneShareBody =>
      'Sie können sie anrufen, wenn sie den pickup nicht finden können. Wir teilen es nur für diesen Auftrag.';

  @override
  String get captainPhoneShareDone =>
      'Ihre Nummer wird mit dem Kunden für diese Bestellung geteilt.';

  @override
  String get currentLocation => 'Aktueller Standort';

  @override
  String get whereTo => 'Wohin?';

  @override
  String get work => 'Arbeit';

  @override
  String get economy => 'Wirtschaft';

  @override
  String get comfort => 'Komfort';

  @override
  String get premium => 'Premium';

  @override
  String get rateDriverPrompt => 'Wie war dein Fahrer?';

  @override
  String get addFeedback => 'Füge dein Feedback hinzu...';

  @override
  String get submitRating => 'Rating einreichen';

  @override
  String get pickup => 'Abholung';

  @override
  String get dropoff => 'Abschreibung';

  @override
  String get distance => 'Entfernung';

  @override
  String get time => 'Uhrzeit';

  @override
  String get type => 'Typ';

  @override
  String get close => 'Schließen';

  @override
  String get driverArriving => 'Der Fahrer kommt an';

  @override
  String get arrived => 'Angekommen';

  @override
  String get driverEnRoute => 'Fahrer ist unterwegs';

  @override
  String get cancelReasonWrongAddress => 'Falsche Adresse eingegeben';

  @override
  String get cancelReasonChangedMind => 'Meine Meinung änderte sich';

  @override
  String get cancelReasonDriverDelay => 'Der Fahrer braucht zu lange';

  @override
  String get cancelReasonOther => 'Sonstige Gründe';

  @override
  String get cheapest => 'Billig';

  @override
  String get medium => 'Mittelklassewagen';

  @override
  String get luxury => 'Luxusauto';

  @override
  String get enterDestination => 'Anzugeben ist die Bestimmungsadresse';

  @override
  String get savedPlace => 'Aufbewahrungsort';

  @override
  String get setDestination => 'festgelegter Bestimmungsort';

  @override
  String get destination => 'Bestimmungsort';

  @override
  String get matched => 'Fahrer übereinstimmend';

  @override
  String get pleaseLogIn => 'Bitte melden Sie sich an';

  @override
  String errorWithMessage(Object message) {
    return 'Fehler: $message';
  }

  @override
  String get becomeADriver => 'Werde ein Fahrer';

  @override
  String get joinFleetSubtitle =>
      'Treten Sie unserer Flotte bei und beginnen Sie zu verdienen';

  @override
  String get registerNow => 'Jetzt registrieren';

  @override
  String get notSet => 'Nicht eingestellt';

  @override
  String get clear => 'klar';

  @override
  String get dateOfBirth => 'Geburtsdatum';

  @override
  String get dateOfBirthPrivacy =>
      'Ihr Geburtsdatum ist privat. Es wird nur verwendet, um Geburtstagsbelohnungen zu gewähren und wird niemals anderen Benutzern gezeigt.';

  @override
  String get verificationRejectedTitle => 'Prüfung abgelehnt';

  @override
  String get verificationRejectedMessage =>
      'Ihre Registrierungsunterlagen wurden abgelehnt. Bitte kontaktieren sie den support für hilfe oder versuchen sie sich erneut zu registrieren.';

  @override
  String verificationRejectionReason(Object reason) {
    return 'Grund: $reason';
  }

  @override
  String get verificationRejectReasonTitle => 'Ablehnungsgrund';

  @override
  String get verificationRejectReasonHint =>
      'Verlangt. Dies wird dem Mitglied angezeigt.';

  @override
  String get reapplyVerification => 'Wiederbeantragung';

  @override
  String get reapplyVerificationConfirmation =>
      'Bewerben Sie sich erneut mit neuen Dokumenten?';

  @override
  String get reapplyVerificationSuccess =>
      'Zur Überprüfung erneut vorgelegte Prüfung';

  @override
  String get verificationReapplyFailed =>
      'Die Überprüfung konnte nicht erneut eingereicht werden. Bitte versuchen Sie es noch einmal.';

  @override
  String get noDeliveriesAvailable => 'Keine Lieferungen verfügbar';

  @override
  String get enterValidAmount =>
      'Geben Sie einen gültigen Betrag an, der größer als Null ist';

  @override
  String get topUpSuccessful => 'Top-up erfolgreich';

  @override
  String topUpFailed(Object error) {
    return 'Top-up fehlgeschlagen: $error';
  }

  @override
  String get applePay => 'Apple Pay';

  @override
  String get noTrackingData => 'Keine Tracking-Daten';

  @override
  String get trackingUpdatesHint => 'Tracking-Updates werden hier angezeigt.';

  @override
  String get user => 'Nutzer';

  @override
  String get justNow => 'Gerade jetzt';

  @override
  String get currencySymbol => 'EGP';

  @override
  String amountWithCurrency(Object amount, Object currency) {
    return '$amount $currency';
  }

  @override
  String get goOnline => 'Gehen Sie online';

  @override
  String get goOffline => 'Offline gehen';

  @override
  String get youAreOnline => 'Sie sind online';

  @override
  String get youAreOffline => 'Sie sind offline';

  @override
  String get arrivedAtPickup => 'Angekommen bei Pickup';

  @override
  String get waitingForPassenger => 'Warten auf den Kunden';

  @override
  String get enterPickupOtp => 'Geben Sie den Pickup-Code ein';

  @override
  String get otpVerification => 'Prüfcode';

  @override
  String get invalidOtp => 'Ungültiger Code';

  @override
  String get todayEarnings => 'Heute';

  @override
  String get weeklyEarnings => 'Diese Woche';

  @override
  String get monthlyEarnings => 'Diesen Monat';

  @override
  String get withdraw => 'Rücknahme';

  @override
  String get withdrawRequest => 'Antrag auf Rücknahme';

  @override
  String get bonuses => 'Prämien';

  @override
  String get driverDocuments => 'Dokumente';

  @override
  String get drivingLicense => 'Führerschein';

  @override
  String get vehicleRegistration => 'Fahrzeugregistrierung';

  @override
  String get identityDocument => 'Identitätsdokument';

  @override
  String get uploadDocument => 'Dokument zum Hochladen';

  @override
  String get verificationPending => 'Ausstehend';

  @override
  String get rejected => 'Abgelehnt';

  @override
  String get deliveryHub => 'Liefer-Hub';

  @override
  String get vehicleManagement => 'Fahrzeugmanagement';

  @override
  String get addVehicle => 'Fahrzeug hinzufügen';

  @override
  String get vehicleModel => 'Fahrzeugmodell';

  @override
  String get vehiclePlateLabel => 'Kennnummer des Kennzeichens';

  @override
  String get vehicleColorLabel => 'Farbe';

  @override
  String get searchingForDriver =>
      'Auf der Suche nach einem nahe gelegenen Fahrer...';

  @override
  String get driverOnTheWay => 'Der Fahrer ist unterwegs';

  @override
  String get driverArrived => 'Ihr Fahrer ist angekommen';

  @override
  String get distanceLabel => 'Entfernung';

  @override
  String get minutesShort => 'min.';

  @override
  String get kmShort => 'km';

  @override
  String get savedPlaces => 'Gerettete Orte';

  @override
  String get addHome => 'Hinzufügen von Home';

  @override
  String get addWork => 'Hinzufügen von Arbeiten';

  @override
  String get homeAddress => 'Zuhause';

  @override
  String get workAddress => 'Arbeit';

  @override
  String get favoritePlaces => 'Lieblingsorte';

  @override
  String get searchDestination => 'Wohin?';

  @override
  String get confirmPickup => 'Bestätigen Pickup';

  @override
  String get promoCode => 'Promo-Code';

  @override
  String get applyPromo => 'Beantragen';

  @override
  String get promoApplied => 'Angewendete Promo';

  @override
  String get promoInvalid => 'Ungültiger Promo-Code';

  @override
  String get copyCode => 'Kopiercode';

  @override
  String get codeCopied => 'Code kopiert!';

  @override
  String get dataExported => 'Ihre Daten wurden in die Zwischenablage kopiert';

  @override
  String get cash => 'Bargeld';

  @override
  String get card => 'Karte';

  @override
  String get rateYourDriver => 'Bewerten Sie Ihren Fahrer';

  @override
  String get complaint => 'Beschwerde';

  @override
  String get fileComplaint => 'Eine Beschwerde einreichen';

  @override
  String get support => 'Support';

  @override
  String get favoriteDrivers => 'Lieblingsfahrer';

  @override
  String daysAgo(Object count) {
    return 'vor $count T.';
  }

  @override
  String hoursAgo(Object count) {
    return 'vor $count Std.';
  }

  @override
  String minutesAgo(Object count) {
    return 'vor $count Min.';
  }

  @override
  String get weekdayMon => 'Monmon';

  @override
  String get weekdayTue => 'Kabeljau';

  @override
  String get weekdayWed => 'Mi';

  @override
  String get weekdayThu => 'Thun';

  @override
  String get weekdayFri => 'Fritte';

  @override
  String get weekdaySat => 'Sattel';

  @override
  String get weekdaySun => 'Sonne';

  @override
  String get comingSoon => 'Kommt bald';

  @override
  String get builtWithLove => 'Gebaut mit Liebe vom Delwaqty Team';

  @override
  String get dataCreditsTitle => 'Datengutschriften';

  @override
  String get dataCreditsBody =>
      'Grenzen und Ortsnamen: OCHA COD-AB Ägypten (CC BY-IGO)\nOrtsnamen: GeoNames (CC BY 4.0) und OpenStreetMap-Mitwirkende (ODbL)';

  @override
  String get pageNotFound => 'Seite nicht gefunden';

  @override
  String get driverFound => 'Fahrer gefunden!';

  @override
  String get noDriversFound =>
      'Keine Fahrer in der Nähe verfügbar. Bitte versuchen Sie es gleich noch einmal.';

  @override
  String get pickupCode => 'Pick-up-Code';

  @override
  String get shareCodeWithDriver =>
      'Teilen Sie diesen Code mit Ihrem Fahrer bei Pickup';

  @override
  String get luggage => 'Gepäck';

  @override
  String get choosePayment => 'Zahlungsmethode';

  @override
  String get promoRemoved => 'Promo entfernt';

  @override
  String get confirmDestination => 'Bestimmungsort bestätigen';

  @override
  String get waitingForAcceptance =>
      'Kontaktaufnahme mit nahegelegenen Fahrern...';

  @override
  String driversNearby(Object count) {
    return '$count Fahrer in der Nähe';
  }

  @override
  String get yourDriver => 'Dein Fahrer';

  @override
  String get vehicleDetails => 'Angaben zum Fahrzeug';

  @override
  String arrivesInMinutes(Object minutes) {
    return 'Ankunft in $minutes min';
  }

  @override
  String get loadingMap => 'Ladekarte...';

  @override
  String seatsAndBags(Object bags, Object seats) {
    return '$seats Sitze, $bags Taschen';
  }

  @override
  String seatsOnly(Object seats) {
    return '$seats Sitzplätze';
  }

  @override
  String get documents => 'Dokumente';

  @override
  String get performance => 'Leistung';

  @override
  String get ratings => 'Bewertungen';

  @override
  String get navigate => 'Navigieren';

  @override
  String get arrive => 'Ankunft';

  @override
  String get incomingRequest => 'Ankommende Fahrtanfrage';

  @override
  String get estimatedEarnings => 'Geschätzte Einnahmen';

  @override
  String get acceptanceRate => 'Annahmequote';

  @override
  String get pendingWithdrawals => 'Ausstehende Rücknahmen';

  @override
  String get withdrawFunds => 'Rücknahme von Mitteln';

  @override
  String get requestWithdrawal => 'Antrag auf Rücknahme';

  @override
  String get withdrawalRequested => 'Rücknahme beantragt';

  @override
  String get earningsCredited => 'Gutgeschriebene Einnahmen';

  @override
  String get waitingForRides => 'Warten auf Lieferanfragen';

  @override
  String get goOnlineToReceive =>
      'Gehen Sie online, um Fahrtanfragen zu erhalten';

  @override
  String get arrivingAtPickup => 'Kopf zum Pickup';

  @override
  String get enterOtpToStart =>
      'Geben Sie den Code des Kunden ein, um mit der Lieferung zu beginnen';

  @override
  String get confirmArrival => 'Ich bin angekommen';

  @override
  String get away => 'weg';

  @override
  String get plateNumber => 'Kennnummer des Kennzeichens';

  @override
  String get vehicleMake => 'Fabrikat';

  @override
  String get phoneNumber => 'Nummer des Telefons';

  @override
  String get seats => 'Sitze';

  @override
  String get withdrawalMethod => 'Rücknahmemethode';

  @override
  String get minimumFareNotMet => 'Mindestlieferungsmenge nicht erfüllt';

  @override
  String get amountExceedsBalance => 'Betrag übersteigt den Saldo';

  @override
  String get enterAmount => 'Einstiegsbetrag';

  @override
  String get earningsHistory => 'Gewinnhistorie';

  @override
  String get trip => 'Reise';

  @override
  String get bonus => 'Bonus';

  @override
  String get withdrawalType => 'Rücknahme';

  @override
  String get adjustment => 'Anpassung';

  @override
  String get driverBusy => 'Sie haben bereits eine aktive Reise';

  @override
  String get done => 'Fertig';

  @override
  String get recentSearches => 'Jüngste';

  @override
  String get favorites => 'Favoriten';

  @override
  String get airport => 'Flughafen';

  @override
  String get hospital => 'Krankenhaus';

  @override
  String get shopping => 'Einkaufen';

  @override
  String get more => 'Mehr';

  @override
  String get searchResults => 'Ergebnisse';

  @override
  String get searchOnMap => 'Auf der Karte aufgestellt';

  @override
  String get chooseOnMap => 'Wählen Sie auf der Karte';

  @override
  String get saveThisPlace => 'Rettet diesen Ort';

  @override
  String get clearAll => 'Alles klar machen';

  @override
  String get networkError => 'Netzwerkfehler. Überprüfen Sie Ihre Verbindung.';

  @override
  String get replySent => 'Versendete Antwort';

  @override
  String get updatedSuccessfully => 'Erfolgreich aktualisiert';

  @override
  String get tryAgain => 'Versuchen Sie es noch einmal';

  @override
  String get addFavorite => 'Favorit hinzufügen';

  @override
  String get removeFavorite => 'Entfernt';

  @override
  String get placeSaved => 'Geretteter Platz';

  @override
  String get locationServicesOff => 'Ortungsdienste sind ausgeschaltet';

  @override
  String get rateLimitReached =>
      'Zu viele Anfragen, bitte warten Sie einen Moment';

  @override
  String get confirmLocation => 'Standort bestätigen';

  @override
  String get setOnMap => 'Auf der Karte aufgestellt';

  @override
  String get searchPlaceholderCity => 'Suche nach einem Ort oder einer Adresse';

  @override
  String get onboardingCompleted => 'Onboarding abgeschlossen';

  @override
  String get onboardingTitle => 'Lieferregistrierung';

  @override
  String get personalInfo => 'Persönliche Informationen';

  @override
  String get nationalId => 'Nationale ID-Nummer';

  @override
  String get profilePhoto => 'Profilfoto';

  @override
  String get uploadPhoto => 'Upload Foto';

  @override
  String get uploadDrivingLicense => 'Upload des Führerscheins';

  @override
  String get uploadVehicleRegistration => 'Upload Fahrzeugregistrierung';

  @override
  String get insurance => 'Versicherungen';

  @override
  String get uploadInsurance => 'Upload Versicherungsdokument';

  @override
  String get vehicleCategory => 'Fahrzeugklasse';

  @override
  String get vehicleTukTuk => 'Tuk-Tuk';

  @override
  String get vehicleTricycle => 'Dreirad';

  @override
  String get vehicleMotorcycle => 'Krafträder';

  @override
  String get vehicleScooter => 'Roller';

  @override
  String get vehicleElectricScooter => 'Elektroroller';

  @override
  String get vehicleMiniScooter => 'Mini-Scooter';

  @override
  String get vehicleBicycle => 'Fahrrad';

  @override
  String get vehicleCar => 'Fahrzeug';

  @override
  String get vehicleVan => 'Transporter';

  @override
  String get vehiclePickup => 'Abholung';

  @override
  String get vehicleLightTransport => 'Leichttransport';

  @override
  String get vehicleYear => 'Fahrzeugjahr';

  @override
  String get vehicleColor => 'Fahrzeugfarbe';

  @override
  String get next => 'Weiter';

  @override
  String get previous => 'Vorherig';

  @override
  String get submitRegistration => 'Registrierung einreichen';

  @override
  String get registrationSubmitted => 'Registrierung erfolgreich eingereicht';

  @override
  String get registrationPendingApproval =>
      'Ihre Registrierung steht noch aus, bis die Admin-Zulassung vorliegt';

  @override
  String get editVehicle => 'Edit-Fahrzeug';

  @override
  String get vehicleActive => 'Aktiv';

  @override
  String get vehicleInactive => 'inaktiv';

  @override
  String get vehicleVerified => 'Geprüft';

  @override
  String get vehicleNotVerified => 'Nicht überprüft';

  @override
  String get noVehicles => 'Noch keine Fahrzeuge zugelassen';

  @override
  String get documentManagement => 'Dokumentenmanagement';

  @override
  String get vehiclePhoto => 'Fahrzeugfoto';

  @override
  String get documentPending => 'Ausstehende Überprüfung';

  @override
  String get documentVerified => 'Geprüft';

  @override
  String get documentRejected => 'abgelehnt';

  @override
  String get noDocuments => 'Noch keine Dokumente hochgeladen';

  @override
  String get replaceDocument => 'Ersetzen des Dokuments';

  @override
  String get expiresOn => 'Läuft ab am';

  @override
  String get rejectionReason => 'Ablehnungsgrund';

  @override
  String get walletBreakdown => 'Wallet-Aufstellung';

  @override
  String get bonusBalance => 'Prämien';

  @override
  String get incentiveBalance => 'Anreize';

  @override
  String get totalWithdrawn => 'Abgerufener Gesamtbetrag';

  @override
  String get cancellationRate => 'Annullierungsrate';

  @override
  String stepOf(Object current, Object total) {
    return 'Schritt $current von $total';
  }

  @override
  String get tapToUpload => 'Tap zum Upload';

  @override
  String get uploadComingSoon =>
      'Upload-Funktionalität wird bald verfügbar sein';

  @override
  String get tawsila => 'Fahrt';

  @override
  String get tawsilaDesc => 'Buchen Sie Ihre Fahrt jederzeit';

  @override
  String get directDelivery => 'Direktlieferung';

  @override
  String get whereToDeliver => 'Wo soll ich liefern?';

  @override
  String get pickupFrom => 'Abholen von?';

  @override
  String get describeYourOrder => 'Beschreiben Sie Ihre Bestellung';

  @override
  String get requestDelivery => 'Anfrage Lieferung';

  @override
  String get superAdmin => 'SuperAdmin';

  @override
  String get deliverTo => 'Lieferung an';

  @override
  String get setMyLocation => 'Stellen Sie meinen Standort ein';

  @override
  String get placeDescription =>
      'Beschreiben Sie den Standort oder die Landmarke';

  @override
  String get placeDescriptionHint =>
      'Beispiel: Neben dem Supermarkt, Gebäude 5, Wohnung 3';

  @override
  String get customerPhone => 'Nummer des Telefons';

  @override
  String get customerPhoneHint => 'Ihre Telefonnummer für den Fahrer';

  @override
  String get saveNumber => 'Speichernummer';

  @override
  String get numberSaved => 'Telefonnummer gespeichert';

  @override
  String get shoppingList => 'Einkaufsliste';

  @override
  String get itemName => 'Name der Position';

  @override
  String get itemPrice => 'Geschätzter Preis';

  @override
  String get itemQuantity => 'Menge';

  @override
  String get approvePurchase => 'Kauf genehmigen';

  @override
  String get rejectPurchase => 'Ablehnung';

  @override
  String get totalCost => 'Gesamtkosten';

  @override
  String get serviceFee => 'Servicegebühr';

  @override
  String get grandTotal => 'Gesamtsumme';

  @override
  String get invoice => 'Rechnung';

  @override
  String get invoiceDetails => 'Angaben auf der Rechnung';

  @override
  String get previousOrders => 'Meine vorherigen Bestellungen';

  @override
  String get noPreviousOrders => 'Bisher noch keine Bestellungen';

  @override
  String get priceListReceived => 'Erhaltene Preisliste';

  @override
  String get priceListDescription =>
      'Bitte überprüfen Sie die Kosten und genehmigen Sie';

  @override
  String get orderItems => 'Bestellpositionen';

  @override
  String get priceBreakdown => 'Aufschlüsselung der Preise';

  @override
  String get deliveryCostLabel => 'Lieferung';

  @override
  String get serviceFeeLabel => 'Dienstleistungen';

  @override
  String get errorLoadingData => 'Fehler-Ladedaten';

  @override
  String get family => 'Familie';

  @override
  String get friend => 'Freund';

  @override
  String get colleague => 'Kollege';

  @override
  String get other => 'andere';

  @override
  String get call => 'Anrufen';

  @override
  String get pushNotification => 'Push';

  @override
  String get both => 'Beide';

  @override
  String get deleteContact => 'Kontakt löschen';

  @override
  String deleteContactConfirmation(Object name) {
    return 'Löschen Sie $name aus Ihren vertrauenswürdigen Kontakten?';
  }

  @override
  String get editContact => 'Kontakt bearbeiten';

  @override
  String get name => 'Name';

  @override
  String get emailOptional => 'E-Mail (fakultativ)';

  @override
  String get relationship => 'Beziehung';

  @override
  String get notificationMethod => 'Meldemethode';

  @override
  String get notificationsDisabled => 'Behinderte';

  @override
  String get editLabel => 'Bearbeiten';

  @override
  String get saveLabel => 'Sparen';

  @override
  String get deleteLabel => 'Löschung';

  @override
  String get unitKg => 'Kg';

  @override
  String get unitPiece => 'Stück';

  @override
  String get unitNone => 'Keine';

  @override
  String get pieceUnitBox => 'Karton';

  @override
  String get pieceUnitCarton => 'Karton';

  @override
  String get pieceUnitLiter => 'Liter';

  @override
  String get selectUnit => 'Einheit';

  @override
  String get weightNone => 'Keine Fraktion';

  @override
  String get weightQuarter => 'Viertelgewicht';

  @override
  String get weightHalf => 'halbes kg';

  @override
  String get weightThird => 'drittes kg';

  @override
  String get weightThreeQuarters => 'Dreiviertel kg';

  @override
  String get weightEighth => 'Achte kg';

  @override
  String get weightFifth => 'Fünftes kg';

  @override
  String get weightBundle => 'Bündel';

  @override
  String get gettingLocation => 'Anreise nach Location...';

  @override
  String get locationError => 'Konnte Ihren Standort nicht bekommen';

  @override
  String get accuracyInsufficient =>
      'Die aktuelle Genauigkeit ist unzureichend (1 m erforderlich). Bewegen Sie sich in die Nähe eines Fensters oder gehen Sie zu einem offenen Bereich und versuchen Sie es erneut.';

  @override
  String get improvingAccuracy => 'Verbesserung der Standortgenauigkeit...';

  @override
  String get retryLocation => 'Wiederholen';

  @override
  String get retryNow => 'Jetzt versuchen';

  @override
  String get trackingNotFound =>
      'Lieferung nicht gefunden. Es könnte abgesagt oder versteckt worden sein.';

  @override
  String get trackingLoadTimeout =>
      'Immer noch die Lieferung beladen. Überprüfen Sie Ihre Verbindung und versuchen Sie es erneut.';

  @override
  String get yesterday => 'Gestern';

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
      'Delwaqty ist Ihre All-in-One-Services- und Lieferplattform. Wir verbinden Sie mit den besten Restaurants und Geschäften in Ihrer Nähe für einen schnellen und zuverlässigen Service.';

  @override
  String get supportEmailAddress => 'support@delwaqty.com';

  @override
  String get driverManagement => 'Liefermanagement';

  @override
  String get active => 'Aktiv';

  @override
  String get accountDeactivated => 'Deaktiviert';

  @override
  String get searchDrivers => 'Suche nach Name oder Telefon...';

  @override
  String get noAdminDriversFound => 'Keine Fahrer gefunden';

  @override
  String get noDriversMatch => 'Keine Fahrer entsprechen Ihren Suchkriterien.';

  @override
  String get suspended => 'ausgesetzt';

  @override
  String get tripsLabel => 'Fahrten';

  @override
  String get plateLabel => 'Tafel:';

  @override
  String get searching => 'Durchsuchung';

  @override
  String get completed => 'Abgeschlossen';

  @override
  String get seated => 'Sitzen';

  @override
  String get assigned => 'Zuweisend';

  @override
  String get deliveryManagement => 'Liefermanagement';

  @override
  String get food => 'Essen';

  @override
  String get parcel => 'Paket';

  @override
  String get package => 'Paket';

  @override
  String get noDeliveriesFound => 'Keine Lieferungen gefunden';

  @override
  String get noDeliveriesCreated =>
      'Es wurden noch keine Lieferungen erstellt.';

  @override
  String get noDeliveriesSelectedType =>
      'Keine Lieferungen mit dem ausgewählten Service-Typ.';

  @override
  String get deliveryNumber => 'Lieferung #';

  @override
  String get from => 'von';

  @override
  String get to => 'bis';

  @override
  String get updateStatus => 'Aktualisierungsstatus';

  @override
  String get markPickedUp => 'Mark abgeholt';

  @override
  String get revenueOverview => 'Umsatzübersicht';

  @override
  String get revenueChart => 'Einnahmen Chart';

  @override
  String get orderTrends => 'Bestelltrends';

  @override
  String get zeroOrdersToday => '0 Bestellungen heute';

  @override
  String get peakHours => 'Hauptverkehrszeiten';

  @override
  String get topMerchants => 'Top-Kaufleute';

  @override
  String get noDataYet => 'Noch keine Daten';

  @override
  String get merchantPerformancePlaceholder =>
      'Merchant Performance Daten werden hier angezeigt.';

  @override
  String get driverPerformance => 'Lieferleistung';

  @override
  String get driverPerformancePlaceholder =>
      'Lieferleistungsmetriken werden hier angezeigt.';

  @override
  String get typeSupermarket => 'Supermarkt';

  @override
  String get typeFruits => 'Obst und Gemüse';

  @override
  String get typeMeat => 'Fleisch und Geflügel';

  @override
  String get typeSeafood => 'Meeresfrüchte';

  @override
  String get typeSweets => 'Süßigkeiten';

  @override
  String get typeClothing => 'Bekleidung';

  @override
  String get typeShoes => 'Schuhe';

  @override
  String get typeMobile => 'Mobil';

  @override
  String get typeAppliances => 'Geräte';

  @override
  String get typeCafe => 'Café';

  @override
  String get typePetShop => 'Tierhandlung';

  @override
  String get typeFitness => 'Fitness';

  @override
  String get typeGas => 'Gas';

  @override
  String get typeCarwash => 'Autowaschanlage';

  @override
  String get typePerfumes => 'Parfüms';

  @override
  String get typeAdvertising => 'Werbung und Promotion';

  @override
  String get typeSpices => 'Gewürze';

  @override
  String get typeDairy => 'Milchprodukte';

  @override
  String get typeAccessories => 'Damenaccessoires';

  @override
  String get typeButcher => 'Metzgerei';

  @override
  String get typeVegetables => 'Gemüse und Früchte';

  @override
  String get tosLastUpdated => 'Zuletzt aktualisiert: 1. Januar 2025';

  @override
  String get tosSection1Title => '1. Annahme von Bedingungen';

  @override
  String get tosSection1Body =>
      'Durch den Zugriff auf oder die Nutzung der Delwaqty-Anwendung und -Dienste erklären Sie sich damit einverstanden, an diese Nutzungsbedingungen gebunden zu sein. Wenn Sie diesen Bedingungen nicht zustimmen, nutzen Sie bitte nicht unsere Dienste. Wir behalten uns das Recht vor, diese Bedingungen jederzeit zu ändern, und die fortgesetzte Nutzung des Dienstes stellt die Annahme jeglicher Änderungen dar.';

  @override
  String get tosSection2Title => '2. Dienstbeschreibung';

  @override
  String get tosSection2Body =>
      'Delwaqty bietet eine On-Demand-Plattform, die Benutzer mit lokalen Restaurants, Geschäften und Lieferanbietern für Lebensmittellieferung, Bestelllieferung und Lieferdienste verbindet. Wir agieren als Vermittler zwischen Kunden und Dienstleistern und erbringen keine direkten Lieferdienste selbst.';

  @override
  String get tosSection3Title => '3. Benutzerkonten';

  @override
  String get tosSection3Body =>
      'Sie müssen ein Konto erstellen, um die Dienste von Delwaqty nutzen zu können. Sie sind dafür verantwortlich, die Vertraulichkeit Ihrer Kontodaten und alle Aktivitäten, die unter Ihrem Konto stattfinden, zu wahren. Sie stimmen zu, bei der Registrierung genaue und vollständige Informationen anzugeben und Ihre Kontoinformationen auf dem neuesten Stand zu halten. Sie müssen mindestens 18 Jahre alt sein, um ein Konto zu erstellen.';

  @override
  String get tosSection4Title => '4. Bestellungen & Zahlungen';

  @override
  String get tosSection4Body =>
      'Wenn Sie eine Bestellung über Delwaqty aufgeben, erklären Sie sich damit einverstanden, den an der Kasse angegebenen Gesamtbetrag zu zahlen, einschließlich des Artikelpreises, der Liefergebühr, der Servicegebühr und aller anwendbaren Steuern. Die Zahlungen erfolgen in bar an den Lieferkurier bei der Lieferung. Die Preise können je nach Standort, Nachfrage und Werbeangeboten variieren. Rückerstattungen unterliegen unserer Rückerstattungspolitik.';

  @override
  String get tosSection5Title => '5. Lieferung und Dienstleistungen';

  @override
  String get tosSection5Body =>
      'Liefer- und Serviceanfragen werden von unabhängigen Fahrern und Händlern gestellt. Delwaqty erleichtert die Verbindung, ist jedoch nicht für die Qualität, Sicherheit oder Rechtmäßigkeit der erbrachten Dienstleistungen verantwortlich. Geschätzte Liefer- und Ankunftszeiten sind ungefähr und nicht garantiert. Benutzer müssen genaue Abhol- und Abgabeorte angeben.';

  @override
  String get tosSection6Title => '6. Datenschutz';

  @override
  String get tosSection6Body =>
      'Ihre Nutzung von Delwaqty unterliegt auch unserer Datenschutzerklärung. Durch die Nutzung unserer Dienste stimmen Sie der Erhebung und Nutzung Ihrer personenbezogenen Daten zu, wie in der Datenschutzerklärung beschrieben. Wir erheben Daten, die zur Bereitstellung und Verbesserung unserer Dienstleistungen erforderlich sind, einschließlich Standortdaten für Lieferdienste.';

  @override
  String get tosSection7Title => '7. Haftungsbeschränkung';

  @override
  String get tosSection7Body =>
      'Soweit gesetzlich zulässig, haftet Delwaqty nicht für indirekte, zufällige, besondere oder Folgeschäden, die sich aus oder im Zusammenhang mit Ihrer Nutzung unserer Dienste ergeben. Unsere Gesamthaftung übersteigt nicht den Betrag, den Sie für die spezifische Dienstleistung bezahlt haben, die zu der Forderung geführt hat. Wir haften nicht für Verzögerungen, Stornierungen oder Qualitätsprobleme, die von Drittanbietern verursacht werden.';

  @override
  String get ppLastUpdated => 'Zuletzt aktualisiert: 1. Januar 2025';

  @override
  String get ppSection1Title => '1. Informationen, die wir sammeln';

  @override
  String get ppSection1Body =>
      'Wir sammeln Informationen, die Sie direkt angeben, einschließlich Ihres Namens, Ihrer E-Mail-Adresse, Ihrer Telefonnummer, Zahlungsinformationen und Lieferadressen. Wir erfassen auch Geräteinformationen wie Ihren Gerätetyp, Ihr Betriebssystem und eindeutige Gerätekennungen. Wenn Sie unsere Dienste nutzen, erfassen wir automatisch Standortdaten und Nutzungsinformationen wie Bestellhistorie und Präferenzen.';

  @override
  String get ppSection2Title => '2. Wie wir Ihre Informationen verwenden';

  @override
  String get ppSection2Body =>
      'Wir verwenden Ihre Daten, um unsere Dienstleistungen bereitzustellen, zu pflegen und zu verbessern, Transaktionen zu verarbeiten, Bestellaktualisierungen und Benachrichtigungen zu senden, Ihre Erfahrung zu personalisieren, Betrug zu erkennen und zu verhindern und mit Ihnen über Werbeaktionen und Updates zu kommunizieren. Wir können auch aggregierte und anonymisierte Daten für Analysen und Serviceverbesserungen verwenden.';

  @override
  String get ppSection3Title => '3. Standortdaten';

  @override
  String get ppSection3Body =>
      'Delwaqty erhebt und verwendet Ihre Standortdaten zur Erbringung von Lieferdiensten. Wir greifen auf Ihren Standort im Vordergrund zu, wenn Sie einen Service anfordern, und erfassen möglicherweise den ungefähren Standort im Hintergrund für die Serviceoptimierung. Sie können den Standortzugriff über Ihre Geräteeinstellungen steuern, aber die Deaktivierung des Standorts kann die Funktionalität unserer Dienste einschränken.';

  @override
  String get ppSection4Title => '4. Datenweitergabe';

  @override
  String get ppSection4Body =>
      'Wir teilen Ihre Daten nur dann mit Fahrern und Händlern, wenn dies zur Erfüllung Ihrer Bestellungen erforderlich ist (z. B. Name und Lieferadresse für die Lieferung). Wir können Daten mit Zahlungsprozessoren, Cloud-Service-Providern und Analysediensten teilen. Wir verkaufen Ihre personenbezogenen Daten nicht an Dritte für deren Marketingzwecke.';

  @override
  String get ppSection5Title => '5. Datensicherheit';

  @override
  String get ppSection5Body =>
      'Wir implementieren branchenübliche Sicherheitsmaßnahmen zum Schutz Ihrer personenbezogenen Daten, einschließlich Verschlüsselung im Transit und in Ruhe, sicherer Server und regelmäßiger Sicherheitsaudits. Während wir uns bemühen, Ihre Daten zu schützen, ist keine Methode der elektronischen Übertragung oder Speicherung zu 100% sicher und wir können keine absolute Sicherheit garantieren.';

  @override
  String get ppSection6Title => '6. Ihre Rechte';

  @override
  String get ppSection6Body =>
      'Sie haben das Recht, jederzeit über die App-Einstellungen auf Ihre persönlichen Daten zuzugreifen, sie zu korrigieren oder zu löschen. Sie können auch eine Kopie Ihrer Daten anfordern, die Marketingkommunikation deaktivieren und Ihre Datenschutzpräferenzen kontrollieren. Um diese Rechte auszuüben, kontaktieren Sie uns unter support@delwaqty.com.';

  @override
  String get ppSection7Title => '7. Privatsphäre der Kinder';

  @override
  String get ppSection7Body =>
      'Die Dienste von Delwaqty richten sich nicht an Personen unter 18 Jahren. Wir sammeln nicht wissentlich persönliche Informationen von Kindern. Wenn wir erfahren, dass ein Kind uns persönliche Informationen zur Verfügung gestellt hat, werden wir Maßnahmen ergreifen, um diese Informationen unverzüglich zu löschen.';

  @override
  String get ppSection8Title => '8. Änderung der Politik';

  @override
  String get ppSection8Body =>
      'Wir können diese Datenschutzrichtlinie von Zeit zu Zeit aktualisieren, um Änderungen unserer Praktiken oder gesetzlichen Anforderungen widerzuspiegeln. Wir werden Sie über wesentliche Änderungen informieren, indem wir die aktualisierte Richtlinie in der App und per E-Mail oder Push-Benachrichtigung veröffentlichen. Ihre fortgesetzte Nutzung des Dienstes nach Änderungen stellt die Annahme der aktualisierten Richtlinie dar.';

  @override
  String get helpSection => 'Häufig gestellte Fragen';

  @override
  String get faqQuestion1 => 'Wie man eine Bestellung aufgibt?';

  @override
  String get faqAnswer1 =>
      'Durchsuchen Sie einfach Restaurants oder Geschäfte in Ihrer Nähe, fügen Sie Artikel zu Ihrem Warenkorb hinzu, bestätigen Sie Ihre Lieferadresse und tippen Sie auf Bestellung. Sie zahlen in bar an den Kurier bei der Lieferung.';

  @override
  String get faqQuestion2 => 'Wie verfolge ich meine Bestellung?';

  @override
  String get faqAnswer2 =>
      'Sobald Ihre Bestellung bestätigt wurde, können Sie sie in Echtzeit über die Registerkarte Bestellungen verfolgen. Sie sehen den Standort des Fahrers, die geschätzte Ankunftszeit und Statusaktualisierungen bei jedem Schritt der Lieferung.';

  @override
  String get faqQuestion3 => 'Wie wird man ein Delivery Provider?';

  @override
  String get faqAnswer3 =>
      'Tippen Sie in der App auf die Option Lieferanbieter und füllen Sie das Anmeldeformular aus. Sie müssen Ihren Ausweis, Fahrzeuginformationen und Führerschein angeben. Nach der Überprüfung können Sie Lieferanfragen annehmen.';

  @override
  String get faqQuestion4 => 'Wie füge ich Geld zum Wallet hinzu?';

  @override
  String get faqAnswer4 =>
      'Gehen Sie aus dem Sidebar-Menü zum Wallet-Bereich und tippen Sie auf Top Up. Wählen Sie Ihre bevorzugte Zahlungsmethode und geben Sie den Betrag ein. Ihr Guthaben wird sofort nach erfolgreicher Zahlung aktualisiert.';

  @override
  String get faqQuestion5 => 'Wie kontaktiere ich den Support?';

  @override
  String get faqAnswer5 =>
      'Sie können unser Support-Team per E-Mail an support@delwaqty.com oder über den Abschnitt „Kontakt“ in der App erreichen. Unser Team ist 24/7 für Sie da und hilft Ihnen bei Problemen oder Fragen.';

  @override
  String get faqQuestion6 => 'Wie kann man ein Problem melden?';

  @override
  String get faqAnswer6 =>
      'Gehen Sie zu Ihrer Bestellhistorie, wählen Sie die entsprechende Bestellung aus und tippen Sie auf Problem melden. Wählen Sie die Problemkategorie, fügen Sie eine Beschreibung hinzu, und unser Team wird sie so schnell wie möglich überprüfen und antworten.';

  @override
  String get unknown => 'Unbekannt';

  @override
  String get sms => 'SMS';

  @override
  String get dispatching => 'Versand';

  @override
  String get delivering => 'In Zustellung';

  @override
  String get kmUnit => 'km';

  @override
  String get kgUnit => 'kg';

  @override
  String get mockOrderConfirmed => 'Bestellung bestätigt';

  @override
  String get mockOrderConfirmedBody =>
      'Ihre Bestellung von Al Baik wurde bestätigt und wird derzeit vorbereitet.';

  @override
  String get mockDeliveryOnWay => 'Lieferung auf dem Weg';

  @override
  String get mockDeliveryOnWayBody =>
      'Ihre Bestellung von Panda Grocery ist unterwegs. ETA: 15 min.';

  @override
  String get mockNewOffer => 'Neues Angebot verfügbar';

  @override
  String get mockNewOfferBody =>
      'Erhalten Sie 20% Rabatt auf Ihre nächste Bestellung von ausgewählten Restaurants!';

  @override
  String get mockServiceReminder => 'Diensterinnerung';

  @override
  String get mockServiceReminderBody =>
      'Ihr AC-Wartungstermin ist morgen um 10 Uhr.';

  @override
  String get mockWelcomeTitle => 'Willkommen bei Delwaqty';

  @override
  String get mockWelcomeBody =>
      'Erkunden Sie Restaurants, Geschäfte und Dienstleistungen in einer App.';

  @override
  String get driver => 'Kurier';

  @override
  String get merchant => 'Händler';

  @override
  String get merchantStaff => 'Händlerpersonal';

  @override
  String get owner => 'Eigentümer';

  @override
  String get rolePortals => 'Rollenportale';

  @override
  String get adminPanel => 'Admin-Panel';

  @override
  String get restaurant => 'Restaurant';

  @override
  String get market => 'Markt';

  @override
  String get onboarding => 'Einführung';

  @override
  String get splash => 'Spray';

  @override
  String get auth => 'Authen';

  @override
  String get roleOwner => 'Eigentümer';

  @override
  String get roleAdmin => 'Admin';

  @override
  String get typeRestaurant => 'Restaurant';

  @override
  String get typeGrocery => 'Lebensmittel';

  @override
  String get typeFlowers => 'Blumen';

  @override
  String get typeBakery => 'Backwaren';

  @override
  String get typeElectronics => 'Elektronik';

  @override
  String get typeFurniture => 'Möbel';

  @override
  String get typeMarket => 'Markt';

  @override
  String get typeFashion => 'Mode';

  @override
  String get typeHome => 'Zuhause';

  @override
  String get typeOther => 'andere';

  @override
  String get passwordUpdated => 'Password erfolgreich aktualisiert';

  @override
  String get changePasswordDescription =>
      'Aktualisieren Sie Ihr Konto-Passwort';

  @override
  String get newPassword => 'Neues Passwort';

  @override
  String get updatePassword => 'Passwort aktualisieren';

  @override
  String get enableTwoFactor => 'Zwei-Faktor-Authentifizierung aktivieren';

  @override
  String get twoFactorDescription =>
      'Fügen Sie Ihrem Konto eine zusätzliche Sicherheitsebene hinzu';

  @override
  String get twoFactorEnabled => 'Zwei-Faktor-Authentifizierung aktiviert';

  @override
  String get twoFactorDisabled => 'Zwei-Faktor-Authentifizierung deaktiviert';

  @override
  String get backupCodes => 'Backup-Codes';

  @override
  String get backupCodesInfo =>
      'Backup-Codes für die Kontowiederherstellung generieren';

  @override
  String get authenticatorApp => 'Authenticator-App';

  @override
  String get authenticatorSetup => 'Einrichten einer Authenticator App';

  @override
  String get currentTime => 'Jetzt';

  @override
  String get currentSession => 'Aktuell';

  @override
  String get exportMyData => 'Exportieren meiner Daten';

  @override
  String get exportDataDescription =>
      'Laden Sie eine Kopie Ihrer persönlichen Daten herunter';

  @override
  String get exportRequestSubmitted => 'Antrag auf Ausfuhrdaten';

  @override
  String get deleteAccount => 'Konto löschen';

  @override
  String get deleteAccountDescription =>
      'Löschen Sie Ihr Konto und Ihre Daten dauerhaft';

  @override
  String get deleteAccountConfirm =>
      'Diese Aktion kann nicht rückgängig gemacht werden. Alle Ihre Daten werden dauerhaft gelöscht.';

  @override
  String get accountDeleted => 'Dauerhaft gelöscht';

  @override
  String get dataSharing => 'Datenweitergabe';

  @override
  String get dataSharingDescription =>
      'Kontrollieren Sie, wie Ihre Daten geteilt werden';

  @override
  String get dataSharingInfo =>
      'Ihre Daten werden nur bei Bedarf mit Händlern geteilt';

  @override
  String get shareWithDriver => 'Teilen mit Driver';

  @override
  String get shareWithDriverDescription =>
      'Ermöglichen Sie den Fahrern, Ihren Standort während der Fahrten zu sehen';

  @override
  String get shareWithMerchant => 'Teilen mit Merchant';

  @override
  String get shareWithMerchantDescription =>
      'Erlauben Sie Händlern, Ihren Standort für die Lieferung zu sehen';

  @override
  String get backgroundLocation => 'Hintergrundstandort';

  @override
  String get backgroundLocationDescription =>
      'Ermöglichen Sie den Standortzugriff, wenn sich die App im Hintergrund befindet';

  @override
  String get backgroundLocationEnabled =>
      'Hintergrundstandort ermöglicht für besseren Service';

  @override
  String get locationPrivacyNote =>
      'Ihre Standortdaten werden verschlüsselt und nur zur Bereitstellung von Liefer- und Fahrdiensten verwendet.';

  @override
  String get deliveryUpdates => 'Lieferupdates';

  @override
  String get deliveryUpdatesDescription =>
      'Benachrichtigen Sie sich über Änderungen des Lieferstatus';

  @override
  String get chatMessages => 'Chat-Nachrichten';

  @override
  String get chatMessagesDescription =>
      'Werden Sie benachrichtigt, wenn Sie eine Nachricht erhalten';

  @override
  String get promotions => 'Absatzförderungen';

  @override
  String get promotionsDescription => 'Erhalten Sie Werbeangebote und Rabatte';

  @override
  String get securityAlerts => 'Sicherheitswarnungen';

  @override
  String get securityAlertsDescription =>
      'Benachrichtigen Sie sich über verdächtige Aktivitäten';

  @override
  String get somethingWentWrong =>
      'Irgendetwas ging schief. Bitte versuchen Sie es noch einmal.';

  @override
  String get locationPermissionRequired =>
      'Standortgenehmigung ist erforderlich';

  @override
  String get securityCenter => 'Sicherheitszentrum';

  @override
  String get trustedDevices => 'vertrauenswürdige Geräte';

  @override
  String get mainSection => 'Hauptbestandteil';

  @override
  String get servicesSection => 'Dienstleistungen';

  @override
  String get servicesDirectorySubtitle =>
      'Dienstleistungen, die Ihren Tag leichter machen';

  @override
  String get servicesDirectorySearchHint => 'Dienstleistung suchen...';

  @override
  String get servicesOpenNow => 'Jetzt geöffnet';

  @override
  String get servicesClosedNow => 'Geschlossen';

  @override
  String get servicesDirections => 'Route';

  @override
  String get servicesCall => 'Anrufen';

  @override
  String servicesCallWithNumber(String number) {
    return 'Anrufen · $number';
  }

  @override
  String get servicesPharmacyPhoneNote =>
      'Preise und Bestellung laufen telefonisch über die Apotheke';

  @override
  String get servicesMapNote =>
      'Die Karte gibt es nur auf der Apotheken-Kachel. Alles andere sind Pin und Adresse, das schont schwache Geräte.';

  @override
  String get allServices => 'Alle Dienstleistungen';

  @override
  String get providerServices => 'Dienstleistungen, die Sie erbringen';

  @override
  String get providerServicesHint =>
      'Wählen Sie einen oder mehrere aus - Ihre Dienste werden den Kunden gezeigt';

  @override
  String get bookingServices => 'Buchungsdienste';

  @override
  String get supportSection => 'Unterstützung';

  @override
  String get complaints => 'Beschwerden';

  @override
  String get complaintsManagement => 'Beschwerdemanagement';

  @override
  String get noComplaints => 'Noch keine Beschwerden';

  @override
  String get noComplaintsDescription =>
      'Beschwerden werden hier erscheinen, sobald sie eingereicht wurden.';

  @override
  String get submitComplaint => 'Einreichen einer Beschwerde';

  @override
  String get myComplaints => 'Meine Beschwerden';

  @override
  String get suggestions => 'Vorschläge';

  @override
  String get suggestionsProfileSubtitle =>
      'Teilen Sie Ihre Ideen zur Verbesserung der Plattform';

  @override
  String get newSuggestion => 'Neuer Vorschlag';

  @override
  String get mySuggestions => 'Meine Vorschläge';

  @override
  String get noSuggestions => 'Noch keine Vorschläge';

  @override
  String get noSuggestionsDescription =>
      'Ihre vorschläge werden hier erscheinen, sobald sie gesendet werden.';

  @override
  String get suggestionSubject => 'Thema';

  @override
  String get suggestionDescription => 'Schreiben Sie Ihren Vorschlag';

  @override
  String get suggestionCategory => 'Kategorie';

  @override
  String get suggestionCategoryGeneral => 'Generaldirektion';

  @override
  String get suggestionCategoryApp => 'Die App';

  @override
  String get suggestionCategoryFeature => 'Neues Feature';

  @override
  String get suggestionCategoryPayment => 'Zahlung';

  @override
  String get suggestionCategoryOther => 'andere';

  @override
  String get suggestionSubmit => 'Senden';

  @override
  String get suggestionSent => 'Ihr Vorschlag hat uns erreicht, danke';

  @override
  String get suggestionStatusPending => 'Neu';

  @override
  String get suggestionStatusReviewing => 'Zur Überprüfung';

  @override
  String get suggestionStatusAccepted => 'Akzeptiert';

  @override
  String get suggestionStatusRejected => 'abgelehnt';

  @override
  String get suggestionStatusImplemented => 'Umgesetzt';

  @override
  String get suggestionResolutionNote => 'Abwicklungsbescheid';

  @override
  String get suggestionFromApp => 'Aus der App';

  @override
  String get suggestionAppCustomer => 'Kunde';

  @override
  String get suggestionAppDriver => 'Kurier';

  @override
  String get suggestionAppProvider => 'Händler';

  @override
  String get suggestionAppAdmin => 'Admin';

  @override
  String get suggestionLinkedUrl => 'Linked Issue oder Task (https Link)';

  @override
  String get suggestionOpenLink => 'Offener Link';

  @override
  String get suggestionLinkInvalid =>
      'Geben Sie einen gültigen https-Link ein oder lassen Sie ihn leer';

  @override
  String get suggestionLinkTooLong =>
      'Der Link muss 500 Zeichen oder weniger sein';

  @override
  String get suggestionSaveUnconfirmed =>
      'Konnte das Save nicht bestätigen - es könnte durchgegangen sein. Überprüfen Sie die Liste und versuchen Sie es erneut.';

  @override
  String get adminSuggestionsTitle => 'Nutzervorschläge';

  @override
  String get complaintType => 'Art der Beschwerde';

  @override
  String get complaintSubmitted => 'Erfolgreich eingereichte Beschwerde';

  @override
  String get subject => 'Thema';

  @override
  String get priority => 'Priorität';

  @override
  String get addAdminNote => 'Admin-Note hinzufügen';

  @override
  String get addNote => 'Hinzufügen von Anmerkungen';

  @override
  String get escalationQueueTitle => 'Eskalationsschlange';

  @override
  String get escalationPending => 'Keine Eskalationen anhängig';

  @override
  String get noEscalationsDescription =>
      'Eskalationen werden hier erscheinen, sobald sie angehoben sind.';

  @override
  String get tamperAlertsTitle => 'Manipulationswarnungen';

  @override
  String get clientPricedSection => 'Kassenpreislinien (letzte 30 Tage)';

  @override
  String get noTamperSignals =>
      'Keine Manipulationssignale in den letzten 30 Tagen';

  @override
  String clientPricedRatioLabel(Object lines, Object pct, Object total) {
    return '$lines von $total Linien nach Kassierer ($pct%)';
  }

  @override
  String get bookingQuotePending => 'Angebotspreis bei Fertigstellung';

  @override
  String get finalPriceLabel => 'Endpreis';

  @override
  String get finalPriceRequired =>
      'Geben Sie den Endpreis ein, um diese Buchung abzuschließen';

  @override
  String get bookingErrInvalidTransition =>
      'Diese Statusänderung ist für diese Buchung nicht erlaubt';

  @override
  String get bookingErrInvalidPrice =>
      'Geben Sie einen gültigen Preis an, der größer als Null ist';

  @override
  String get bookingErrNotYours => 'Diese Buchung ist Ihnen nicht zugewiesen';

  @override
  String get bookingErrTerminal => 'Diese Buchung ist bereits geschlossen';

  @override
  String get myBookings => 'Meine Buchungen';

  @override
  String get noBookingsYet => 'Noch keine Buchungen';

  @override
  String get escalationEscalate => 'Eskalat';

  @override
  String get escalationReason => 'Eskalationsgrund';

  @override
  String get escalationReasonHint =>
      'Verlangt. Erklären Sie, warum diese Beschwerde eskaliert werden muss.';

  @override
  String get escalationRequired =>
      'Ein Grund ist erforderlich, um zu eskalieren';

  @override
  String get escalationFailed => 'Eskalation fehlgeschlagen';

  @override
  String get escalationEscalatedSuccess => 'Beschwerde eskaliert';

  @override
  String get escalationAssignedTo => 'Zuweisen an';

  @override
  String get escalationUnassigned => 'Nicht zugewiesen';

  @override
  String get escalationScoped => 'Regionale Region';

  @override
  String get escalationGlobal => 'Global';

  @override
  String get escalationOwnerQueue => 'Eigentümerwarteschlange';

  @override
  String get sanctions => 'Sanktionen';

  @override
  String get sanctionsManagement => 'Sanktionsmanagement';

  @override
  String get generalPenalties => 'Allgemeine Sanktionen';

  @override
  String get generalPenaltiesSubtitle =>
      'Sanktionen gelten für die gesamte Plattform. Nur das Besitzerkonto kann sie ändern.';

  @override
  String get cancelSuspensionPenalty => 'Wiederholte Stornierungsstrafe';

  @override
  String get cancelSuspensionPenaltyDescription =>
      'Sperrt das Kundenkonto nach der dritten Stornierung im selben Monat (Zulage: 2).';

  @override
  String get refusalSuspensionPenalty =>
      'Wiederholte Zustellungsverweigerungsstrafe';

  @override
  String get refusalSuspensionPenaltyDescription =>
      'Sperrt das Kundenkonto nach der dritten Lieferverweigerung im selben Monat (Zulage: 2 Warnungen).';

  @override
  String get editPenalty => 'Edit Strafe';

  @override
  String get suspensionDaysLabel => 'Dauer der Aussetzung (Tage)';

  @override
  String get penaltyChangeReasonHint => 'Grund für die Änderung (fakultativ)';

  @override
  String get penaltyUpdated => 'Penalty aktualisiert';

  @override
  String get ownerOnlyPenalties =>
      'Die allgemeine Strafliste steht nur dem Eigentümerkonto zur Verfügung.';

  @override
  String get invalidSuspensionDays =>
      'Dauer muss zwischen 1 und 365 Tagen liegen';

  @override
  String get noSanctions => 'Noch keine Sanktionen';

  @override
  String get noSanctionsDescription =>
      'Die Sanktionen werden hier erscheinen, sobald sie erlassen wurden.';

  @override
  String get activeOnly => 'Nur aktiv';

  @override
  String get fineAmount => 'Bußbetrag';

  @override
  String get inactive => 'inaktiv';

  @override
  String get notes => 'Anmerkungen';

  @override
  String get noActiveDrivers => 'Keine aktiven Fahrer';

  @override
  String get noActiveDriversDescription =>
      'Keine Fahrer mit aktuellen Standort-Updates.';

  @override
  String get mapView => 'Kartenansicht';

  @override
  String get mapApiKeyRequired => 'Map API-Schlüssel erforderlich';

  @override
  String get activeDriversList => 'Aktive Fahrer';

  @override
  String get supportChat => 'Support-Chat';

  @override
  String get noChatRooms => 'Keine Chatrooms';

  @override
  String get noChatRoomsDescription => 'Keine support-chat-räume verfügbar.';

  @override
  String get chatRoom => 'Chat-Raum';

  @override
  String get participants => 'Teilnehmer';

  @override
  String get noMessages => 'Noch keine Nachrichten';

  @override
  String get typeMessage => 'Geben Sie eine Nachricht ein...';

  @override
  String get closeChat => 'Chat schließen';

  @override
  String get closeChatConfirm =>
      'Bist du sicher, dass du diesen chat schließen willst?. Der Gesprächsverlauf wird nach 7 Tagen gelöscht.';

  @override
  String get closeChatConfirmTitle => 'Close Chat';

  @override
  String get chatClosed => 'Dieser chat wurde vom support-team geschlossen.';

  @override
  String get chatClosedLabel => 'Geschlossen';

  @override
  String get sendingMedia => 'Medien senden...';

  @override
  String get sendImage => 'Sendebild';

  @override
  String get sendVideo => 'Senden Sie Video';

  @override
  String get sendVoiceMessage => 'Versenden Sie Voice Message';

  @override
  String get voiceRecording => 'Aufzeichnung ... Freigabe zum Versenden';

  @override
  String get attachment => 'Anlage';

  @override
  String get voiceMessage => 'Sprachnachricht';

  @override
  String welcomeCustomerMessage(Object name) {
    return 'Willkommen bei Delwaqty Support! Ich bin $name aus dem Support-Team und werde Sie bei der Lösung Ihres Problems unterstützen.';
  }

  @override
  String get welcomeSection => 'Unterstützungsabteilung';

  @override
  String get tapToPlay => 'Tap zum Spielen';

  @override
  String get tapToRecord => 'Halten Sie die Aufzeichnung';

  @override
  String get releaseToCancel => 'Freigabe zu annullieren';

  @override
  String get voiceCallRequest => 'Sprachanrufanforderung';

  @override
  String get callAccepted => 'Angenommener Anruf';

  @override
  String get callDeclined => 'Anruf abgelehnt';

  @override
  String get acceptCall => 'Akzeptieren';

  @override
  String get declineCall => 'Rückgang';

  @override
  String get endCall => 'Endruf';

  @override
  String get callingLabel => 'Rufen Sie ...';

  @override
  String get callInProgress => 'Aufruf zur Einreichung von Vorschlägen';

  @override
  String get callDeclinedLabel => 'Anruf abgelehnt';

  @override
  String get callEndedLabel => 'Anruf beendet';

  @override
  String get deleteChat => 'Chat löschen';

  @override
  String get deleteChatRefused =>
      'Diese Unterhaltung kann nicht gelöscht werden: Bestell-Chats bleiben 30 Tage nach dem Schließen erhalten, und Löschen ist dem Inhaber oder einem Admin in seinem Bereich vorbehalten. Nutze stattdessen Schließen.';

  @override
  String get deleteChatConfirmTitle => 'Chat löschen?';

  @override
  String get deleteChatConfirm =>
      'Dieser chat und alle seine nachrichten werden dauerhaft gelöscht.';

  @override
  String get someoneIsTyping => 'Typisierung ...';

  @override
  String get chatSystemOwner => 'Eigentümer des Systems';

  @override
  String get chatToday => 'Heute';

  @override
  String get chatYesterday => 'Gestern';

  @override
  String get chatSearchInChat => 'Suche im Chat';

  @override
  String get chatMuteNotifications => 'Warnmeldungen für stumme Meldungen';

  @override
  String get chatUnmuteNotifications => 'Unmute-Meldungen';

  @override
  String get chatSwipeToCancel => 'Wischen nach links zu kündigen';

  @override
  String get chatSwipeToCancelRtl => 'Swipe-Recht auf Löschung';

  @override
  String get chatNoSearchResults => 'Keine Nachrichten passen zu Ihrer Suche';

  @override
  String get chatMuted => 'Mutiert';

  @override
  String get chatMuteScope => 'Silences Message Alerts nur innerhalb der App';

  @override
  String get emoji => 'Emoji';

  @override
  String get openImage => 'Offenes Bild';

  @override
  String get downloadImage => 'Herunterladen';

  @override
  String get imageDownloaded => 'Gespeichert bis';

  @override
  String get tapToStop => 'Tippen, um zu stoppen';

  @override
  String get customerLabel => 'Kunde';

  @override
  String get chatPermissions => 'Chat-berechtigungen.';

  @override
  String get chatPermissionsAdminSubtitle =>
      'Stimme und Medien für alle Nutzer';

  @override
  String get chatGlobalPermissions =>
      'Globale chat-funktionen (für alle benutzer).';

  @override
  String get chatGlobalPermissionsHint =>
      'Wenn eine funktion ausgeschaltet ist, verschwindet ihre schaltfläche aus jedem support-chat.';

  @override
  String get chatVoiceEnabled => 'Sprachnachrichten';

  @override
  String get chatVoiceEnabledHint =>
      'Erlauben sie das senden von sprachaufnahmen im chat.';

  @override
  String get chatMediaEnabled => 'Fotos & Videos';

  @override
  String get chatMediaEnabledHint =>
      'Erlaube das senden von bildern und videos im chat.';

  @override
  String get chatSaved => 'Gerettet';

  @override
  String get complaintNo => 'Beschwerde Nr.';

  @override
  String get startChat => 'Starten Sie Chat';

  @override
  String get newChat => 'Neuer Chat';

  @override
  String get selectRecipient =>
      'Wählen sie ein mitglied aus, mit dem sie chatten möchten.';

  @override
  String get noMembersFound => 'Keine Mitglieder gefunden';

  @override
  String get chatOriginCustomer => 'Vom Kunden';

  @override
  String get chatOriginDriver => 'Ab Lieferung';

  @override
  String get chatOriginAdmin => 'Aus dem Management';

  @override
  String get chatOriginProvider => 'Händler (Dienstleistungen)';

  @override
  String get originTag => 'Eröffnet von';

  @override
  String get noSupportRooms => 'Keine Support Chats';

  @override
  String get startSupportChatDescription =>
      'Beginnen Sie ein Gespräch mit dem Support-Team.';

  @override
  String get editProfile => 'Profil bearbeiten';

  @override
  String get username => 'Benutzername';

  @override
  String get usernameInvalid =>
      'Benutzername muss 3-30 englische Buchstaben, Ziffern oder Unterstriche sein, nicht nur Ziffern';

  @override
  String get usernameTaken =>
      'Dieser Benutzername wird übernommen. Versuchen Sie es mit einem anderen.';

  @override
  String get changePhoto => 'Änderungsfoto';

  @override
  String get chooseFromGallery => 'Wählen Sie aus Galerie';

  @override
  String get takePhoto => 'Nehmen Sie Foto';

  @override
  String get pushNotificationsTitle => 'Push-Benachrichtigungen';

  @override
  String get connectedDevices => 'Verbundene Geräte';

  @override
  String get notificationTitle => 'Titel der Anmeldung';

  @override
  String get notificationBody => 'Mitteilungsnachricht';

  @override
  String get targetTopic => 'Zielthema';

  @override
  String get sendPushGuide =>
      'Verfassen Sie Ihre Nachricht und senden Sie sie dann von der Firebase Console oder mit dem kopierten Befehl.';

  @override
  String get copyCommand => 'Kopie des FCM-Befehls';

  @override
  String get copiedToClipboard => 'Befehl kopiert ins Clipboard';

  @override
  String get sendNotification => 'Benachrichtigung senden';

  @override
  String get audience => 'Zielpublikum';

  @override
  String get audienceAll => 'Alle Benutzer';

  @override
  String get audienceCustomer => 'Kunden';

  @override
  String get audienceDriver => 'Kuriere';

  @override
  String get audienceMerchant => 'Händler';

  @override
  String get audienceAdmin => 'Administratoren';

  @override
  String get notificationType => 'Art der Anmeldung';

  @override
  String get typeInfo => 'Infos';

  @override
  String get typeWarning => 'Warnung';

  @override
  String get typeSuccess => 'Erfolgreich';

  @override
  String get typeReminder => 'Erinnerung';

  @override
  String get deepLink => 'Deep Link (optional)';

  @override
  String sentToDevices(int count) {
    return 'An $count-Geräte gesendet';
  }

  @override
  String get sendFailed => 'Versäumnis, Benachrichtigung zu senden';

  @override
  String get loadDevicesFailed =>
      'Fehlgeschlagen, um angeschlossene Geräte zu laden';

  @override
  String get broadcastNote =>
      'Sofortige In-App-Benachrichtigung in Echtzeit an angeschlossene Geräte über Supabase Realtime';

  @override
  String get devicesOnline => 'Online';

  @override
  String get devicesOffline => 'Offline';

  @override
  String get devicesReceived => 'Erhaltene Produkte';

  @override
  String get deleteAllNotifications => 'Löschen Sie alle';

  @override
  String get deleteAllNotificationsConfirm =>
      'Alle Benachrichtigungen löschen?';

  @override
  String get deleteNotification => 'Meldung löschen';

  @override
  String get chat => 'Chat';

  @override
  String get messagesTooltip => 'Nachrichten';

  @override
  String get opTitle => 'Zahlungen';

  @override
  String get opOrderTotal => 'Bestellsumme';

  @override
  String get opDeposit => 'Geforderte Einlage';

  @override
  String get opDepositNone => 'Keine Einzahlung beantragt';

  @override
  String get opPaid => 'Bezahlt';

  @override
  String get opPendingConfirm => 'Warten auf Bestätigung';

  @override
  String get opRemaining => 'Verbleibend';

  @override
  String get opPayDeposit => 'Anzahlung';

  @override
  String get opPayRemaining => 'Restzahlung';

  @override
  String get opAmountSent => 'Betrag, den Sie gesendet haben';

  @override
  String get opSendTo => 'Senden Sie das Geld an';

  @override
  String get opNoMerchantAccount =>
      'Der Händler hat noch keine Zahlungsdetails hinzugefügt. Senden sie sie aus dem support oder dem bestellungschat.';

  @override
  String get opSubmit => 'Ich schickte es';

  @override
  String get opSubmitted => 'Abgeschickt. Der Händler wird es bestätigen.';

  @override
  String get opStatusPending => 'Warten auf den Händler';

  @override
  String get opStatusConfirmed => 'Bestätigt';

  @override
  String get opStatusRejected => 'abgelehnt';

  @override
  String get opSetDeposit => 'Beantragen Sie eine Einzahlung';

  @override
  String get opPercent => 'Prozent';

  @override
  String get opFixedAmount => 'Festbetrag';

  @override
  String get opDepositSaved => 'Gesparte Einlagen';

  @override
  String get opConfirmReceived => 'Erhaltene Bestätigung';

  @override
  String get opReject => 'Ablehnung';

  @override
  String get opRejectReason => 'Grund (fakultativ)';

  @override
  String get opViewProof => 'Sichtnachweis';

  @override
  String get opMyAccounts => 'Wo Kunden Sie bezahlen';

  @override
  String get opAddAccount => 'Fügen Sie Zahlungsdetails hinzu';

  @override
  String get opNoAccounts =>
      'Noch keine Zahlungsdetails. Fügen Sie Ihre InstaPay- oder Vodafone-Cash-Nummer hinzu, damit die Kunden wissen, wohin sie die Einzahlung senden müssen.';

  @override
  String get opPaymentsButton => 'Zahlungen';

  @override
  String get opAccountSaved => 'Gerettet';

  @override
  String get opNoPayments => 'Noch keine Zahlungen';

  @override
  String get topupNoReceiver =>
      'Zahlungsdetails für diese Methode wurden noch nicht hinzugefügt. Bitte wählen Sie eine andere Methode oder versuchen Sie es später erneut.';

  @override
  String get topupSendToTitle => 'Senden Sie das Geld an';

  @override
  String get shareMerchant => 'Anteil';

  @override
  String get deliveryFeeLabel => 'Liefergebühr';

  @override
  String get minimumOrderLabel => 'Mindestanforderungen';

  @override
  String get estimatedDelivery => 'Geschätzte Lieferung';

  @override
  String get knowMore => 'Mehr erfahren';

  @override
  String get callNow => 'Jetzt anrufen';

  @override
  String get getDirections => 'Bekommen Richtungen';

  @override
  String get similarMerchants => 'Ähnliche Händler';

  @override
  String get noSimilarMerchants => 'Keine ähnlichen Händler gefunden';

  @override
  String get businessInfo => 'Business Infos';

  @override
  String get reviewPlaceholder => 'Teilen Sie Ihre Erfahrungen...';

  @override
  String searchInMerchant(Object name) {
    return 'Suche in $name...';
  }

  @override
  String showingNProducts(Object count) {
    return 'Zeigen von $count-Artikeln';
  }

  @override
  String get noResultsInMerchant => 'Keine Ergebnisse gefunden';

  @override
  String discountPercent(Object percent) {
    return '$percent % Rabatt';
  }

  @override
  String get platformCredit => 'Delwaqty-Geschenk';

  @override
  String platformCreditAutoApplied(Object amount) {
    return 'Sie haben ein Delwaqty-Geschenk von $amount EGP. Es wird automatisch von dieser Reihenfolge abgezogen.';
  }

  @override
  String get mostOrdered => 'Meistbestellt';

  @override
  String get addedToCart => 'Zum Warenkorb hinzugefügt';

  @override
  String get options => 'Optionen';

  @override
  String get calories => 'Kalorien';

  @override
  String get ingredients => 'Zutaten';

  @override
  String get preparationTime => 'Vorbereitungszeit';

  @override
  String get warnings => 'Warnungen';

  @override
  String get weight => 'Gewicht';

  @override
  String get expiryDate => 'Datum des Ablaufs';

  @override
  String get storageInstructions => 'Aufbewahrungsanweisungen';

  @override
  String get allergens => 'Allergene';

  @override
  String get serviceDuration => 'Betriebsdauer';

  @override
  String get whatsIncluded => 'Was ist inkludiert';

  @override
  String get biometricReason =>
      'Authentifizierung mit Ihrem Fingerabdruck, um fortzufahren';

  @override
  String get biometricFailed =>
      'Biometrische Authentifizierung fehlgeschlagen. Bitte versuchen Sie es noch einmal.';

  @override
  String get biometricNotAvailable =>
      'Biometrische Authentifizierung ist auf diesem Gerät nicht verfügbar';

  @override
  String get biometricLogin => 'Login mit Fingerprint';

  @override
  String get biometricLoginDescription =>
      'Verwenden Sie Ihren Fingerabdruck, um sich schnell anzumelden';

  @override
  String get fingerprintLogin => 'Login mit Fingerprint';

  @override
  String get fingerprintLoginDescription =>
      'Verwenden Sie Ihren Fingerabdruck, um sich schnell anzumelden';

  @override
  String get enableFingerprint => 'Fingerprint Login aktivieren';

  @override
  String get fingerprintEnabled => 'Fingerabdruck-Login aktiviert';

  @override
  String get fingerprintDisabled => 'Fingerabdruck-Login deaktiviert';

  @override
  String get enterPasswordForFingerprint =>
      'Geben Sie Ihr Passwort einmalig ein, um die Fingerabdruck-Anmeldung zu aktivieren';

  @override
  String get enterEmailForFingerprint =>
      'Geben Sie zuerst Ihre E-Mail ein, um den Fingerabdruck zu verwenden';

  @override
  String get noBiometricAccountSaved =>
      'Kein gespeichertes Konto hat Fingerabdruck-Login aktiviert. Melden Sie sich an und aktivieren Sie es in den Einstellungen.';

  @override
  String get biometricNotEnrolled =>
      'Auf diesem Gerät ist kein Fingerabdruck registriert. Fügen Sie eine in den Geräteeinstellungen hinzu, um das Fingerabdruck-Login zu verwenden.';

  @override
  String get enableBiometricPromptTitle => 'Fingerabdruck-Login aktivieren?';

  @override
  String get enableBiometricPromptMessage =>
      'Möchten Sie das Fingerabdruck-Login für das nächste Mal aktivieren?';

  @override
  String get enableBiometricConfirm => 'Ermöglicht';

  @override
  String get enableBiometricLater => 'Nicht jetzt';

  @override
  String get biometricEnableFailed =>
      'Es konnte kein Fingerabdruck-Login aktiviert werden. Bitte versuchen Sie es noch einmal.';

  @override
  String get biometricStaleCredentials =>
      'Biometrisches Login ist fehlgeschlagen. Das gespeicherte Login wurde aus Sicherheitsgründen zurückgesetzt. Bitte melden Sie sich mit Ihrer E-Mail und Ihrem Passwort an.';

  @override
  String get saveAccount => 'Sparkonto';

  @override
  String get savedAccounts => 'Gespeicherte Konten';

  @override
  String get savedAccountsHint =>
      'Tippen Sie auf ein gespeichertes Konto, um sich schnell anzumelden';

  @override
  String get removeAccount => 'Konto entfernen';

  @override
  String removeSavedAccountConfirm(Object email) {
    return '$email entfernen? Die Fingerabdruck-Anmeldung für dieses Konto wird ebenfalls deaktiviert.';
  }

  @override
  String get accountSaved => 'Konto gespeichert';

  @override
  String get accountRemoved => 'Konto wurde entfernt';

  @override
  String get selectAccountType => 'Wählen Sie Ihren Kontotyp';

  @override
  String get accountTypeDescription =>
      'Wählen Sie aus, wie Sie Delwaqty verwenden';

  @override
  String get userTypeCustomer => 'Kunde';

  @override
  String get userTypeCustomerDesc => 'Bestellen Sie Ihr Essen jetzt';

  @override
  String get userTypeMerchant => 'Händler';

  @override
  String get userTypeMerchantDesc => 'Verkaufen Sie Ihre Produkte mit Delwaqty';

  @override
  String get userTypeDriver => 'Lieferfahrer';

  @override
  String get userTypeDriverDesc =>
      'Liefern Sie Aufträge und verdienen Sie mit Delwaqty';

  @override
  String get userTypeProvider => 'Händler';

  @override
  String get userTypeProviderDesc =>
      'Bieten Sie Ihre Dienstleistungen professionell an';

  @override
  String get uploadIdCard => 'Nationale ID hochladen';

  @override
  String get uploadIdCardHint => 'Ein klares Foto Ihres nationalen Ausweises';

  @override
  String get uploadTradeLicense => 'Gewerbeerlaubnis hochladen';

  @override
  String get uploadTradeLicenseHint => 'Ein klares Foto Ihrer Handelslizenz';

  @override
  String get uploadDrivingLicenseHint => 'Ein klares Foto Ihres Führerscheins';

  @override
  String get uploadProfilePhoto => 'Persönliches Foto hochladen';

  @override
  String get uploadProfilePhotoHint => 'Ein aktuelles persönliches Foto';

  @override
  String get camera => 'Kamera';

  @override
  String get documentsRequired =>
      'ID und persönliches Foto sind für diesen Kontotyp erforderlich';

  @override
  String get verificationPendingTitle => 'Konto wird überprüft';

  @override
  String get verificationPendingMessage =>
      'Ihr Konto wird von der Verwaltung überprüft, bitte warten Sie.';

  @override
  String get verificationApproved => 'Zugelassen';

  @override
  String get verificationRejected => 'Abgelehnt';

  @override
  String get adminVerifications => 'Überprüfungen';

  @override
  String get verificationRequests => 'Überprüfungsanträge';

  @override
  String get approve => 'Genehmigen';

  @override
  String get noVerificationRequests => 'Keine anhängigen Überprüfungsanträge';

  @override
  String get viewDocument => 'Dokument ansehen';

  @override
  String get confirmApproveVerification =>
      'Genehmigen Sie dieses Überprüfungsersuchen?';

  @override
  String get confirmRejectVerification =>
      'Lehnen Sie diesen Überprüfungsantrag ab?';

  @override
  String get approvalSuccessful => 'Genehmigtes Konto';

  @override
  String get rejectionSuccessful => 'Konto abgelehnt';

  @override
  String get verificationDecisionFailed =>
      'Irgendetwas ging schief. Bitte versuchen Sie es noch einmal.';

  @override
  String get idCard => 'Nationale Kennung';

  @override
  String get emailConfirmationTitle => 'Überprüfen Sie Ihre E-Mail';

  @override
  String get emailVerifiedTitle => 'Ihre E-Mail wird bestätigt';

  @override
  String get emailVerifiedBody =>
      'Vielen Dank! Ihre E-Mail wurde erfolgreich bestätigt und Ihr Konto ist jetzt aktiviert. Sie können sich jetzt anmelden und alle Delwaqty-Dienste nutzen.';

  @override
  String get emailVerifiedOk => 'Weiterfahren';

  @override
  String get emailNotConfirmed =>
      'Ihre E-Mail ist noch nicht bestätigt. Überprüfen Sie Ihren Posteingang und tippen Sie auf den Aktivierungslink, den wir gesendet haben. Brauchen Sie es noch einmal?';

  @override
  String get resendActivationEmail => 'Aktivierungs-E-Mail senden';

  @override
  String get documentsSectionTitle => 'Vervollständigen Sie Ihre Verifizierung';

  @override
  String get documentsSectionMessage =>
      'Laden Sie Ihre Dokumente hoch, um Ihr Konto zur Überprüfung einzureichen.';

  @override
  String get submitDocuments => 'Vorlage von Unterlagen';

  @override
  String get documentsUploaded => 'Dokumente erfolgreich hochgeladen';

  @override
  String get documentsUploadFailed =>
      'Sie konnten keine Dokumente hochladen. Bitte versuchen Sie es noch einmal.';

  @override
  String get selectRegion => 'Wählen Sie Ihre Region';

  @override
  String get regionSearchHint => 'Gouvernements, Zentren, Dörfer durchsuchen';

  @override
  String get regions => 'Regionen';

  @override
  String get regionSaved => 'Geschützte Region';

  @override
  String get regionSelectionFailed => 'Region konnte nicht retten';

  @override
  String get regionUnavailable =>
      'Dieser Bereich steht nicht mehr zur Verfügung. Wähle einen anderen.';

  @override
  String get selectPlace => 'Wählen Sie diesen Ort';

  @override
  String get allOfEgypt => 'Ganz Ägypten';

  @override
  String get storefrontLocationRequired =>
      'Legen Sie zuerst Ihren Speicherort auf der Karte fest und speichern Sie dann.';

  @override
  String get storefrontNoLocationBody =>
      'Kunden in Ihrer Nähe können Ihren Laden nicht finden. Legen Sie seinen Platz auf der Karte von der Storefront-Seite fest.';

  @override
  String get storefrontNoLocationTitle => 'Ihr Shop hat noch keinen Standort';

  @override
  String get subRegionsEmpty => 'Es gibt keine Subregionen unter diesem Ort';

  @override
  String get regionDistrict => 'Bezirk';

  @override
  String get regionCity => 'Stadt';

  @override
  String get regionNewCity => 'Neue Stadt';

  @override
  String get regionArea => 'Fläche';

  @override
  String get notificationToday => 'Heute';

  @override
  String get notificationYesterday => 'Gestern';

  @override
  String get notificationOlder => 'älter';

  @override
  String get notificationPriorityHigh => 'hoch';

  @override
  String get loadMore => 'Mehr Ladung';

  @override
  String get campaignTitle => 'Kampagne';

  @override
  String get campaignNotFound => 'Kampagne nicht gefunden';

  @override
  String get campaignStatus => 'Status';

  @override
  String get campaignType => 'Typ';

  @override
  String get campaignDates => 'Termine';

  @override
  String get campaignDescription => 'Beschreibung';

  @override
  String get adminCommandCenter => 'Kommandozentrale';

  @override
  String get adminMembers => 'Mitglieder';

  @override
  String get adminUsersPage => 'Nutzer';

  @override
  String get adminMerchants => 'Händler';

  @override
  String get adminDrivers => 'Kuriere';

  @override
  String get permOrdersView => 'Anzeigeaufträge';

  @override
  String get permOrdersManage => 'Verwalten von Aufträgen';

  @override
  String get adminOrdersPage => 'Bestellungen';

  @override
  String get adminDeliveries => 'Lieferungen';

  @override
  String get adminEscalations => 'Eskalationen';

  @override
  String get adminFinancialCenter => 'Finanzplatz';

  @override
  String get adminTransactionLedger => 'Transaktions-Ledger';

  @override
  String get adminWalletIntelligence => 'Wallet-Analysen';

  @override
  String get adminServicePerformance => 'Serviceleistung';

  @override
  String get adminServices => 'Dienstleistungen';

  @override
  String get adminServiceCompletion => 'Abschluss des Dienstes';

  @override
  String get adminSLA => 'SLA-Einhaltung';

  @override
  String get adminServicePerformancePending => 'Anhängige Dienstleistungsdaten';

  @override
  String get adminSLAPlaceholder => 'SLA-Daten anhängig';

  @override
  String get adminServiceCompletionPending =>
      'Anhängige Daten zum Abschluss des Dienstes';

  @override
  String get adminAnalytics => 'Analytik';

  @override
  String get adminPushNotifications => 'Push-Benachrichtigungen';

  @override
  String get adminDeliveryIntelligence => 'Lieferanalysen';

  @override
  String get adminMerchantIntelligence => 'Händleranalysen';

  @override
  String get adminProviderIntelligence => 'Händleranalysen';

  @override
  String get adminSettingsPage => 'Einstellungen';

  @override
  String get adminSettingsMenu => 'Einstellungsmenü';

  @override
  String get adminPlatformConfig => 'Bahnsteigeinstellungen';

  @override
  String get adminMore => 'Aktionen';

  @override
  String get adminQuickActions => 'Schnelle Aktionen';

  @override
  String get adminOperationsSection => 'Betrieb';

  @override
  String get adminSupportSection => 'Unterstützung';

  @override
  String get adminFinancialSection => 'Finanziell';

  @override
  String get adminMarketingSection => 'Marketing';

  @override
  String get adminAdvancedSection => 'Fortgeschritten';

  @override
  String get adminCollapse => 'Collapse-Admin-Menü';

  @override
  String get adminExpand => 'Admin-Menü erweitern';

  @override
  String get adminLeadershipSection => 'Führung';

  @override
  String get adminMembersSection => 'Mitglieder';

  @override
  String get adminPlatformSection => 'Plattform';

  @override
  String get adminAdministrationSection => 'Verwaltung';

  @override
  String get adminSettingsGroupSection => 'Admin Einstellungen';

  @override
  String get adminShellMenu => 'Menü Admin';

  @override
  String get adminCommissions => 'Provisionen';

  @override
  String get adminCommissionManagement => 'Provisionen';

  @override
  String get adminCommissionManagementDesc =>
      'Konfigurieren Sie die aktiven Provisionsregeln für jeden Kontotyp, Diensttyp und Dienstkategorie';

  @override
  String get adminApprovals => 'Genehmigungen';

  @override
  String get adminApprovalsCenter => 'Genehmigungsstelle';

  @override
  String get adminApprovalsCenterDesc =>
      'Entscheiden Sie sich für ausstehende Admin-, Mitgliederlöschungs-, Sanktions-, Kampagnen- und Konfigurationsgenehmigungsanfragen';

  @override
  String get adminPersonalSettings => 'Persönliche Einstellungen';

  @override
  String get adminPersonalSettingsDesc =>
      'Präferenzen, die auf diesem Gerät gespeichert sind';

  @override
  String get adminGlobalSettings => 'Globale Plattformeinstellungen';

  @override
  String get adminGlobalSettingsDesc =>
      'Plattformweite Konfiguration, die jeden Admin betrifft';

  @override
  String get adminLanguage => 'Admin-Sprache';

  @override
  String get adminLanguageDesc =>
      'Unabhängig von der Sprache der App. Arabisch standardmäßig';

  @override
  String get commissionAccountGroup => 'Kontoarten';

  @override
  String get commissionServiceTypeGroup => 'Dienstleistungsarten';

  @override
  String get commissionServiceTypeCourier => 'Kurier';

  @override
  String get commissionServiceTypeDocumentDelivery => 'Dokumentübergabe';

  @override
  String get commissionServiceTypeFlowerDelivery => 'Blumenlieferung';

  @override
  String get commissionServiceTypeFoodDelivery => 'Lebensmittellieferung';

  @override
  String get commissionServiceTypeGroceryDelivery =>
      'Lieferung von Lebensmitteln';

  @override
  String get commissionServiceTypeMarketplaceDelivery => 'Marktplatzlieferung';

  @override
  String get commissionServiceTypePackageDelivery => 'Paketlieferung';

  @override
  String get commissionServiceTypeRetailDelivery => 'Einzelhandelslieferungen';

  @override
  String get commissionServiceTypeRide => 'Fahrt';

  @override
  String get commissionServiceCategoryGroup => 'Dienstleistungskategorien';

  @override
  String get commissionChange => 'Änderungsrate';

  @override
  String get commissionNewRate => 'Neuer Zinssatz (%)';

  @override
  String get commissionRateHint => 'Rate zwischen 0 und 50';

  @override
  String get commissionSave => 'Sparquote';

  @override
  String get commissionRateUpdated => 'Aktualisierung des Provisionszinssatzes';

  @override
  String get commissionRateFailed =>
      'Keine Aktualisierung des Provisionssatzes';

  @override
  String get commissionEffectiveFrom => 'Wirksam vom';

  @override
  String commissionScheduled(String rate, String date) {
    return 'Geplant: $rate% von $date';
  }

  @override
  String get commissionNoExpiry => 'Kein Ablauf';

  @override
  String get commissionActive => 'Aktiv';

  @override
  String get commissionHistory => 'Geschichte';

  @override
  String get commissionAccountCustomer => 'Kunden';

  @override
  String get commissionAccountAdmin => 'Bahnsteigpersonal';

  @override
  String get commissionAccountDriver => 'Kuriere';

  @override
  String get commissionAccountProvider => 'Händler';

  @override
  String get commissionAccountMerchant => 'Händler';

  @override
  String get commissionCategoryRestaurant => 'Restaurants';

  @override
  String get commissionCategoryGrocery => 'Lebensmittel';

  @override
  String get commissionCategoryMarketplace => 'Marktplatz';

  @override
  String get commissionCategoryPlumbing => 'Sanitäranlagen';

  @override
  String get commissionCategoryElectrical => 'Elektrisch';

  @override
  String get commissionCategoryCleaning => 'Reinigung';

  @override
  String get approvalRequest => 'Genehmigungsantrag';

  @override
  String get approvalRequests => 'Genehmigungsanträge';

  @override
  String get approvalDecide => 'Entscheiden';

  @override
  String get approveRequest => 'Genehmigen';

  @override
  String get rejectRequest => 'Ablehnung';

  @override
  String get rejectionReasonHint => 'Ablehnung erfordert einen Grund';

  @override
  String get approvalApproved => 'Zugelassen';

  @override
  String get approvalRejected => 'abgelehnt';

  @override
  String get approvalPending => 'Ausstehend';

  @override
  String get approvalRequestApproved => 'Antrag genehmigt';

  @override
  String get approvalRequestRejected => 'Antrag abgelehnt';

  @override
  String get approvalConfirmApprove => 'Genehmigen Sie diesen Antrag?';

  @override
  String get approvalConfirmReject => 'Lehnen Sie diesen Antrag ab?';

  @override
  String get approvalDecisionFailed => 'Gescheiterte Entscheidung über Anfrage';

  @override
  String get requestedBy => 'Aufgefordert von';

  @override
  String get requester => 'Antragsteller';

  @override
  String get reason => 'Grund';

  @override
  String get noPendingApprovals => 'Keine anhängigen Genehmigungsanträge';

  @override
  String get reqTypeAdminCreate => 'Erstellen Sie Admin';

  @override
  String get reqTypeAdminRole => 'Änderung der Admin-Rollen';

  @override
  String get reqTypeAdminRegion => 'Änderung der Admin-Region';

  @override
  String get reqTypeAdminSupervisor => 'Änderung der Aufsicht';

  @override
  String get reqTypeAdminDeactivate => 'Admin deaktivieren';

  @override
  String get reqTypeCampaign => 'Kampagnengenehmigung';

  @override
  String get reqTypeMemberBan => 'Verbot von Mitgliedern';

  @override
  String get reqTypeMemberDelete => 'Löschung von Mitgliedern';

  @override
  String get reqTypeOfferApprove => 'Genehmigung des Angebots';

  @override
  String get reqTypeOfferPublish => 'Angebot veröffentlichen';

  @override
  String get reqTypeRewardConfig => 'Änderung der Prämien-Konfiguration';

  @override
  String get periodToday => 'Heute';

  @override
  String get periodWeek => 'Diese Woche';

  @override
  String get periodMonth => 'Diesen Monat';

  @override
  String get periodQuarter => 'Dieses Quartal';

  @override
  String get periodAll => 'alle';

  @override
  String get dashGroupPlatform => 'Plattform';

  @override
  String get dashGroupOperations => 'Betrieb';

  @override
  String get dashGroupFinancial => 'Finanziell';

  @override
  String get dashGroupRisk => 'Risiko';

  @override
  String get kpiTotalUsers => 'Verwender insgesamt';

  @override
  String get kpiActiveMerchants => 'Aktive Händler';

  @override
  String get kpiOnlineDrivers => 'Online-Fahrer';

  @override
  String get kpiPendingVerification => 'Ausstehende Überprüfungen';

  @override
  String get kpiTotalOrders => 'Bestellungen insgesamt';

  @override
  String get kpiOpenComplaints => 'Offene Beschwerden';

  @override
  String get kpiActiveSanctions => 'Aktive Sanktionen';

  @override
  String get kpiTotalGmv => 'GMV insgesamt';

  @override
  String get kpiPlatformCommission => 'Plattformkommission';

  @override
  String get kpiWalletLiability => 'Wallet Haftung';

  @override
  String get kpiPaymentFailures => 'Zahlungsausfälle';

  @override
  String get kpiPendingWithdrawals => 'Ausstehende Rücknahmen';

  @override
  String get kpiCancelledOrders => 'Stornierte Aufträge';

  @override
  String get kpiPendingOrders => 'Ausstehende Aufträge';

  @override
  String get revenueGmv => 'GMV insgesamt';

  @override
  String get revenuePlatformCommission => 'Plattformkommission';

  @override
  String get revenueDeliveryGmv => 'Lieferungen GMV';

  @override
  String get operationalAlertsTitle => 'Betriebswarnungen';

  @override
  String get noOperationalAlerts => 'Keine Ausschreibungen';

  @override
  String get platformHealthy => 'Die Plattform funktioniert normal';

  @override
  String get allGovernorates => 'Alle Gouvernements';

  @override
  String get weeksAgo => 'Wo. vor';

  @override
  String get recentActivityTitle => 'Jüngste Tätigkeit';

  @override
  String get memberNotFound => 'Mitglied nicht gefunden';

  @override
  String get memberNotFoundMessage =>
      'Dieses mitglied existiert nicht oder ihnen fehlt der zugang.';

  @override
  String get unnamed => 'Unbenannt';

  @override
  String get onlineBadge => 'Online';

  @override
  String lastSeenLabel(Object time) {
    return 'Zuletzt gesehen: $time';
  }

  @override
  String get identitySection => 'Identität';

  @override
  String get userTypeLabel => 'Benutzertyp';

  @override
  String get avatarUrl => 'Avatar-URL';

  @override
  String get tradeLicense => 'Handelslizenz';

  @override
  String get verificationSection => 'Überprüfung';

  @override
  String get failedToLoad => 'Versäumnis zu laden';

  @override
  String get noVerificationAttempts => 'Keine Überprüfungsversuche';

  @override
  String get attempts => 'Versuche';

  @override
  String get reviewedBy => 'Bewertet von';

  @override
  String get approveVerification => 'Genehmigung der Verifizierung';

  @override
  String get rejectVerification => 'Verifizierung ablehnen';

  @override
  String get approvalNote => 'Fakultativer Genehmigungsvermerk';

  @override
  String get rejectionReasonRequired => 'Ablehnungsgrund *';

  @override
  String get locationSection => 'Standort';

  @override
  String get governorate => 'Provinz';

  @override
  String get coordinates => 'Koordinaten';

  @override
  String get lastLocationUpdate => 'Letzte Standortaktualisierung';

  @override
  String get activityTimelineSection => 'Zeitplan für die Tätigkeit';

  @override
  String get failedToLoadTimeline => 'Zeitleiste nicht geladen';

  @override
  String get noEventsYet => 'Noch keine Veranstaltungen';

  @override
  String get totalSpending => 'Gesamtausgaben';

  @override
  String get deliveriesSection => 'Lieferungen';

  @override
  String get merchantOrdersSection => 'Bestellungen von Händlern';

  @override
  String get jobsSection => 'Arbeitsplätze';

  @override
  String get ordersRequestsSection => 'Bestellungen & Anfragen';

  @override
  String get responseRate => 'Antwortquote';

  @override
  String get completionRate => 'Abschlussquote';

  @override
  String get serviceArea => 'Servicebereich';

  @override
  String get walletFinancialsSection => 'Wallet & Finanzen';

  @override
  String get failedToLoadFinancials => 'Gescheitert, um Finanzen zu laden';

  @override
  String get noFinancialData => 'Keine Finanzdaten';

  @override
  String get balance => 'Guthaben';

  @override
  String get availableStat => 'verfügbar';

  @override
  String get totalEarned => 'Gesamtverdienst';

  @override
  String get withdrawnStat => 'Einbehalten';

  @override
  String get commissionsStat => 'Provisionen';

  @override
  String get refunds => 'Erstattungen';

  @override
  String get earningsCommissionsSection => 'Einnahmen und Provisionen';

  @override
  String get noEarningsData => 'Keine Verdienstdaten';

  @override
  String get driverNetEarningsRecent => 'Nettoeinnahmen (letzte Reisen)';

  @override
  String get driverTripNetEarnings => 'Reiseverdienste (netto)';

  @override
  String get driverEarningsAdjustments => 'Anpassungen (Korrekturen)';

  @override
  String get driverTotalEarnings => 'Gesamterlöse';

  @override
  String get grossEarnings => 'Bruttogewinn';

  @override
  String get commissionRate => 'Provisionssatz';

  @override
  String get netEarnings => 'Nettogewinn';

  @override
  String get paid => 'Bezahlt';

  @override
  String get complaintsSection => 'Beschwerden';

  @override
  String get noComplaintsFound => 'Keine Beschwerden gefunden';

  @override
  String get resolvedStat => 'Aufgelöst';

  @override
  String get escalated => 'Eskaliert';

  @override
  String get urgent => 'Dringend';

  @override
  String get latestComplaints => 'Jüngste Beschwerden';

  @override
  String get noSupportConversations => 'Keine Supportgespräche';

  @override
  String get conversations => 'Gespräche';

  @override
  String get emergencyStat => 'Notfall';

  @override
  String get sanctionsSection => 'Sanktionen';

  @override
  String get activeSanctions => 'Aktive Sanktionen';

  @override
  String get issueSanction => 'Ausgabesanktion';

  @override
  String get sanctionType => 'Typ';

  @override
  String get warning => 'Warnung';

  @override
  String get fine => 'fein';

  @override
  String get suspension => 'Sperrung';

  @override
  String get temporaryBan => 'Vorübergehendes Verbot';

  @override
  String get permanentBan => 'Dauerhaftes Verbot';

  @override
  String get enterSanctionReason => 'Angabe des Sanktionsgrundes';

  @override
  String get issue => 'Problem';

  @override
  String get sanctionIssued => 'Verhängte Sanktion';

  @override
  String issuedBy(Object issuer) {
    return 'von $issuer';
  }

  @override
  String get revoke => 'Widerruf';

  @override
  String get revokeSanction => 'Aufhebung der Sanktion';

  @override
  String revokeQuestion(Object type) {
    return '$type widerrufen?';
  }

  @override
  String get enterRevocationReason => 'Angabe des Verfallsgrundes';

  @override
  String get sanctionRevoked => 'Aufhebung der Sanktion';

  @override
  String get documentsSection => 'Dokumente';

  @override
  String get documentSubmitted => 'Vorgelegt';

  @override
  String get adminActionsSection => 'Admin-Maßnahmen';

  @override
  String get verificationDecision => 'Überprüfungsbeschluss';

  @override
  String get restrictAccount => 'Restrict-Konto';

  @override
  String get suspendAccount => 'Sperrkonto';

  @override
  String get restoreAccount => 'Konto wiederherstellen';

  @override
  String actionAccountTitle(Object action) {
    return '$action-Konto';
  }

  @override
  String actionConfirmMessage(Object action) {
    return 'Sind Sie sicher, dass Sie dieses Konto $action möchten?';
  }

  @override
  String get enterReason => 'Eintragungsgrund';

  @override
  String get restorationUnsupported =>
      'Die Wiederherstellung wird nicht über die API unterstützt; Kontaktieren Sie den Eigentümer, um das Konto wiederherzustellen';

  @override
  String accountActionCompleted(Object action) {
    return 'Konto $action abgeschlossen';
  }

  @override
  String failedWithError(Object error) {
    return 'Fehlgeschlagen: $error';
  }

  @override
  String get submitDeletionRequest => 'Löschungsantrag einreichen';

  @override
  String get deletionRequestSubmitted =>
      'Antrag auf Löschung zur Genehmigung eingereicht';

  @override
  String get deleteAccountMessage =>
      'Dadurch wird das Mitglied dauerhaft deaktiviert und seine persönlichen Daten anonymisiert. Ein Genehmigungsantrag wird zur Überprüfung eingereicht.';

  @override
  String memberEmailLabel(Object email) {
    return 'Mitglieder-E-Mail: $email';
  }

  @override
  String get allUsersSafe => 'Alle Plattformbenutzer sind sicher';

  @override
  String get noCriticalAlerts => 'Keine kritischen Warnungen';

  @override
  String get noCriticalIssues =>
      'Keine kritischen Probleme erfordern Intervention';

  @override
  String get timeNow => 'Jetzt';

  @override
  String sinceMinutes(Object count) {
    return 'Seit $count Min.';
  }

  @override
  String sinceHours(Object count) {
    return 'Seit $count Std.';
  }

  @override
  String sinceDays(Object count) {
    return 'Seit $count T.';
  }

  @override
  String get driversSection => 'Kuriere';

  @override
  String get totalDrivers => 'Fahrer insgesamt';

  @override
  String get verifiedStat => 'Geprüft';

  @override
  String get deliveryPerformance => 'Lieferleistung';

  @override
  String get driverEarnings => 'Fahrerverdienst';

  @override
  String get withdrawalsSection => 'Rücknahmen';

  @override
  String pendingWithdrawalsCount(Object count) {
    return '$count ausstehende Auszahlungen';
  }

  @override
  String paidWithdrawalsCount(Object count) {
    return '$count bezahlte Auszahlungen';
  }

  @override
  String get revenueSummary => 'Einnahmenübersicht';

  @override
  String get commissionRules => 'Vorschriften der Provision';

  @override
  String get returnsLabel => 'Renditen';

  @override
  String get commissionRate3 => '3% Provision';

  @override
  String get realizedStat => 'Realisiert';

  @override
  String activeRulesCount(Object count) {
    return 'Aktive Regeln ($count)';
  }

  @override
  String get serviceBookingType => 'Dienstleistungen';

  @override
  String get amount => 'Betrag';

  @override
  String get commissionLabel => 'Provision';

  @override
  String get netLabel => 'Netto';

  @override
  String get totalLiability => 'Verbindlichkeiten insgesamt';

  @override
  String get merchantsByType => 'Händler nach Art';

  @override
  String get providersByCategory => 'Händler nach Kategorie';

  @override
  String get bookingsByCategory => 'Buchungen nach Kategorie';

  @override
  String get typeLabel => 'Typ';

  @override
  String get statusLabel => 'Status';

  @override
  String get completedDeliveries => 'Abgeschlossene Lieferungen';

  @override
  String get pendingDeliveries => 'Ausstehende Lieferungen';

  @override
  String get cancelledDeliveries => 'Stornierte Lieferungen';

  @override
  String get deliveryGmv => 'Lieferungen GMV';

  @override
  String get pendingWithdrawalsAmount => 'Ausstehender Auszahlungsbetrag';

  @override
  String get paidWithdrawalsAmount => 'Bezahlter Auszahlungsbetrag';

  @override
  String get status => 'Status';

  @override
  String get region => 'Region';

  @override
  String get history => 'Geschichte';

  @override
  String get lastSeen => 'Zuletzt gesehen';

  @override
  String get reasonRequired => 'Grund *';

  @override
  String get restrict => 'Beschränkung';

  @override
  String get restore => 'Wiederherstellung';

  @override
  String get submitted => 'Eingereicht';

  @override
  String get activeStat => 'Aktiv';

  @override
  String expiresIn(Object expiry) {
    return 'läuft ab $expiry';
  }

  @override
  String get onlineStat => 'Online';

  @override
  String get pendingStat => 'Ausstehend';

  @override
  String get unverified => 'Nicht verifiziert';

  @override
  String get newest => 'Neueste';

  @override
  String get oldest => 'Ältester';

  @override
  String get applyFilters => 'Filter anwenden';

  @override
  String get failedToLoadMembers => 'Versäumnis, Teile zu beladen';

  @override
  String get tryAdjustingSearch =>
      'Versuchen Sie, Ihre Suche oder Filter anzupassen.';

  @override
  String get memberProfile => 'Mitgliederprofil';

  @override
  String get sanctionTypeLabel => 'Art der Sanktion';

  @override
  String get durationDays => 'Dauer (Tage)';

  @override
  String get contact => 'Kontakt';

  @override
  String roleValueLabel(Object role) {
    return 'Rolle: $role';
  }

  @override
  String get noActiveSanctions => 'Keine aktiven Sanktionen';

  @override
  String get timeline => 'Zeitleiste';

  @override
  String get memberOperationsCenter => 'Mitglied Operations Center';

  @override
  String get selectMemberHint =>
      'Wählen Sie ein Mitglied aus, um Details anzuzeigen';

  @override
  String get allRoles => 'Alle Rollen';

  @override
  String get nameLabel => 'Name';

  @override
  String get retryLabel => 'Wiederholen';

  @override
  String failedToIssueSanction(Object error) {
    return 'Keine Sanktion: $error';
  }

  @override
  String failedToRevoke(Object error) {
    return 'Nicht widerrufen: $error';
  }

  @override
  String get amountDollars => 'Betrag (\$)';

  @override
  String get homeServiceCategoryPlumbing => 'Sanitäranlagen';

  @override
  String get homeServiceCategoryElectrical => 'Elektrisch';

  @override
  String get homeServiceCategoryCarpentry => 'Tischlerei';

  @override
  String get homeServiceCategoryACMaintenance => 'AC-Wartung';

  @override
  String get homeServiceCategoryPainting => 'Malerei';

  @override
  String get homeServiceCategoryCleaning => 'Reinigung';

  @override
  String get homeServiceCategoryPestControl => 'Schädlingsbekämpfung';

  @override
  String get homeServiceCategoryApplianceRepair => 'Gerätereparatur';

  @override
  String get homeServiceCategoryOther => 'Sonstige Dienste';

  @override
  String get bookingSentSuccessfully => 'Buchung erfolgreich verschickt';

  @override
  String get bookingErrorTryAgain => 'Fehler, versuchen Sie es erneut';

  @override
  String get chooseServiceProvider => 'Wählen Sie den Händler';

  @override
  String get errorTitle => 'Fehler';

  @override
  String get failedToLoadProviders => 'Versäumt, Händler zu laden';

  @override
  String get noProvidersAvailable => 'Keine Händler verfügbar';

  @override
  String get noAvailableProviders => 'Keine verfügbaren Händler gefunden';

  @override
  String get dateAndTimeOfBooking => 'Datum und Uhrzeit der Buchung';

  @override
  String get problemDescription => 'Problembeschreibung';

  @override
  String get explainProblemDetail => 'Erklären Sie das Problem im Detail...';

  @override
  String get additionalNotesOptional => 'Zusätzliche Anmerkungen (fakultativ)';

  @override
  String get confirmBooking => 'Buchung bestätigen';

  @override
  String get deleteAccountDirectMessage =>
      'Als Eigentümer wird dieses Konto dauerhaft gelöscht.';

  @override
  String get deleteNow => 'Jetzt löschen';

  @override
  String get memberDeletedSuccessfully => 'Account erfolgreich gelöscht';

  @override
  String ownerPermanentDeleteConfirm(Object name) {
    return 'Mitglied $name wird dauerhaft von der Plattform entfernt und kann nicht zurückkehren. Das kann nicht rückgängig gemacht werden.';
  }

  @override
  String get profileUpdated => 'Profil aktualisiert';

  @override
  String get verificationDecisionSuccessful =>
      'Überprüfungsentscheidung gespeichert';

  @override
  String get adminProfile => 'Admin-Profil';

  @override
  String get adminEarnings => 'Meine Einnahmen';

  @override
  String get adminEarningsDesc => 'Einnahmen aus Ihrer verwalteten Region';

  @override
  String get adminRole => 'Rolle';

  @override
  String get adminPosition => 'Position';

  @override
  String get adminAssignedRegion => 'Zugeordnete Region';

  @override
  String get totalEarnings => 'Gesamtgewinn';

  @override
  String get platformRevenueShare => 'Erlösanteil der Plattform';

  @override
  String get regionPerformance => 'Leistung der Region';

  @override
  String get assignSubAdmin => 'Unterverwaltung zuweisen';

  @override
  String get revokePermission => 'Erlaubnis widerrufen';

  @override
  String get grantPermission => 'Bewilligung';

  @override
  String get permissionNeedsAdminRoleFirst =>
      'Wählen Sie zuerst eine Admin-Rolle (Schritt 1). Berechtigungen werden einem Nicht-Admin-Mitglied nicht automatisch gewährt.';

  @override
  String get permissionGrantNeedsAdminRoleHint =>
      'Die Erteilung einer neuen Berechtigung erfordert zunächst eine Administratorrolle (Schritt 1). Bereits erteilte Genehmigungen können noch widerrufen werden.';

  @override
  String get permissionDelegation => 'Übertragung von Genehmigungen';

  @override
  String get deletionApprovalPending => 'Streichungsgenehmigung steht noch aus';

  @override
  String get approveDeletion => 'Genehmigung der Löschung';

  @override
  String get rejectDeletion => 'Löschung ablehnen';

  @override
  String get deletionApproved => 'Streichung genehmigt';

  @override
  String get deletionRejected => 'Streichung abgelehnt';

  @override
  String get pendingDeletions => 'Ausstehende Löschungen';

  @override
  String get ownerFullAccess => 'Full Access (Besitzer)';

  @override
  String get governorateAdmin => 'Gouverneursverwaltung';

  @override
  String get centerAdmin => 'Center-Administration';

  @override
  String get villageAdmin => 'Dorfverwaltung';

  @override
  String get countryAdmin => 'Landverwaltung';

  @override
  String get regionGovernorate => 'Provinz';

  @override
  String get regionCenter => 'Zentrum';

  @override
  String get regionVillage => 'Dorf';

  @override
  String get regionEzba => 'Ezba';

  @override
  String get regionNagaa => 'Nagaa';

  @override
  String get regionCountry => 'Land';

  @override
  String get assignRegion => 'Zuweisende Region';

  @override
  String get selectGovernorate => 'Ausgewähltes Gouvernement';

  @override
  String get selectCenter => 'Auswahlzentrum';

  @override
  String get selectVillage => 'Wählen Sie Vills';

  @override
  String get noAdmins => 'Keine Admins gefunden';

  @override
  String get noPendingDeletions => 'Keine noch ausstehenden Streichungen';

  @override
  String get allCaughtUp => 'Alles aufgeholt!';

  @override
  String get deviceUnlockTitle => 'Entsperren App';

  @override
  String get deviceUnlockSubtitle =>
      'Melden Sie sich mit Ihrem Fingerabdruck, Ihrer Geräte-PIN oder Ihrem Gesicht an';

  @override
  String get deviceUnlockAction => 'Entsperrung';

  @override
  String get deviceUnlockAnotherAccount => 'Verwenden Sie ein anderes Konto';

  @override
  String get deviceUnlockFailed =>
      'Entsperren fehlgeschlagen, versuchen Sie es erneut';

  @override
  String get deviceUnlockLockedOut =>
      'Zu viele Geräteversuche, verwenden Sie Ihr Passwort';

  @override
  String get deviceUnlockNotEnrolled =>
      'Keine biometrischen oder Produkt-Anmeldeinformationen eingeschrieben';

  @override
  String get deviceUnlockStale =>
      'Gespeicherte Anmeldeinformationen sind ungültig, melden Sie sich mit Ihrem Passwort an';

  @override
  String get deviceUnlockSignOutFailed =>
      'Konnte nicht auf diesem Telefon abmelden. Versuchen Sie es erneut oder schließen und öffnen Sie die App erneut.';

  @override
  String get adminMgmtList => 'Admin-Verwaltung';

  @override
  String get adminMgmtRefresh => 'Erfrischend';

  @override
  String get adminMgmtCreate => 'Erstellen von Admin';

  @override
  String get adminMgmtSearch => 'Such-Administratoren...';

  @override
  String get adminMgmtFilterRole => 'Rolle';

  @override
  String get adminMgmtFilterStatus => 'Status';

  @override
  String get adminMgmtFilterRegion => 'Region';

  @override
  String get adminMgmtAll => 'alle';

  @override
  String get adminMgmtRoleOwner => 'Eigentümer';

  @override
  String get adminMgmtRoleAdmin => 'Admin';

  @override
  String get adminMgmtRoleCountryAdmin => 'Landverwaltung';

  @override
  String get adminMgmtRoleGovernorateAdmin => 'Gouverneursverwaltung';

  @override
  String get adminMgmtRoleCenterAdmin => 'Zentraladministrator';

  @override
  String get adminMgmtRoleVillageAdmin => 'Dorfverwaltung';

  @override
  String get adminMgmtVerificationGrantOwnerOnly =>
      'Dieser Admin hält den Verifizierungszuschuss. Nur der Eigentümer kann sie degradieren oder deaktivieren.';

  @override
  String get adminMgmtPermSearch => 'Suchberechtigungen...';

  @override
  String get adminOwnerCheckFailed =>
      'Konnte nicht überprüfen, ob Sie der Eigentümer sind. Nur Eigentümerberechtigungen werden nicht angeboten, bis die Eigentümerprüfung erfolgreich ist; andere Aktionen werden überprüft, wenn Sie sie ausprobieren.';

  @override
  String get adminPromoteRegionRequired =>
      'Wählen Sie zuerst eine Region aus - ein Admin ohne Region ist nicht erfasst.';

  @override
  String get adminPromotePermsLoadFailed =>
      'Konnte die aktuellen Berechtigungen nicht laden. Versuchen Sie es noch einmal, bevor Sie sparen.';

  @override
  String get adminForbiddenTitle => 'Nicht zulässig';

  @override
  String get adminForbiddenBody =>
      'Sie haben keine Berechtigung, diesen Abschnitt zu öffnen.';

  @override
  String get adminMgmtListCapHint =>
      'Zeigen Sie die ersten 200 Admins. Verwenden Sie die Suche, um andere zu finden.';

  @override
  String get adminWalletConfirmTitle => 'Übertragung bestätigen';

  @override
  String get adminWalletLookupFirst =>
      'Schauen Sie zuerst den Kontoinhaber nach und bestätigen Sie dann.';

  @override
  String adminWalletConfirmBody(String amount, String holder, String balance) {
    return '$amount auf die Brieftasche von $holder anwenden? Der neue Saldo wird $balance sein.';
  }

  @override
  String get adminWalletInsufficientBalance =>
      'Diese Debit ist größer als der aktuelle Saldo, so dass es abgelehnt werden würde.';

  @override
  String get adminWalletLookupForbidden =>
      'Nur der Besitzer kann Wallet-Inhaber nachschlagen.';

  @override
  String get adminWalletAccountNotFound =>
      'Für diese ID wurde kein Account gefunden.';

  @override
  String get memberRestoreSuccess => 'Konto wiederhergestellt';

  @override
  String get memberRestoreFailed => 'Kann das Konto nicht wiederherstellen';

  @override
  String get adminMgmtStatusActive => 'Aktiv';

  @override
  String get adminMgmtStatusInactive => 'inaktiv';

  @override
  String get adminMgmtSortCreated => 'Neueste';

  @override
  String get adminMgmtSortName => 'Name';

  @override
  String get adminMgmtSortRole => 'Rolle';

  @override
  String get adminMgmtRegion => 'Region';

  @override
  String get adminMgmtUnknown => 'Unbekannt';

  @override
  String get adminMgmtPage => 'Seite';

  @override
  String get adminMgmtNoAdmins => 'Keine Admins gefunden';

  @override
  String get adminMgmtFailed => 'Betrieb fehlgeschlagen';

  @override
  String get adminMgmtCreateTitle => 'Erstellen eines Admin-Kontos';

  @override
  String get adminMgmtFullName => 'Vollständiger Name';

  @override
  String get adminMgmtEmail => 'E-Mail';

  @override
  String get adminMgmtFullNameRequired => 'Vollständiger Name ist erforderlich';

  @override
  String get adminMgmtEmailInvalid => 'Geben Sie eine gültige E-Mail ein';

  @override
  String get adminMgmtPassword => 'Passwort';

  @override
  String get adminMgmtPasswordHint => 'Mindestens 8 Zeichen';

  @override
  String get adminMgmtSelectSupervisor => 'Auswählen der Aufsichtsbehörde';

  @override
  String get adminMgmtSelectRegion => 'Auswählende Region';

  @override
  String get adminMgmtNone => 'Keine';

  @override
  String get adminMgmtCancel => 'Stornierung';

  @override
  String get adminMgmtCreateSuccess => 'Admin-Konto erstellt';

  @override
  String get adminMgmtProfile => 'Admin-Profil';

  @override
  String get adminMgmtIdentity => 'Identität';

  @override
  String get adminMgmtAccountStatus => 'Kontostatus';

  @override
  String get adminMgmtLastActivity => 'Letzte Tätigkeit';

  @override
  String get adminMgmtNotTracked => 'Nicht getrackt';

  @override
  String get adminMgmtHierarchy => 'Hierarchie';

  @override
  String get adminMgmtSupervisor => 'Aufsichtsorgan';

  @override
  String get adminMgmtChangeSupervisor => 'Change Supervisory';

  @override
  String get adminMgmtRegionScope => 'Region Anwendungsbereich';

  @override
  String get adminMgmtScopeSelf => 'Nur selbst';

  @override
  String get adminMgmtScopeDescendants => 'Selbst + Nachkommen';

  @override
  String get adminMgmtAssignRegion => 'Zuweisende Region';

  @override
  String get adminMgmtPermissions => 'Genehmigungen';

  @override
  String get adminMgmtEffective => 'Effektive Berechtigungen';

  @override
  String get adminMgmtGranted => 'Ausdrücklich gewährt';

  @override
  String get adminMgmtGrant => 'Zuschuss';

  @override
  String get adminMgmtRevoke => 'Widerruf';

  @override
  String get adminMgmtAudit => 'Audithistorie';

  @override
  String get adminMgmtNoAudit => 'Keine Audithistorie';

  @override
  String get adminMgmtDeactivate => 'Deaktivieren';

  @override
  String get adminMgmtReactivate => 'Reaktivat';

  @override
  String get adminMgmtConfirm => 'Bestätigung';

  @override
  String get adminMgmtReason => 'Grund';

  @override
  String get adminMgmtReasonHint => 'Geben Sie einen Grund für diese Aktion an';

  @override
  String get adminMgmtId => 'ID';

  @override
  String get adminMgmtStatus => 'Status';

  @override
  String get adminMgmtScope => 'Anwendungsbereich';

  @override
  String get adminMgmtNotFound => 'Admin nicht gefunden';

  @override
  String get adminMgmtAssignRole => 'Rolle zuweisen';

  @override
  String get adminMgmtSelectRole => 'Rolle auswählen';

  @override
  String get adminMgmtRoleUpdated => 'Aktualisierte Rolle';

  @override
  String get adminMgmtGrantedUpdated => 'Aktualisierung der Genehmigungen';

  @override
  String get adminMgmtNoGrants => 'Keine expliziten Zuschüsse zu widerrufen';

  @override
  String get adminMgmtRole => 'Rolle';

  @override
  String get adminMgmtRoleLabel => 'Rolle';

  @override
  String get adminMgmtCreatedAt => 'Erstellt in';

  @override
  String get adminMgmtActions => 'Aktionen';

  @override
  String get adminMgmtDeactivated => 'Admin deaktiviert';

  @override
  String get adminMgmtReactivated => 'Admin reaktiviert';

  @override
  String get adminMgmtSupervisorUpdated => 'Aufsichtsinstanz aktualisiert';

  @override
  String get adminMgmtRegionUpdated => 'Region aktualisiert';

  @override
  String get bookingSubmitted => 'Buchung erfolgreich eingereicht';

  @override
  String get bookingErrorRetry =>
      'Es ist ein Fehler aufgetreten. Bitte versuchen Sie es noch einmal.';

  @override
  String get reservations => 'Reservierungen';

  @override
  String get reset => 'Zurücksetzen';

  @override
  String get signOut => 'Abmelden';

  @override
  String get image => 'Bild';

  @override
  String get nameAr => 'Name (AR)';

  @override
  String get nameEn => 'Name (EN)';

  @override
  String get sortOrder => 'Sortierauftrag';

  @override
  String get actions => 'Aktionen';

  @override
  String get complete => 'Vollständig';

  @override
  String get upload => 'Hochladen';

  @override
  String get uploading => 'Hochladen...';

  @override
  String get descendants => 'Nachkommende';

  @override
  String get self => 'Selbstversorger';

  @override
  String get userApproved => 'Benutzer erfolgreich genehmigt';

  @override
  String get userRejected => 'Nutzer abgelehnt';

  @override
  String get adminAssigned => 'Admin zugewiesen';

  @override
  String get auditResourceServiceCategory => 'Dienstleistungskategorie';

  @override
  String get auditCommissionRateUpdated =>
      'Aktualisierung des Provisionszinssatzes';

  @override
  String get walletTxCredit => 'Kredit';

  @override
  String get walletTxDebit => 'Abbuchung';

  @override
  String get roleUpdated => 'Aktualisierte Rolle';

  @override
  String get addCategory => 'Kategorie hinzufügen';

  @override
  String get deleteCategory => 'Kategorie streichen';

  @override
  String deleteCategoryConfirm(Object name) {
    return '\"$name\" löschen? Das kann nicht rückgängig gemacht werden.';
  }

  @override
  String get adminCategories => 'Kategorien';

  @override
  String get adminCategoriesSubtitle =>
      'Verwalten von Speicherkategorien, Bildern und Anzeigereihenfolge';

  @override
  String get adminCategoriesEmpty => 'Noch keine Kategorien';

  @override
  String get adminCategoriesEmptyHint =>
      'Fügen Sie Ihre erste Kategorie hinzu, um zu beginnen';

  @override
  String get adminHomeServiceCategories => 'Home Service Kategorien';

  @override
  String get adminHomeServiceCategoriesEmpty =>
      'Noch keine Home Service Kategorien';

  @override
  String get adminVerificationsSubtitle =>
      'Überprüfung und Genehmigung oder Ablehnung von Händler- und Fahrerregistrierungen';

  @override
  String get adminVerificationsEmpty => 'Keine anhängigen Anträge';

  @override
  String adminPendingCount(Object count) {
    return '$count noch ausstehend';
  }

  @override
  String get editCategory => 'Kategorie bearbeiten';

  @override
  String get uploadImage => 'Upload-Bild';

  @override
  String get removeImage => 'Bild entfernen';

  @override
  String get cancelReservationConfirm =>
      'Sind Sie sicher, dass Sie diese Reservierung stornieren möchten?';

  @override
  String get add => 'Hinzufügen';

  @override
  String get documentUploaded => 'Dokument erfolgreich hochgeladen';

  @override
  String get sequence => 'Bestellung';

  @override
  String errorOccurred(Object error) {
    return 'Fehler: $error';
  }

  @override
  String get todayRides => 'Heutige Lieferungen';

  @override
  String get noActiveTrip => 'Keine aktive Lieferung';

  @override
  String get completedTrips => 'Abgeschlossene Lieferungen';

  @override
  String get kpiActiveDeliveries => 'Aktive Lieferungen';

  @override
  String get driverDuringTrip => 'Während der Lieferung';

  @override
  String get beforeTrip => 'Vor der Lieferung';

  @override
  String get afterTrip => 'Nach der Lieferung';

  @override
  String get duringTrip => 'Während der Lieferung';

  @override
  String get beforeTripInstructions =>
      'Bestätigen Sie die Abholadresse. Überprüfen Sie die Bestellelemente.';

  @override
  String get afterTripInstructions =>
      'Bestätigen Sie den Lieferabschluss. Sammeln Sie Feedback.';

  @override
  String get duringTripInstructions =>
      'Folgen Sie der Route. Halten Sie den Kunden auf dem Laufenden.';

  @override
  String get notifyOnRide => 'Benachrichtigung bei Lieferung';

  @override
  String get notifyOnRideDescription =>
      'Benachrichtigen Sie vertrauenswürdige Kontakte, wenn eine Lieferung beginnt';

  @override
  String get autoShareTrip => 'Auto-Share Lieferung';

  @override
  String get autoShareTripDescription =>
      'Teilen Sie die Live-Lieferung automatisch mit vertrauenswürdigen Kontakten';

  @override
  String get availability => 'Verfügbarkeit';

  @override
  String get customersCanPlaceOrders => 'Kunden können Bestellungen aufgeben';

  @override
  String get temporarilyUnavailable => 'Vorübergehend nicht verfügbar';

  @override
  String get storeOpenForBusiness => 'Store ist offen für das Geschäft';

  @override
  String get availabilityHint =>
      'Schalten Sie ab, um eine vorübergehende Schließung anzuwenden. Backend bleibt die Quelle der Wahrheit.';

  @override
  String get weeklySchedule => 'Wochenplan';

  @override
  String get noScheduleSet => 'Kein Zeitplan';

  @override
  String get configureWorkingHours =>
      'Konfigurieren Sie die Arbeitszeiten aus den Händlereinstellungen.';

  @override
  String get pendingReview => 'Ausstehende Überprüfung';

  @override
  String get notSubmitted => 'Noch nicht vorgelegt';

  @override
  String get reapply => 'Wiederbeantragung';

  @override
  String get choose => 'Wählen Sie';

  @override
  String get notUploaded => 'Nicht hochgeladen';

  @override
  String get documentsSubmittedForReview =>
      'Zur Überprüfung vorgelegte Unterlagen';

  @override
  String uploadedForReview(Object label) {
    return '$label zur Überprüfung hochgeladen';
  }

  @override
  String get replace => 'Ersetzen';

  @override
  String get license => 'Berufslizenz';

  @override
  String get certification => 'Bescheinigung';

  @override
  String get docPreview => 'Dokumentvorschau';

  @override
  String docRemoved(Object label) {
    return '$label entfernt';
  }

  @override
  String get financialCenter => 'Finanzplatz';

  @override
  String get walletBalance => 'Wallet-Guthaben';

  @override
  String get commission => 'Provision';

  @override
  String get noTransactionsYet => 'Noch keine Transaktionen.';

  @override
  String get pleaseLogInFinances =>
      'Bitte loggen Sie sich ein, um Ihre Finanzen zu sehen.';

  @override
  String get topUpAccount => 'Top-Up-Konto';

  @override
  String get accountId => 'Kontokennung';

  @override
  String get accountType => 'Kontotyp';

  @override
  String get provider => 'Händler';

  @override
  String get providerAdminLabel => 'Händler (Dienstleistungen)';

  @override
  String get note => 'Anmerkung:';

  @override
  String get directTopupSuccess => 'Erfolgreich finanziertes Konto';

  @override
  String directTopupFailed(Object reason) {
    return 'Top-up fehlgeschlagen: $reason';
  }

  @override
  String get accountIdRequired => 'Konto-ID ist erforderlich';

  @override
  String get requestTopUp => 'Top-up-Anfrage';

  @override
  String get noTopUpRequests => 'Noch keine Top-up-Anfragen.';

  @override
  String topUpRequestCreated(Object code) {
    return 'Top-up-Anfrage: $code';
  }

  @override
  String get submitRequest => 'Antrag einreichen';

  @override
  String get pendingTopups => 'Ausstehende Aufstockungen';

  @override
  String get graceLabel => 'Gnade';

  @override
  String graceUsed(Object limit, Object remaining, Object used) {
    return 'Verwendetes $used / Limit $limit ($remaining verbleibend)';
  }

  @override
  String get topUpHistory => 'Top-up-Geschichte';

  @override
  String get transferReference => 'Übertragungsnummer (fakultativ)';

  @override
  String get messageOptional => 'Meldung (fakultativ)';

  @override
  String get paymentBankTransfer => 'Banküberweisung';

  @override
  String get paymentInstapay => 'InstaPay';

  @override
  String get paymentVodafoneCash => 'Vodafone Cash';

  @override
  String get paymentWallet => 'Geldbeutel';

  @override
  String get walletPaymentFailed =>
      'Unzureichendes Wallet-Guthaben, top up first';

  @override
  String get paymentCash => 'Bargeld';

  @override
  String get proofOfPayment => 'Zahlungsnachweis';

  @override
  String get tapToAddProof => 'Tap zum Anbringen des Transfernachweises';

  @override
  String get changeProof => 'Änderungsnachweis';

  @override
  String get verification => 'Überprüfung';

  @override
  String get identity => 'Identität';

  @override
  String get exitAppTitle => 'Exit App';

  @override
  String get exitAppConfirm =>
      'Sind Sie sicher, dass Sie die App verlassen möchten?';

  @override
  String get exitApp => 'Ausfahrt';

  @override
  String get stayInApp => 'Bleiben Sie auf der Plattform';

  @override
  String get serviceOther => 'andere';

  @override
  String get noRequestsYet => 'Noch keine Anfragen';

  @override
  String get adminStartReview => 'Beginn der Überprüfung';

  @override
  String get statusPending => 'Ausstehend';

  @override
  String get statusReviewing => 'Überprüfung';

  @override
  String get statusApproved => 'Zugelassen';

  @override
  String get statusRejected => 'abgelehnt';

  @override
  String get statusCompleted => 'Abgeschlossen';

  @override
  String get statusCancelled => 'Storniert';

  @override
  String get pickupAddress => 'Abholadresse';

  @override
  String get dropoffAddress => 'Drop-off-Adresse';

  @override
  String get myRequests => 'Meine Bitten';

  @override
  String get noProvidersFound => 'Keine Händler gefunden';

  @override
  String get noProvidersNearby =>
      'Keine Händler in deiner Nähe. Versuchen Sie einen größeren Radius oder schauen Sie später zurück';

  @override
  String get searchRadius => 'Suchradius';

  @override
  String get perHour => '/ Stunde';

  @override
  String get scheduledTime => 'Fahrplanzeit (fakultativ)';

  @override
  String get openInMaps => 'Offen in Karten';

  @override
  String get chooseDateTime => 'Wählen Sie Datum & Uhrzeit';

  @override
  String get editScheduleTime => 'Bearbeiten';

  @override
  String get placeAndMap => 'Ort und Karte';

  @override
  String get openInMapsHint =>
      'Sehen Sie die Position des Fahrers auf der Karte';

  @override
  String get fillRequiredFields =>
      'Bitte füllen Sie alle erforderlichen Felder aus';

  @override
  String get enterPickupHint => 'z.B. 15 Talaat Harb St, Downtown';

  @override
  String get enterDropoffHint => 'z.B. New Cairo, Fünfte Siedlung';

  @override
  String get enterPhoneHint => 'z.B. 01012345678';

  @override
  String get enterNoteHint => 'Fakultative Anmerkung für den Fahrer';

  @override
  String get seatsLabel => 'Sitzplätze';

  @override
  String get rateProvider => 'Bewerten Sie Ihren Händler';

  @override
  String get rateService => 'Bewerten Sie diesen Service';

  @override
  String get rateUs => 'Bewerten Sie uns';

  @override
  String get moderationSection => 'Inhaltliche Moderation';

  @override
  String get adminReviewsModeration => 'Bewertungsmoderation';

  @override
  String get merchantReviews => 'Händlerbewertungen';

  @override
  String get serviceReviews => 'Servicebewertungen';

  @override
  String get deleteReviewAction => 'Löschungsprüfung';

  @override
  String get confirmDeleteReview =>
      'Löschen Sie diese Rezension und ihren Kommentar dauerhaft?';

  @override
  String get deleteMerchant => 'Löschen von Merchant';

  @override
  String get confirmDeleteMerchant =>
      'Durch das Löschen des Händlers werden alle Produkte und Bewertungen dauerhaft entfernt. Weiter so?';

  @override
  String get demoShop => 'Demoshop';

  @override
  String get markDemoShop => 'Mark als Demo Shop';

  @override
  String get unmarkDemoShop => 'Unmark Demo Shop';

  @override
  String get purgeDemoShop => 'Demo Shop vollständig entfernen';

  @override
  String get purgeDemoShopConfirm =>
      'Dadurch wird der Shop und ALLES darunter dauerhaft gelöscht: Produkte, Bestellungen, Fahrten, Bewertungen, Auszahlungen und Ledgerreihen. Das kann nicht rückgängig gemacht werden. Geben Sie den Shop-Namen unten ein, um zu bestätigen.';

  @override
  String get purgeDemoShopTypeName => 'Geben Sie den Shop-Namen ein';

  @override
  String get demoShopPurged => 'Demo-Shop komplett entfernt';

  @override
  String get demoShopPurgeFailed => 'Konnte den Demo Shop nicht entfernen';

  @override
  String get demoShopMarked => 'Markiert als Demo Shop';

  @override
  String get demoShopUnmarked => 'Demo-Markierung entfernt';

  @override
  String get deleted => 'Erfolgreich gelöscht';

  @override
  String get deleteFailed => 'Löschen fehlgeschlagen, versuchen Sie es erneut';

  @override
  String get deleteSoftFailed =>
      'Cannot hard-delete (referenziert durch vergangene Bestellungen); Artikel wurde stattdessen versteckt';

  @override
  String get checkForUpdate => 'Überprüfen Sie auf Update';

  @override
  String get checkingForUpdate => 'Überprüfen Sie auf Update...';

  @override
  String get youAreUpToDate => 'Sie sind auf der neuesten Version';

  @override
  String get updateAvailableNow => 'Eine neue Version ist verfügbar';

  @override
  String get serviceCategoryDoctor => 'Arztbuchung';

  @override
  String get serviceCategoryNurse => 'Krankenpflege';

  @override
  String get serviceCategoryTeacher => 'Tutoren';

  @override
  String get serviceCategoryBarber => 'Friseur';

  @override
  String get serviceCategoryPlumbing => 'Sanitäranlagen';

  @override
  String get serviceCategoryElectrical => 'Elektrisch';

  @override
  String get serviceCategoryCarpentry => 'Tischlerei';

  @override
  String get serviceCategoryPainting => 'Malerei';

  @override
  String get serviceCategoryCleaning => 'Reinigung';

  @override
  String get serviceCategoryAcMaintenance => 'AC-Wartung';

  @override
  String get serviceCategoryPipeChange => 'Rohrwechsel';

  @override
  String get serviceCategoryPlastering => 'Verputz';

  @override
  String get serviceCategoryCarpetCleaning => 'Teppichreinigung';

  @override
  String get serviceCategoryDishRepair => 'Reparatur der Schale';

  @override
  String get serviceCategoryPestControl => 'Schädlingsbekämpfung';

  @override
  String get serviceCategoryApplianceRepair => 'Gerätereparatur';

  @override
  String get selectAll => 'Wählen Sie alle';

  @override
  String selectedCount(int count) {
    return '$count ausgewählt';
  }

  @override
  String get adminManagementMode => 'Verwaltungsmodus';

  @override
  String get inventory => 'Bestandsaufnahme';

  @override
  String get noInventoryItems => 'Noch kein Inventar';

  @override
  String get noInventoryItemsDescription =>
      'Fügen Sie Produkte hinzu und legen Sie ihren Bestand so fest, dass Sie mit dem Tracking des Inventars beginnen.';

  @override
  String get products => 'Produkte';

  @override
  String get lowStock => 'Geringer Bestand';

  @override
  String get stockQuantity => 'Bestandsmenge';

  @override
  String get lowStockThreshold => 'Warnmeldung bei niedrigen Lagerbeständen';

  @override
  String get availableLabel => 'verfügbar';

  @override
  String get noMerchantAccount => 'Kein Händlerkonto';

  @override
  String get noMerchantAccountDescription =>
      'Dieses Konto ist noch nicht mit einem Händlergeschäft verknüpft.';

  @override
  String get refresh => 'Erfrischend';

  @override
  String get storefront => 'Ladenfront';

  @override
  String get storeIdentity => 'Speicherkennung';

  @override
  String get storeName => 'Speichername';

  @override
  String get logoUrl => 'Logo URL';

  @override
  String get deliveryPolicy => 'Lieferpolitik';

  @override
  String get storefrontAdminManaged =>
      'Liefergebühr, Mindestbestellmenge, Lieferzeit und Shop-Kategorie werden vom Administrator festgelegt.';

  @override
  String get deliveryTimeMinutes => 'Lieferzeit (Minuten)';

  @override
  String get openAlerts => 'Offen';

  @override
  String get markResolved => 'Auflösen';

  @override
  String get dismiss => 'Entlassung';

  @override
  String get auditLog => 'Prüfprotokoll';

  @override
  String get noAuditEntries => 'Keine Prüfeinträge';

  @override
  String get noAuditEntriesDescription =>
      'Die administrativen Maßnahmen werden hier angezeigt.';

  @override
  String get searchAudit => 'Suchaktionen oder Ressourcen';

  @override
  String get assignToMe => 'Beauftragen Sie mich';

  @override
  String get complaintAssignedToYou =>
      'Die Beschwerde wird Ihnen nun zugewiesen.';

  @override
  String get bookings => 'Buchungen';

  @override
  String get slaCompliance => 'SLA';

  @override
  String get deliveryRides => 'Fahrgeschäfte';

  @override
  String get deliveryDetails => 'Lieferdetails';

  @override
  String get otpPrompt => 'Geben Sie den Bestätigungscode ein';

  @override
  String get arriveAtPickup => 'Angekommen bei Pickup';

  @override
  String get startDelivery => 'Beginn der Lieferung';

  @override
  String get completeDelivery => 'Vollständige Lieferung';

  @override
  String get orderNotFound => 'Bestellung nicht gefunden';

  @override
  String get items => 'Positionen';

  @override
  String get fare => 'Fahrpreis';

  @override
  String expectedMinutes(Object minutes) {
    return '$minutes Min.';
  }

  @override
  String expectedKm(Object km) {
    return '$km km';
  }

  @override
  String get selectServiceProvider => 'Wählen Sie einen Händler';

  @override
  String get noProvidersDescription =>
      'Für diese Kategorie wurden keine Händler gefunden.';

  @override
  String get bookingDateTime => 'Datum und Uhrzeit der Buchung';

  @override
  String get problemDescriptionHint =>
      'Beschreiben Sie das Problem im Detail...';

  @override
  String get additionalNotes => 'Zusätzliche Anmerkungen (fakultativ)';

  @override
  String get submitSettlement => 'Abrechnung einreichen';

  @override
  String get instapay => 'InstaPay';

  @override
  String get settlementSubmitted => 'Abrechnung eingereicht';

  @override
  String get settlements => 'Abrechnungen';

  @override
  String get addPlatformReceivingAccount =>
      'Plattform-Empfangskonto hinzufügen';

  @override
  String get receivingAccountAdded => 'Zusätzliches Empfängerkonto';

  @override
  String get addReceivingWallet => 'Empfänger-Wallet hinzufügen';

  @override
  String get receivingWalletAdded => 'Empfangende Brieftasche hinzugefügt';

  @override
  String get receivingAccounts => 'Empfängerkonten';

  @override
  String get globalFinancialAudit => 'Globale Finanzprüfung';

  @override
  String get byRegion => 'Nach Regionen';

  @override
  String get recentCollections => 'Jüngste Sammlungen';

  @override
  String get recentSettlements => 'Letzte Abrechnungen';

  @override
  String get graceLimitUpdated => 'Grace Limit aktualisiert';

  @override
  String get graceManagement => 'Kulanzverwaltung';

  @override
  String get fetch => 'Abrufen';

  @override
  String get updateGraceLimit => 'Kulanzlimit aktualisieren';

  @override
  String get regionalCollections => 'Regionale Sammlungen';

  @override
  String get settlementApproved => 'Abrechnung genehmigt';

  @override
  String get settlementRejected => 'Abrechnung abgelehnt';

  @override
  String get confirmApprove => 'Genehmigen';

  @override
  String get confirmReject => 'Ablehnung';

  @override
  String get areYouSure => 'Sind Sie sicher?';

  @override
  String get topupApproved => 'Top-up genehmigt';

  @override
  String get topupRejected => 'Top-up abgelehnt';

  @override
  String get rejectReason => 'Ablehnungsgrund';

  @override
  String get reviewedByAdmin => 'Bewertet von Admin';

  @override
  String topupConfirmBody(Object amount, Object symbol) {
    return 'Genehmigen Sie das Top-up von $amount $symbol? Es wird sofort der Mitglieder-Wallet gutgeschrieben.';
  }

  @override
  String get approveConfirmBody =>
      'Diese Abrechnung genehmigen? Der Betrag wird freigegeben.';

  @override
  String get rejectConfirmBody =>
      'Lehnen Sie diese Einigung ab? Dies kann von diesem Bildschirm nicht rückgängig gemacht werden.';

  @override
  String get approveDeletionTitle => 'Genehmigen Sie die Löschung des Kontos?';

  @override
  String get approveDeletionBody =>
      'Dadurch werden das Mitgliedskonto und dessen Daten dauerhaft gelöscht. Es kann nicht rückgängig gemacht werden.';

  @override
  String get rejectDeletionTitle => 'Lehnen Sie diesen Löschantrag ab?';

  @override
  String get permanentActionWarning => 'Diese Aktion ist permanent';

  @override
  String suspendDriverBody(Object name) {
    return '$name aussetzen? Sie werden aufhören, Lieferangebote zu erhalten, bis sie reaktiviert werden.';
  }

  @override
  String get operationFailed => 'Betrieb fehlgeschlagen';

  @override
  String get nameInArabic => 'Name auf Arabisch';

  @override
  String get categoryName => 'Bezeichnung der Kategorie';

  @override
  String get increase => 'Erhöhung';

  @override
  String get decrease => 'Abnahme';

  @override
  String get showPassword => 'Passwort anzeigen';

  @override
  String get moveUp => 'Steigen Sie nach oben';

  @override
  String get openDetails => 'Offene Angaben';

  @override
  String get errorTimeout =>
      'Der Antrag hat zu lange gedauert. Bitte versuchen Sie es noch einmal.';

  @override
  String get errorUnauthenticated =>
      'Ihre Sitzung ist abgelaufen. Bitte melden Sie sich erneut an.';

  @override
  String get errorForbidden => 'Sie haben keine Erlaubnis, das zu tun.';

  @override
  String get unsupportedImageType =>
      'Dieser Dateityp wird nicht unterstützt. Wählen Sie ein Foto';

  @override
  String get imageTooLarge =>
      'Das Foto ist zu groß. Es müssen 5 MB oder weniger';

  @override
  String get errorNotFound => 'Dieser Artikel ist nicht mehr verfügbar.';

  @override
  String get errorConflict =>
      'Etwas hat sich geändert, während du gearbeitet hast. Erfrischen und versuchen Sie es erneut.';

  @override
  String get errorServerIssue =>
      'Es ist ein Serverfehler aufgetreten. Bitte versuchen Sie es gleich noch einmal.';

  @override
  String get adminDashboardOverview => 'Dashboard Übersicht';

  @override
  String get adminDashboardOverviewSubtitle =>
      'Live-Plattformzähler auf einen Blick';

  @override
  String get adminLoadingLiveStats => 'Live-Statistiken laden...';

  @override
  String get adminTotalUsers => 'Nutzer insgesamt';

  @override
  String get adminTotalMerchants => 'Händler insgesamt';

  @override
  String get adminTotalOrders => 'Bestellungen insgesamt';

  @override
  String get adminActiveDrivers => 'Aktive Fahrer';

  @override
  String get adminServiceBookings => 'Servicebuchungen';

  @override
  String get noSettlementsYet => 'Noch keine Abrechnungen.';

  @override
  String get submitSettlementHint =>
      'Reichen Sie eine Abrechnung ein, um gesammelte Gelder zu bewegen.';

  @override
  String get lookupAccount => 'Lookup-Konto';

  @override
  String get noGraceAccount => 'Kein Konto';

  @override
  String get graceAccountHint =>
      'Geben Sie eine gültige UUID ein, um das Gnadenlimit zu verwalten.';

  @override
  String get currentGrace => 'Aktuelle Grace';

  @override
  String get platformReceivingAccounts => 'Plattformempfangskonten';

  @override
  String get methodType => 'Art der Methode';

  @override
  String get displayNameLabel => 'Anzeigename';

  @override
  String get accountNameLabel => 'Kontoname';

  @override
  String get accountNumberLabel => 'Kontonummer';

  @override
  String get walletNumberLabel => 'Wallet-Nummer';

  @override
  String get instructionsLabel => 'Anweisungen';

  @override
  String get regionIdLabel => 'Regionskennung (UUID)';

  @override
  String get addLabel => 'Hinzufügen';

  @override
  String get rejectTopUpTitle => 'Top-Up ablehnen';

  @override
  String get rejectTopUpReasonHint => 'Grund (erforderlich)';

  @override
  String get adminLabel => 'Admin';

  @override
  String get noTopUpRequestsScope =>
      'Es gibt keine Top-up-Anfragen in diesem Bereich.';

  @override
  String get settlementsGraceLimit => 'Neue Nachfrist-Grenze';

  @override
  String get settlementsGraceLimitHint => '0, 1, 2, 3, 4, 5, 6, 10 ...';

  @override
  String get adminOwnerGlobalAudit => 'Eigentümer Global Audit';

  @override
  String get chatPermissionsShort => 'Chat-Zugang';

  @override
  String get registerWithPhoneFast =>
      'Schnelle Registrierung mit Telefon & WhatsApp';

  @override
  String get verifyViaWhatsApp => 'Überprüft via WhatsApp';

  @override
  String get phoneChangeUnavailable =>
      'Ihre Telefonnummer ist mit der WhatsApp-Verifizierung verknüpft und kann hier nicht geändert werden.';

  @override
  String get phoneNotVerifiedHint =>
      'Als Kontaktnummer gespeichert (nicht zum Anmelden verwendet)';

  @override
  String get phoneAlreadyRegistered =>
      'Diese Telefonnummer ist bereits registriert. Melden Sie sich an oder setzen Sie Ihr Passwort zurück.';

  @override
  String get phoneIdentityMismatch =>
      'Die verifizierte Zahl stimmt nicht mit dieser Registrierung überein. Überprüfen Sie Ihre Nummer und überprüfen Sie sie erneut.';

  @override
  String get phoneSignupRequired =>
      'Verwenden Sie Ihre Telefonnummer und WhatsApp-Verifizierung oder fahren Sie mit Google fort.';

  @override
  String get whatsappOtpTitle => 'WhatsApp Account Verifizierung';

  @override
  String get whatsappOtpSubtitle =>
      'Öffnen Sie WhatsApp und senden Sie die Bestätigungsnachricht von der von Ihnen eingegebenen Nummer. Wir werden es automatisch bestätigen.';

  @override
  String get sendCodeViaWhatsApp => 'Versenden Sie Verifizierung über WhatsApp';

  @override
  String get openWhatsAppToVerify => 'WhatsApp öffnen, um zu aktivieren';

  @override
  String whatsappCodeSentBanner(String code) {
    return 'Code der Prüfmeldung: $code';
  }

  @override
  String get enterOtpCode => 'Geben Sie den sechsstelligen Prüfcode ein';

  @override
  String get verifyAndActivateAccount =>
      'Verifizieren und Aktivieren des Kontos';

  @override
  String get resendWhatsAppCode => 'Rücksendecode';

  @override
  String get whatsappYourCodeLabel => 'Ihr Verifizierungscode';

  @override
  String get copyOtpCode => 'Kopiercode';

  @override
  String get otpCodeCopied => 'Kopierter Code';

  @override
  String get whatsappWaitingAuto =>
      'Warten auf WhatsApp-Bestätigung. Dieser Bildschirm wird automatisch aktualisiert, sobald Ihre Nachricht ankommt.';

  @override
  String otpExpiresIn(String time) {
    return 'Code läuft in $time ab';
  }

  @override
  String get otpExpiredTitle => 'Ablauf des Codes';

  @override
  String get otpExpiredBody =>
      'Codes dauern 10 Minuten. Holen Sie sich eine frische - es dauert Sekunden.';

  @override
  String get requestNewOtpCode => 'Erhalten Sie einen neuen Code';

  @override
  String otpNotConfirmedYet(String phone) {
    return 'Noch nicht bestätigt. Stellen Sie sicher, dass Sie die Nachricht von Ihrem WhatsApp ($phone) gesendet haben, und warten Sie dann einige Sekunden.';
  }

  @override
  String get wrongPhoneNumberHint =>
      'Falsche Zahl? Schließen Sie dies und gehen Sie zurück, um es zu bearbeiten.';

  @override
  String resendOtpAvailableIn(String time) {
    return 'Resend verfügbar in $time';
  }

  @override
  String get retryRequest => 'Versuchen Sie es noch einmal';

  @override
  String get iSentItCheckNow => 'Ich habe es verschickt - check now';

  @override
  String get phoneOrEmailOrUsername => 'Telefonnummer oder Benutzername';

  @override
  String get phoneOptionalEmailHint =>
      'E-Mail (Optional - automatisch vom Telefon generiert, wenn leer gelassen)';

  @override
  String get whatsappVerifiedSuccess =>
      'Telefonnummer erfolgreich über WhatsApp verifiziert!';

  @override
  String get invalidOtpCode => 'Ungültiger oder abgelaufener Bestätigungscode.';

  @override
  String get pickLocationOnMap =>
      'Wählen Sie den genauen Standort auf der Karte';

  @override
  String get pickLocationOnMapCompact => 'Ort wählen';

  @override
  String get exactLocationRequired =>
      'Wählen Sie Ihren genauen Standort auf der Karte, damit der Kurier Sie finden kann.';

  @override
  String get pickOnMap => 'Pick auf der Karte';

  @override
  String get smartGpsHighPrecision => 'Ultrapräzises Smart GPS';

  @override
  String get acquiringHighAccuracyGps =>
      'Sperren auf hochpräzise Satellitensignal ...';

  @override
  String get acquiringLocationCompact => 'Standortsuche läuft';

  @override
  String gpsLockedWithinMeters(String meters) {
    return 'Hochgenaues GPS gesperrt (±${meters}m)';
  }

  @override
  String gpsAccuracyCompact(String meters) {
    return 'Genauigkeit ±$meters m';
  }

  @override
  String get dragMapToRefineLocation =>
      'Bewegen Sie die Karte, um den Pin genau an Ihrer Haustür zu platzieren';

  @override
  String get dragMapToRefineLocationCompact => 'Ziehen, um Ort zu wählen';

  @override
  String get confirmSelectedLocation => 'Bestätigen Sie genauen Standort';

  @override
  String get selectedAddressLabel => 'Ausgewählter Standort';

  @override
  String get useSmartGpsLocation => 'Meinen Standort genau erkennen';

  @override
  String get requireProviderDocumentsTitle =>
      'Benötigen Sie Merchant Store Dokumente';

  @override
  String get requireProviderDocumentsSubtitle =>
      'Wenn sie deaktiviert sind, können sich Restaurants und Händler sofort registrieren und betreiben, ohne Ladenpapiere hochzuladen.';

  @override
  String get ownerExclusiveControlBadge => 'Eigentümer Exklusive Behörde';

  @override
  String get providerDocumentsDisabledNotice =>
      'Schnellstart-Modus aktiv: Der Dokumenten-Upload ist derzeit vom Plattformbetreiber ausgesetzt.';

  @override
  String get providerDocumentsOptionalBadge =>
      'Fakultativ während der Erststartphase';

  @override
  String get navigateToPickup => 'Navigieren Sie zu Pickup';

  @override
  String get navigateToCustomer => 'Navigieren zum Kunden';

  @override
  String get callCustomer => 'Kundenanruf';

  @override
  String get whatsappCustomer => 'WhatsApp Kunde';

  @override
  String get callMerchant => 'Geschäft anrufen';

  @override
  String get whatsappMerchant => 'WhatsApp-Shop';

  @override
  String get liveDeliveryMapTitle => 'Live-Route & Kundenkarte';

  @override
  String get pickupPointLabel => 'Abholpunkt (Store)';

  @override
  String get dropoffPointLabel => 'Dropoff Point (Kunde)';

  @override
  String get orderItemsSummary => 'Bestellpositionen';

  @override
  String get deliveryNotesLabel => 'Lieferscheine';

  @override
  String estimatedMinutesValue(int minutes) {
    return '$minutes Min.';
  }

  @override
  String get confirmCancelDeliveryTitle => 'Aktive Lieferung abbrechen?';

  @override
  String get confirmCancelDeliveryBody =>
      'Sind Sie sicher, dass Sie diesen Lieferauftrag stornieren möchten?';

  @override
  String get reportIncidentTitle => 'Melden Sie ein Problem';

  @override
  String get reportIncidentBody =>
      'Die Bestellung ist bereits beim Fahrer, so dass sie nicht einfach storniert werden kann. Melden Sie das Problem und die Unterstützung wird eingreifen.';

  @override
  String get incidentKindBreakdown => 'Fahrzeugaufschlüsselung';

  @override
  String get incidentKindAccident => 'Unfall';

  @override
  String get incidentKindGoodsDamaged => 'Waren beschädigt';

  @override
  String get incidentKindCustomerUnreachable => 'Kunden unerreichbar';

  @override
  String get incidentKindOther => 'Etwas anderes';

  @override
  String get incidentNoteHint => 'Was ist passiert? (fakultativ)';

  @override
  String get incidentReported =>
      'Versendeter Bericht. Die Unterstützung wird es von hier nehmen.';

  @override
  String get sendReport => 'Versenden des Berichts';

  @override
  String get radarSearchingForOrders =>
      'Scannen in der Nähe von Zonen für eingehende Bestellungen ...';

  @override
  String get onlineReadyForOrders =>
      'Sie sind online und bereit für Bestellungen';

  @override
  String get offlineTapToGoOnline =>
      'Sie sind Offline - Umschalten, um Bestellungen zu erhalten';

  @override
  String get pickStoreLocationOnMap => 'Set Store Location auf der Karte';

  @override
  String get useCurrentStoreGps => 'Verwenden Sie aktuelles GPS für Store';

  @override
  String get storeCoordinatesSaved => 'Speicherkartenkoordinaten aktualisiert';

  @override
  String get copyHoursToAllDays => 'Bewerben Sie sich für alle Tage';

  @override
  String get uploadProductPhoto => 'Produktfoto hochladen';

  @override
  String get productImagesTitle => 'Produktfotos';

  @override
  String productImagesCount(String count, String max) {
    return '$count von $max';
  }

  @override
  String get productImagesHint =>
      'Long-Press und Drag zum Nachbestellen. Das erste Foto ist das Hauptfoto.';

  @override
  String get productImagesLoadFailed =>
      'Wir konnten die Fotos dieses Produkts nicht laden. Versuchen Sie es noch einmal, bevor Sie sie bearbeiten.';

  @override
  String get productImagesAdd => 'Fotos hinzufügen';

  @override
  String get productImagesMainBadge => 'Hauptbestandteil';

  @override
  String get productImagesRemove => 'Foto entfernen';

  @override
  String productImagesLimit(String max) {
    return 'Sie können bis zu $max Fotos pro Produkt hinzufügen.';
  }

  @override
  String get productImagesFormats =>
      'JPG, PNG oder WebP, jeweils bis zu 5 MB. Fotos werden automatisch verkleinert, so dass sie auf älteren Telefonen schnell geladen werden.';

  @override
  String productGalleryPhotoLabel(String n, String total) {
    return 'Foto $n von $total';
  }

  @override
  String get toggleProductAvailability => 'Toggle Verfügbarkeit';

  @override
  String get startOrderDelivery => 'In Zustellung';

  @override
  String get orderCustomerPhone => 'Kundentelefon';

  @override
  String get orderDeliveryAddress => 'Lieferanschrift';

  @override
  String get orderSpecialNotes => 'Besondere Anweisungen';

  @override
  String get autoProvisionedStoreReady =>
      'Ihr Shop-Profil ist aktiv und bereit';

  @override
  String get dispatchDeliveryDriver => 'Dispatch Delivery Fahrer';

  @override
  String get driverDispatchedSuccess => 'Lieferfahrer Versand angefordert!';

  @override
  String get storeOpenStatus => 'Store ist offen & Empfangen von Bestellungen';

  @override
  String get storeClosedStatus => 'Store ist derzeit geschlossen';

  @override
  String get uploadStoreLogo => 'Geschäftslogo hochladen';

  @override
  String get uploadStoreCover => 'Upload Cover Foto';

  @override
  String get storeCategoryLabel => 'Store / Service Kategorie';

  @override
  String get serviceBookingsTitle => 'Servicebuchungen';

  @override
  String get tableReservationsTitle => 'Tabelle Reservierungen';

  @override
  String get markSeated => 'Mark Sitzend';

  @override
  String get markCompleted => 'Mark abgeschlossen';

  @override
  String guestsCount(int count) {
    return '$count Gäste';
  }

  @override
  String get primaryBranchBadge => 'Primär';

  @override
  String get branchDeleted => 'Zweigstelle gestrichen';

  @override
  String get merchantReplyLabel => 'Antwort des Geschäfts';

  @override
  String get writeReplyHint => 'Schreiben Sie Ihre Antwort an den Kunden...';

  @override
  String get receivingAccountTitle =>
      'Plattform-Empfangskonto (Überweisung an)';

  @override
  String get copyAccountNumber => 'Copy Account / Wallet Nummer';

  @override
  String get viewDocumentTooltip => 'Vorschaudokument';

  @override
  String get switchWorkspace => 'Switch Service / Arbeitsbereich';

  @override
  String get activeWorkspaceLabel => 'Aktives Geschäftsfeld';

  @override
  String get requestAdditionalService =>
      'Fügen Sie ein anderes Geschäft / Service hinzu';

  @override
  String get additionalServiceHint =>
      'Bewerben Sie sich für den Betrieb einer zusätzlichen Servicelinie unter einem Konto (erfordert eine Admin-Genehmigung).';

  @override
  String get serviceDisplayName => 'Unternehmen / Service Name';

  @override
  String get serviceRequestSubmitted =>
      'Anfrage verschickt! Warten auf Admin-Genehmigung.';

  @override
  String get ownerAllModesUnlocked =>
      'Owner Access: Alle Service Verticals freigeschaltet';

  @override
  String get multiServiceRequestsTitle =>
      'Multi-Service-Erweiterungsanforderungen';

  @override
  String get noMultiServiceRequests =>
      'Keine anhängigen Multi-Service-Anfragen';

  @override
  String minutesAgoShort(int minutes) {
    return '$minutes Min.';
  }

  @override
  String hoursAgoShort(int hours) {
    return '$hours Std.';
  }

  @override
  String daysAgoShort(int days) {
    return '$days T.';
  }

  @override
  String get openMenuTooltip => 'Menü';

  @override
  String get notificationsTooltip => 'Meldungen';

  @override
  String get tapToAnswer => 'Tippen Sie auf Antwort';

  @override
  String get pushChannelName => 'Delwaqty-Meldungen';

  @override
  String get pushChannelDescription =>
      'Bestellungen, Fahrten, Nachrichten und wichtige Updates';

  @override
  String get notifNewSupportMessageTitle => 'Neue Support-Nachricht';

  @override
  String get notifNewSupportMessageBody =>
      'Sie haben eine neue Antwort im Support-Chat';

  @override
  String get notifNewCustomerMessageTitle => 'Neue Kundenbotschaft';

  @override
  String get notifNewCustomerMessageBody =>
      'Ein Kunde antwortete im Support-Chat';

  @override
  String get notifSupportEscalatedTitle => 'Support-Chat eskaliert';

  @override
  String get notifSupportEscalatedBody =>
      'Ihr chat wurde auf das nächste support-level eskaliert.';

  @override
  String get notifEmergencySupportTitle => 'EMPFEHLUNGSANTRAG';

  @override
  String get notifEmergencySupportBody => 'Sofortige Hilfe erforderlich.';

  @override
  String get notifNewComplaintTitle => 'Neue Beschwerde';

  @override
  String get notifNewComplaintBody =>
      'Eine neue Beschwerde erfordert eine Überprüfung';

  @override
  String get notifComplaintUpdateTitle => 'Aktualisierung der Beschwerde';

  @override
  String get notifComplaintUpdateBody =>
      'Ihr Beschwerdestatus wurde aktualisiert';

  @override
  String get notifVerificationApprovedTitle => 'Konto verifiziert';

  @override
  String get notifVerificationApprovedBody =>
      'Ihre Kontoverifizierung wurde genehmigt.';

  @override
  String get notifVerificationRejectedTitle => 'Überprüfungsaktualisierung';

  @override
  String get notifVerificationRejectedBody =>
      'Ihre Verifizierung braucht Aufmerksamkeit. Bitte überprüfen Sie die Details.';

  @override
  String get notifTopupApprovedTitle => 'Top-up genehmigt';

  @override
  String get notifTopupApprovedBody =>
      'Ihre Wallet-Aufladeanfrage wurde genehmigt und gutgeschrieben.';

  @override
  String get notifWalletCreditedTitle => 'Geldbörse gutgeschrieben';

  @override
  String get notifWalletCreditedBody =>
      'Ihr Wallet-Guthaben wurde von der Verwaltung aktualisiert.';

  @override
  String get notifServiceApprovedTitle => 'Service Line genehmigt';

  @override
  String get notifServiceApprovedBody =>
      'Ihre zusätzliche Servicelinie wurde genehmigt.';

  @override
  String get notifServiceRejectedTitle => 'Aktualisierung der Serviceleistung';

  @override
  String get notifServiceRejectedBody =>
      'Ihre zusätzliche Serviceleitungsanfrage wurde überprüft.';

  @override
  String get clearCartTitle => 'Klarer Wagen?';

  @override
  String get clearCartConfirm =>
      'Sind Sie sicher, dass Sie alle Artikel aus Ihrem Warenkorb entfernen möchten?';

  @override
  String confirmTopUpMessage(String amount, String currency) {
    return 'Füllen Sie Ihre Brieftasche mit $amount $currency auf?';
  }

  @override
  String confirmWithdrawAmount(String amount, String currency) {
    return '$amount $currency zurückziehen?';
  }

  @override
  String get confirmBookingMessage =>
      'Bestätigen Sie, diesen Service zu buchen?';

  @override
  String get addressRequired => 'Bitte geben Sie eine Lieferadresse ein';

  @override
  String get orderCancelled => 'Bestellung storniert';

  @override
  String get rateDriver => 'Rate Driver';

  @override
  String get deliveryDriver => 'Lieferfahrer';

  @override
  String get serviceProvider => 'Händler';

  @override
  String get lowPriority => 'niedrig';

  @override
  String get mediumPriority => 'mittelgroß';

  @override
  String get highPriority => 'hoch';

  @override
  String get promotion => 'Förderung';

  @override
  String get draft => 'Entwurf';

  @override
  String get searchHintRestaurants =>
      'Restaurants oder Mahlzeiten durchsuchen...';

  @override
  String get searchHintMarket => 'Suche Lebensmittel oder Produkte...';

  @override
  String get searchHintServices => 'Suchdienste oder Reparaturen...';

  @override
  String get searchHintDelivery =>
      'Suchen Sie Lebensmittel oder schnelle Lieferung ...';

  @override
  String get orderNowFast => 'Sofortige Abholung und Lieferung überall';

  @override
  String get adminBannersTitle => 'Banner & Ads';

  @override
  String get createBanner => 'Erstellen Sie Banner Ad';

  @override
  String get targetScope => 'Zielpublikum';

  @override
  String get allEgypt => 'Ganz Ägypten';

  @override
  String get specificGovernorate => 'Spezifisches Gouvernement';

  @override
  String get bannerTitleAr => 'Titel (Arabisch)';

  @override
  String get bannerTitleEn => 'Titel (Englisch)';

  @override
  String get bannerSubtitleAr => 'Untertitel (Arabisch)';

  @override
  String get bannerSubtitleEn => 'Untertitel (Englisch)';

  @override
  String get selectBannerImage => 'Bannerbild auswählen';

  @override
  String get submitForApproval => 'Vorlage der Genehmigung';

  @override
  String get publishNow => 'Veröffentlichen Sie jetzt';

  @override
  String get pauseBanner => 'Pause';

  @override
  String get resumeBanner => 'Lebenslauf';

  @override
  String get bannerSubmitted => 'Banner zur Admin-Genehmigung eingereicht';

  @override
  String get bannerPublished => 'Banner erfolgreich veröffentlicht';

  @override
  String get scheduleBanner => 'Zeitplan (fakultativ)';

  @override
  String get editBanner => 'Bearbeiten Banner';

  @override
  String get deleteBanner => 'Banner löschen';

  @override
  String get bannerUpdated => 'Banner erfolgreich aktualisiert';

  @override
  String get bannerDeleted => 'Banner erfolgreich gelöscht';

  @override
  String get manageRegions => 'Regionen und Grenzen';

  @override
  String get addSubRegion => 'Stadt / Dorf / Lokalität hinzufügen';

  @override
  String get regionCoordinates => 'Ortskoordinaten';

  @override
  String get boundaryRadiusKm => 'Begrenzungsradius (km)';

  @override
  String get pickFromMap => 'Pick auf der Karte';

  @override
  String get topUpRequestSubmitted =>
      'Top-up-Antrag eingereicht. Ihre Brieftasche wird nach der Überprüfung gutgeschrieben.';

  @override
  String get adjustWallet => 'Brieftasche anpassen';

  @override
  String adjustWalletSuccess(String balance) {
    return 'Wallet angepasst. Neue Bilanz: $balance';
  }

  @override
  String adjustWalletFailed(String code) {
    return 'Wallet-Anpassung fehlgeschlagen: $code';
  }

  @override
  String get noteRequired => 'Für Anpassungen ist ein Vermerk erforderlich';

  @override
  String get signedAmountHint =>
      'Verwenden Sie einen negativen Betrag zur Abbuchung (z. B. -750)';

  @override
  String get reviewDriverDocuments => 'Überprüfung der Fahrerdokumente';

  @override
  String get driverDocumentsReviewedIdOnly =>
      'Ich habe die nationale ID überprüft';

  @override
  String get driverDocumentsReviewedAll =>
      'Ich habe den nationalen Ausweis, den Führerschein und die Fahrzeugregistrierung überprüft';

  @override
  String get driverRequiredDocuments =>
      'Laden Sie Ihre nationale ID vor dem Einreichen hoch. Der Führerschein und die Fahrzeugregistrierung sind optional.';

  @override
  String get driverActiveVehicleRequired =>
      'Fügen Sie ein aktives Fahrzeug hinzu, bevor Sie Ihren Antrag einreichen.';

  @override
  String get identityDocumentSubtitle => 'Nationaler Personalausweis';

  @override
  String get documentRequiredLabel => 'erforderlich';

  @override
  String get documentOptionalLabel => 'Fakultativ';

  @override
  String get documentOptionalHint =>
      'Nicht erforderlich, um Ihr Konto zu aktivieren';

  @override
  String get documentRequiredHint => 'Erforderlich, um Ihr Konto zu aktivieren';

  @override
  String get documentUploadedShort => 'Hochgeladen';

  @override
  String get documentNotUploadedLabel => 'Nicht hochgeladen';

  @override
  String get documentsCompleteTitle => 'Bereit zum Aktivieren';

  @override
  String get onboardingMissingRequiredDocument =>
      'Ein erforderliches Dokument fehlt noch. Lade es hoch, um fortzufahren.';

  @override
  String get onboardingDocumentsRuleUnconfirmed =>
      'Wir konnten nicht bestätigen, welche Dokumente erforderlich sind. Wir werden es bestätigen, wenn Sie einreichen.';

  @override
  String get nationalIdRejectedSentence =>
      'Ihre nationale ID wurde abgelehnt. Laden Sie ein neues Foto hoch und wir werden es erneut überprüfen.';

  @override
  String get documentsCompleteBody =>
      'Ihre nationale ID ist erforderlich. Der Führerschein und die Fahrzeugregistrierung sind optional, ebenso wie jedes andere Dokument auf diesem Bildschirm.';

  @override
  String get nationalIdUploadedShort => 'National ID hochgeladen.';

  @override
  String get onboardingDocumentsLead =>
      'Ihr nationaler Ausweis ist das einzige erforderliche Dokument.';

  @override
  String get onboardingDocumentsLeadAll =>
      'Ihr nationaler Personalausweis, Ihr Führerschein und Ihre Fahrzeugregistrierung sind erforderlich.';

  @override
  String get onboardingNoOtherDocuments =>
      'Kein anderes Dokument wird angefordert';

  @override
  String get driverDocumentsMissingForReview =>
      'Diesem Kurier fehlt ein erforderliches Dokument.';

  @override
  String get pickupHandoffCode => 'Abhol-Handoff-Code';

  @override
  String get recipientHandoffCode => 'Empfänger-Handoff-Code';

  @override
  String get pickupHandoffHint =>
      'Geben Sie diesen Code dem Fahrer nur bei der Übergabe der Artikel.';

  @override
  String get recipientHandoffHint =>
      'Geben Sie diesen Code dem Fahrer erst nach Erhalt der Artikel. Für einen anderen Empfänger, teilen Sie es mit ihnen, nicht der Fahrer.';

  @override
  String get showHandoffCode => 'Handoff-Code anzeigen';

  @override
  String get askRecipientHandoff =>
      'Fragen Sie den Empfänger nach seinem Code, nachdem Sie die Artikel übergeben haben.';

  @override
  String get askPickupHandoff =>
      'Fragen Sie den Händler oder Absender nach seinem Code, wenn Sie die Artikel abholen.';

  @override
  String get adminUsersPageSubtitle =>
      'Jedes registrierte Konto auf der Plattform';

  @override
  String get adminUsersSearchHint => 'Suche nach Name, E-Mail oder Telefon...';

  @override
  String get adminUsersListForbidden =>
      'Sie haben keine Berechtigung, Benutzer aufzulisten.';

  @override
  String get adminUsersInvalidRole => 'Unbekannter Rollenfilter.';

  @override
  String get joinedDate => 'Verbunden';

  @override
  String get posCashier => 'Kasse (POS)';

  @override
  String get posCompleteSale => 'Vollständiger Verkauf';

  @override
  String get posSaleComplete => 'Verkauf abgeschlossen';

  @override
  String get posSaleTotal => 'Aufgeladener Gesamtbetrag';

  @override
  String get posCustomerNameOptional => 'Kundenname (optional)';

  @override
  String get posTapToAdd => 'Tippen Sie auf ein Produkt, um es hinzuzufügen';

  @override
  String get posVodafoneCash => 'Vodafone Cash';

  @override
  String get posSaleFailed => 'Verkauf gescheitert';

  @override
  String get posNoProducts => 'Noch keine verkaufsfähigen Produkte';

  @override
  String get each => 'jeweils';

  @override
  String get mapUnavailableOnWeb =>
      'Die Kartenvorschau ist im Browser nicht verfügbar. Suchen Sie nach Ihrer Adresse oben oder verwenden Sie Detect My Location.';

  @override
  String get mapUnavailableOnWebRide =>
      'Die Kartenvorschau ist im Browser nicht verfügbar. Verwenden Sie die Navigate Buttons unten.';

  @override
  String get webMapSearchHint =>
      'Suchen Sie nach Ihrer Adresse oder tippen Sie auf Meinen Standort erkennen';

  @override
  String get locationConfirmFailed =>
      'Konnte den Standort nicht bestätigen. Überprüfen Sie Ihre Verbindung und versuchen Sie es erneut.';

  @override
  String get earningsEmptyTitle => 'Noch keine Einnahmen';

  @override
  String get earningsEmptyBody =>
      'Gehen Sie online und akzeptieren Sie Ihre erste Lieferung, um mit dem Verdienen zu beginnen. Ihr Gleichgewicht, Boni und Auszahlungen werden hier angezeigt.';

  @override
  String checkoutOutOfStock(String product) {
    return '$product ist out of stock';
  }

  @override
  String checkoutProductUnavailable(String product) {
    return '$product ist nicht mehr verfügbar';
  }

  @override
  String get checkoutMerchantUnavailable =>
      'Dieser Shop ist derzeit nicht verfügbar';

  @override
  String get checkoutEmptyCartError => 'Ihr Wagen ist leer';

  @override
  String checkoutBelowMinOrder(String amount) {
    return 'Dieser Shop erfordert eine Mindestbestellung von $amount';
  }

  @override
  String get checkoutCouponInvalid =>
      'Dieser Coupon kann nicht für diese Bestellung verwendet werden';

  @override
  String get checkoutWalletNotAvailable =>
      'Wallet-Zahlung ist noch nicht verfügbar. Bitte zahlen Sie bar bei Lieferung.';

  @override
  String get checkoutCardNotAvailable =>
      'Kartenzahlung ist nicht verfügbar. Bitte zahlen Sie bar bei Lieferung.';

  @override
  String get checkoutMissingDeliveryLocation =>
      'Bitte wählen Sie einen Lieferort auf der Karte';

  @override
  String get checkoutDeliveryOutOfZone =>
      'Dieser Laden liefert nicht an diese Adresse. Bitte wählen Sie eine nähere Lieferadresse';

  @override
  String get checkoutAccountSuspended =>
      'Ihr Konto kann derzeit keine Bestellungen aufgeben';

  @override
  String get checkoutRecipientPhoneRequired =>
      'Fügen Sie eine Telefonnummer hinzu, die der Kurier anrufen kann, und versuchen Sie es erneut';

  @override
  String get checkoutRecipientNameRequired =>
      'Fügen Sie den Namen der Person hinzu, die die Bestellung erhält, und versuchen Sie es erneut';

  @override
  String get checkoutItemOutOfStock => 'Dieser Artikel ist nicht vorrätig';

  @override
  String checkoutRequiredModifier(Object group) {
    return 'Bitte wählen Sie eine Option für: $group';
  }

  @override
  String checkoutModifierMaxExceeded(Object group) {
    return 'Zu viele Optionen gewählt für: $group';
  }

  @override
  String get checkoutCommissionRateMissing =>
      'Der Provisionssatz für diesen Auftrag ist noch nicht festgelegt, so dass er nicht abgeschlossen werden kann. Bitte versuchen Sie es später noch einmal.';

  @override
  String get checkoutIdempotencyMismatch =>
      'Ihre Bestellung änderte sich, während sie platziert wurde. Bitte überprüfen Sie Ihren Warenkorb und versuchen Sie es erneut.';

  @override
  String acceptRideWithFare(Object fare) {
    return 'Akzeptieren Sie Fahrt · $fare';
  }

  @override
  String get decline => 'Rückgang';

  @override
  String get offerTimedOut =>
      'Request timed out. Es wird einem anderen Fahrer angeboten.';

  @override
  String get wentOfflineLocation =>
      'Standortaktualisierungen wurden gestoppt, so dass Sie offline eingestellt wurden. Geh wieder online, wenn du zurück bist.';

  @override
  String get deliveryCompletedSuccess => 'Lieferung abgeschlossen.';

  @override
  String deliveryCompletedEarnings(Object amount) {
    return 'Lieferung abgeschlossen. Du hast $amount verdient.';
  }

  @override
  String get pickupLabel => 'Abholung';

  @override
  String get dropoffLabel => 'Abschreibung';

  @override
  String get secondsUnit => 'Abs.';

  @override
  String get offerAddressAfterAccept =>
      'Adresse angezeigt, nachdem Sie akzeptiert haben';

  @override
  String kmAway(Object km) {
    return '$km km entfernt';
  }

  @override
  String minutesAway(Object minutes) {
    return '$minutes Min.';
  }

  @override
  String sinceMinutesAgo(Object minutes) {
    return 'vor $minutes Min.';
  }

  @override
  String sinceHoursAgo(Object hours) {
    return 'vor $hours Std.';
  }

  @override
  String get posCharge => 'Gebühr';

  @override
  String get authBrandingMerchant => 'Führen Sie Ihren Shop von einem Ort aus';

  @override
  String get authBrandingDriver => 'Arbeite an deiner Zeit, verdiene täglich';

  @override
  String get authBrandingAdmin => 'Delwaqty-Bedienfeld';

  @override
  String stepXOfY(Object current, Object total) {
    return 'Schritt $current von $total';
  }

  @override
  String get errorRetryCta => 'Versuchen Sie es noch einmal';

  @override
  String get noDriversYetAutoRetry =>
      'Noch sind keine Fahrer frei. Wir versuchen es automatisch; tippen Sie auf den Versand, um es jetzt erneut zu versuchen.';

  @override
  String get posModifierRequired => 'erforderlich';

  @override
  String get posModifierConfirm => 'Zum Warenkorb hinzufügen';

  @override
  String get posErrModifierRequired =>
      'Eine erforderliche Option fehlt für einen der Artikel';

  @override
  String get posErrModifierMax =>
      'Zu viele Optionen für einen der Artikel ausgewählt';

  @override
  String get posErrModifierInvalid =>
      'Eine der ausgewählten Optionen ist nicht gültig';

  @override
  String get posErrStock => 'Nicht genug Lager für einen der Artikel';

  @override
  String get posErrRecordsIncomplete =>
      'Die Chargenaufzeichnungen für dieses Produkt stimmen nicht mit seinem Bestand überein. Zählen Sie das Produkt und fixieren Sie die Menge, damit Sie es verkaufen können.';

  @override
  String get posErrUnavailable => 'Einer der Artikel ist nicht mehr verfügbar';

  @override
  String get posErrInvalidQty => 'Ungültige Menge für eine der Positionen';

  @override
  String get posErrMerchantSuspended =>
      'Dieser Laden ist suspendiert - der Verkauf wird gestoppt. Kontakt-Support.';

  @override
  String get posErrMerchantAccountSuspended =>
      'Das Konto des Shop-Besitzers wird gesperrt - der Verkauf wird gestoppt. Kontakt-Support.';

  @override
  String get posErrLicenseRequired =>
      'Das Kassenabonnement fehlt oder ist abgelaufen - erneuern Sie es, um weiter zu verkaufen.';

  @override
  String get posCashReceived => 'Erhaltener Betrag (Bargeld)';

  @override
  String get posChangeDue => 'Veränderungsfall';

  @override
  String get posTenderedShort =>
      'Der erhaltene Betrag ist geringer als der Gesamtbetrag';

  @override
  String get posErrTenderedShort =>
      'Der erhaltene Betrag ist geringer als der Verkaufsbetrag';

  @override
  String get posTransferRef => 'Übertragungsnummer';

  @override
  String get posErrTransferRef =>
      'Geben Sie die Übertragungsreferenz (6 bis 64 Zeichen) ein, damit die Übertragung angepasst werden kann';

  @override
  String get posScanBarcode => 'Scan-Barcode';

  @override
  String get posSearchHint => 'Suchname oder Barcode';

  @override
  String get posScanAdded => 'Zum Warenkorb hinzugefügt';

  @override
  String get posQuickAddTitle => 'Neues Produkt für diesen Barcode';

  @override
  String get posQuickAddCreate => 'Erstellen und Hinzufügen';

  @override
  String get barcodeFieldLabel => 'Strichcode';

  @override
  String get barcodeFieldHint => 'Produkt-ID';

  @override
  String get barcodeUniqueHint => 'Ein Barcode pro Produkt in diesem Shop';

  @override
  String get merchantPriceHelper =>
      'Das ist der Preis, den der Kunde zahlt. Die Plattformprovision wird von ihr abgezogen, nachdem die Bestellung geliefert wurde, so dass Sie den Preis abzüglich der Provision erhalten.';

  @override
  String merchantPriceHelperLive(String rate, String net) {
    return 'Das ist der Preis, den der Kunde zahlt. Die Provision beträgt $rate%, abgezogen nach Lieferung: Für einen Preis von 100 erhalten Sie $net.';
  }

  @override
  String get merchantOrderGoods => 'Waren';

  @override
  String merchantOrderCommission(String rate) {
    return 'Provision ($rate%)';
  }

  @override
  String get merchantOrderNet => 'Sie erhalten';

  @override
  String get merchantDeliveryFeeHelper =>
      'Die Liefergebühr wird der Kundenrechnung hinzugefügt.';

  @override
  String get deliveryFeeFixedPlatformHelper =>
      'Die Liefergebühr wird von der Plattform für diesen Shop berechnet. Ändern Sie es in den Lieferpreiseinstellungen.';

  @override
  String get adminPricingModeTitle => 'Art der Liefergebühr';

  @override
  String adminPricingModeCurrent(String mode) {
    return 'Aktueller Modus: $mode';
  }

  @override
  String get adminPricingModeManual => 'Handbuch';

  @override
  String get adminPricingModeAuto => 'Automatik (Straßenentfernung)';

  @override
  String get adminPricingModeManualHint =>
      'Die Gebühr ergibt sich aus den folgenden Regeln oder der Standardgebühr, wenn keine Regel übereinstimmt.';

  @override
  String get adminPricingModeAutoHint =>
      'Die Gebühr wird aus der Straßenentfernung mit dem unten angegebenen automatischen Tarif berechnet.';

  @override
  String get adminPricingDefaultPrice => 'Standard-Liefergebühr (EGP)';

  @override
  String get adminPricingConfirmModeTitle =>
      'Wechseln Sie den Versandkostenmodus?';

  @override
  String get adminPricingConfirmModeManual =>
      'Neue Aufträge verwenden die manuellen Regeln und die Standardgebühr.';

  @override
  String get adminPricingConfirmModeAuto =>
      'Neue Bestellungen werden aus der Straßenentfernung berechnet.';

  @override
  String get adminPricingActiveSection => 'Jetzt aktiv';

  @override
  String get adminPricingRulesTitle => 'Manuelle Preisregeln';

  @override
  String get adminPricingPrecedence =>
      'Priorität: spezifischer Shop > Ort/Dorf/Stadt/Zentrum > Gouvernement > Standardgebühr. Die Mindestgebühr beträgt immer 15 EGP.';

  @override
  String get adminPricingScopeShop => 'Spezifischer Shop';

  @override
  String get adminPricingScopeRegion => 'Region';

  @override
  String get adminPricingSearchShopHint => 'Suchen Sie Shops nach Namen';

  @override
  String get adminPricingSearchRegionHint => 'Suchen Sie Regionen nach Namen';

  @override
  String get adminPricingSearchEmpty => 'Keine Ergebnisse';

  @override
  String get adminPricingRuleAmount => 'Liefergebühr (EGP)';

  @override
  String get adminPricingAddRule => 'Add Rule';

  @override
  String get adminPricingNoRules =>
      'Noch keine manuellen Regeln. Die Standardgebühr gilt für jede Bestellung.';

  @override
  String get adminPricingRuleInactive => 'inaktiv';

  @override
  String adminPricingAmountEgp(String amount) {
    return '$amount EGP';
  }

  @override
  String get adminPricingDeleteRuleTitle => 'Streichen Sie diese Regel?';

  @override
  String adminPricingDeleteRuleBody(String name) {
    return 'Bestellungen für $name fallen auf die nächste Regel in der Priorität oder die Standardgebühr zurück.';
  }

  @override
  String get adminPricingRuleSaved => 'Regel gespeichert';

  @override
  String get adminPricingRuleDeleted => 'Regel gestrichen';

  @override
  String get adminPricingSelectTarget =>
      'Wählen Sie zuerst ein Geschäft oder eine Region';

  @override
  String get adminPricingAmountInvalid =>
      'Eine Gebühr zwischen 15 und 500 EGP eingeben';

  @override
  String get adminPricingAutoTitle => 'Automatisches Pricing';

  @override
  String get adminPricingAutoFormula =>
      'Gebühr = max(15, Grundgebühr + pro km x Straßenentfernung in km)';

  @override
  String get adminPricingExampleDistance => 'Beispielentfernung (km)';

  @override
  String adminPricingPreviewFare(String km, String fare) {
    return 'Fahrpreis für $km km: $fare EGP';
  }

  @override
  String get adminPricingAutoInvalid =>
      'Gültig gültige Nummern eingeben. Grundgebühr bis zu 500, pro km bis zu 50.';

  @override
  String deliveryFeeFrom(String amount) {
    return 'Von $amount';
  }

  @override
  String get deliveryFeeCalculating => 'Berechnung der Liefergebühr...';

  @override
  String get deliveryFeeUnavailable =>
      'Konnte die Liefergebühr nicht berechnen';

  @override
  String get deliveryFeePickLocation =>
      'Wählen Sie Ihren Lieferort aus, um die Gebühr zu sehen';

  @override
  String get deliveryFeeUpdatedReviewTotal =>
      'Die Liefergebühr hat sich geändert. Bitte überprüfen Sie die neue Gesamtsumme und geben Sie dann Ihre Bestellung auf.';

  @override
  String get merchantMinOrderHelper =>
      'Der niedrigste Bestellwert, den der Shop akzeptiert.';

  @override
  String get merchantDeliveryTimeHelper =>
      'Erwartete Lieferzeit in Minuten, dem Kunden angezeigt.';

  @override
  String get merchantDeliveryPolicyNote =>
      'Diese Werte werden vom Delwaqty-Team festgelegt. Kontaktieren Sie den Support, um sie zu ändern.';

  @override
  String get barcodeScanToFill => 'Scannen zum Befüllen';

  @override
  String get barcodeDuplicateError =>
      'Ein anderes Produkt in diesem Shop verwendet bereits diesen Barcode';

  @override
  String get scannerTitle => 'Scan-Barcode';

  @override
  String get scannerTorch => 'Taschenlampen';

  @override
  String get scannerEnterManually => 'Typ Strichcode manuell eingeben';

  @override
  String get scannerManualHint => 'Barcode-Nummer';

  @override
  String get scannerAimHint => 'Richten Sie die Kamera auf den Produkt-Barcode';

  @override
  String get scannerPermissionNeeded =>
      'Kamerazugriff ist erforderlich, um Barcodes zu scannen. Sie können den Barcode immer noch manuell eingeben.';

  @override
  String get scannerGrantPermission => 'Kamera zulassen';

  @override
  String get scannerOpenSettings => 'Offene Einstellungen';

  @override
  String get productModifierRequiredError =>
      'Bitte wählen Sie zuerst die erforderlichen Optionen aus';

  @override
  String get modifiersManage => 'Modifikatoren';

  @override
  String get modifierAddGroup => 'Add-Gruppe';

  @override
  String get modifierAddOption => 'Option hinzufügen';

  @override
  String get modifierGroupTitle => 'Modifizierungsgruppe';

  @override
  String get modifierOptionTitle => 'Modifizierungsoption';

  @override
  String get modifierNameEn => 'Name (englisch)';

  @override
  String get modifierNameAr => 'Name (Arabisch)';

  @override
  String get modifierPriceAdjustment => 'Preisanpassung';

  @override
  String get modifierMaxSelections => 'Max-Auswahl (0 = unbegrenzt)';

  @override
  String get modifierMaxInvalid => 'Geben Sie eine ganze Zahl, 0 oder mehr';

  @override
  String get modifierEmptyGroups => 'Noch keine Modifikatorgruppen';

  @override
  String get accountSuspendedBody =>
      'Ihr Admin-Zugriff wurde gesperrt. Kontaktieren Sie den Eigentümer der Plattform, wenn Sie glauben, dass dies ein Fehler ist.';

  @override
  String get appInvitationsTitle => 'App Download Einladungen';

  @override
  String get appInvitationsSubtitle =>
      'Ihre genehmigte rolle hat eine eigene app. Laden Sie es hier herunter und melden Sie sich mit dem gleichen Konto an.';

  @override
  String get appInvitationsEmpty =>
      'Es gibt keine aktiven app-einladungen für dieses konto. Genehmigte Rollen erscheinen hier nach der Aktivierung.';

  @override
  String get appInvitationsLoadFailed =>
      'Ich konnte deine Einladungen nicht überprüfen. Versuchen Sie es noch einmal.';

  @override
  String get appInvitationUnavailable =>
      'Diese Einladung ist nicht mehr aktiv. Kontaktieren Sie den Support, wenn Sie Hilfe benötigen.';

  @override
  String get appInvitationProvider => 'Delwaqty-Händler';

  @override
  String get appInvitationDriver => 'Delwaqty Lieferung';

  @override
  String get appInvitationAdmin => 'Delwaqty Admin';

  @override
  String get appInvitationApproved => 'Genehmigt und aktiv';

  @override
  String get appInvitationDownload => 'Laden Sie die App herunter';

  @override
  String get appInvitationDownloading => 'Sicher herunterladen...';

  @override
  String get appInvitationInstallReady =>
      'Der verifizierte Download ist fertig. Folgen Sie der Installationsaufforderung.';

  @override
  String get appInvitationInstall => 'Installieren';

  @override
  String get appInvitationOpen => 'Offen';

  @override
  String get appInvitationUpdate => 'Aktualisierung';

  @override
  String get appInvitationUpToDate => 'Installiert und auf dem neuesten Stand';

  @override
  String get appInvitationDownloadFailed =>
      'Der Download konnte nicht starten. Überprüfen Sie Ihre Verbindungs- und Installationsberechtigung und versuchen Sie es dann erneut.';

  @override
  String get appInvitationsFooter =>
      'Das Herunterladen einer App gewährt keine Rolle. Der Zugriff folgt Ihrer Genehmigung Ihres aktuellen Kontos. Android-Installationsberechtigung kann erforderlich sein.';

  @override
  String get adminProviderPricing => 'Preisgestaltung für Händler';

  @override
  String get adminProviderPricingDesc =>
      'Festlegung von Stunden- und Festpreisen für Heimdienst-Händler und Kategorieausfälle';

  @override
  String get providerPricingTabProviders => 'Händler';

  @override
  String get providerPricingTabCategories => 'Kategorieausfälle';

  @override
  String get providerPricingSearchHint => 'Suche nach Name oder Stadt';

  @override
  String get providerPricingAllCategories => 'Alle Kategorien';

  @override
  String get providerPricingHourly => 'Stundensatz';

  @override
  String get providerPricingFixedMin => 'Festpreis von';

  @override
  String get providerPricingFixedMax => 'Festpreis bis';

  @override
  String get providerPricingNote => 'Anmerkung (fakultativ)';

  @override
  String get providerPricingCustom => 'Benutzerdefiniert';

  @override
  String get providerPricingCategoryDefault => 'Kategorie-Ausfall';

  @override
  String get providerPricingPlatformDefault =>
      'Standardabweichung der Plattform';

  @override
  String get providerPricingNoFixed => 'Kein Festpreis';

  @override
  String get providerPricingEditTitle => 'Bearbeiten von Pricing';

  @override
  String get providerPricingSaved => 'Preis aktualisiert';

  @override
  String get providerPricingFailed =>
      'Konnte die Preisgestaltung nicht aktualisieren';

  @override
  String get providerPricingEmpty => 'Keine Händler in Ihrem Bereich';

  @override
  String get providerPricingReadOnlyHint =>
      'Kategorie-Standards können nur vom Eigentümer oder Länder-Admins geändert werden';

  @override
  String get providerPricingLeaveEmpty =>
      'Lassen Sie leer, um den Standard zu verwenden';

  @override
  String get providerMyPricing => 'Mein Preis';

  @override
  String get providerMyPricingAdminNote =>
      'Die Preise werden von der Verwaltung festgelegt. Kontaktieren Sie den Support, um eine Änderung anzufordern.';

  @override
  String get providerMyPricingEmpty => 'Noch keine Serviceprofile';

  @override
  String get closesNextDay => 'Schließt am nächsten Tag';

  @override
  String get open24Hours => '24 Stunden geöffnet';

  @override
  String get cashToCollectTitle => 'Einziehung von Bargeld';

  @override
  String cashToCollectBody(String amount) {
    return 'Geliefert. Sammeln Sie $amount vom Kunden und bestätigen Sie dann.';
  }

  @override
  String get collectCashCta => 'Eingezogene Barmittel';

  @override
  String get cashCollectedTitle => 'Eingezogene Barmittel';

  @override
  String cashCollectedBody(String amount) {
    return 'Gesammelt $amount. Erscheint in Ihrer Abrechnung.';
  }

  @override
  String get rateDriverAfterCollection =>
      'Sie können den Fahrer bewerten, sobald das Geld abgeholt wurde.';

  @override
  String get cashCollectionStateError =>
      'Konnte den Sammelzustand nicht laden. Überprüfen Sie die Verbindung und versuchen Sie es erneut.';

  @override
  String get driverReviewHint =>
      'Schreiben Sie Ihre Bewertung des Kuriers (optional)';

  @override
  String get providerPricingInvalidInput =>
      'Geben Sie eine gültige Nummer innerhalb des zulässigen Bereichs ein';

  @override
  String providerPricingShowingOf(int shown, int total) {
    return 'Zeigen $shown von $total';
  }

  @override
  String get providerPricingLoadMore => 'Mehr Ladung';

  @override
  String get otaTitle => 'Ein neues Update ist verfügbar';

  @override
  String get otaIntro => 'Neue Verbesserungen sind bereit zu installieren.';

  @override
  String get otaIntroHint =>
      'Das Update wird heruntergeladen und installiert, ohne die App neu zu installieren.';

  @override
  String get otaDownloading => 'Download...';

  @override
  String get otaReadyTitle => 'Das Update ist bereit zur Installation';

  @override
  String get otaReadyBody =>
      'Das Update wurde heruntergeladen. Tippen Sie auf Installieren, um zu beenden.';

  @override
  String get otaPermissionBody =>
      'Erlauben Sie Delwaqty, Updates auf dem Einstellungsbildschirm zu installieren, und kommen Sie dann zurück. Die Installation wird von selbst fortgesetzt und der Download wird beibehalten.';

  @override
  String get otaDownloadFailed =>
      'Das Update konnte nicht heruntergeladen werden. Überprüfen Sie Ihre Verbindung und versuchen Sie es erneut.';

  @override
  String get otaInstallFailed =>
      'Die Installation konnte nicht gestartet werden. Tippen Sie auf Installieren, um es erneut zu versuchen.';

  @override
  String get otaChecksumFailed =>
      'Das heruntergeladene Update konnte nicht verifiziert werden. Tippen Sie jetzt auf Update, um es erneut herunterzuladen.';

  @override
  String get otaLater => 'Später';

  @override
  String get otaUpdateNow => 'Update jetzt';

  @override
  String get otaInstall => 'Installieren';

  @override
  String get otaRetry => 'Versuchen Sie es noch einmal';

  @override
  String get minVersionTitle => 'Bitte aktualisieren Sie die App';

  @override
  String get minVersionBody =>
      'Diese Version ist zu alt, um weiter zu arbeiten. Update jetzt um fortzufahren.';

  @override
  String get minVersionNoBuild =>
      'Die neue Version ist noch nicht fertig. Versuchen Sie es gleich noch einmal.';

  @override
  String get whatsappLaunchUnavailable =>
      'WhatsApp konnte nicht geöffnet werden. Kopieren Sie den Code und senden Sie ihn manuell.';

  @override
  String get whatsappOtpRateLimited =>
      'Zu viele Anfragen. Bitte versuchen Sie es später noch einmal.';

  @override
  String get whatsappNotConfigured =>
      'Die WhatsApp-Verifizierung ist noch nicht verfügbar. Sie können sich weiterhin bei Google anmelden.';

  @override
  String get approved => 'Zugelassen';

  @override
  String get settled => 'Abgerechnet';

  @override
  String get collected => 'Gesammelt';

  @override
  String get outstanding => 'Herausragend';

  @override
  String get underReview => 'Unter Berücksichtigung';

  @override
  String get failed => 'Fehlgeschlagen';

  @override
  String get reconciliation => 'Abgleich';

  @override
  String get totalCollected => 'Gesammelt insgesamt';

  @override
  String get approvedSettlements => 'Genehmigte Abrechnungen';

  @override
  String get closingOutstanding => 'Abschluss herausragend';

  @override
  String get collectionLedger => 'Sammlung Ledger';

  @override
  String get noCollections => 'Keine Sammlungen';

  @override
  String get noCollectionsYet =>
      'Es wurden noch keine Top-ups in dieser Region erhalten.';

  @override
  String get platformCollectionsAllRegions =>
      'Plattformsammlungen (alle Regionen)';

  @override
  String get platformSettlementsAllRegions =>
      'Plattform-Abrechnungen (alle Regionen)';

  @override
  String get graceLimitLabel => 'Begrenzung';

  @override
  String get graceUsedLabel => 'Verwendet';

  @override
  String get graceRemainingLabel => 'Verbleibend';

  @override
  String revokeSanctionConfirm(Object role, Object type) {
    return '$type für $role widerrufen?';
  }

  @override
  String get adminRegionScopeTitle => 'Region Anwendungsbereich';

  @override
  String get adminRegionSelectUser =>
      'Wählen Sie einen Admin-Benutzer aus, um den Umfang zu verwalten';

  @override
  String get adminRegionScopeSubtitle =>
      'Weisen Sie Regionsumfang Admin-Tier-Benutzern auf jeder Ebene zu (Governorat, Markaz, Distrikt, Dorf, ...). Ein Admin ohne Zuweisungen ist global.';

  @override
  String get adminManagement => 'Admin-Management';

  @override
  String get customerTourStep1Title => 'Entdecken Sie alles um Sie herum';

  @override
  String get customerTourStep1Body =>
      'Restaurants, Märkte, häusliche Dienstleistungen und mehr, alles vom Hauptbildschirm vor Ihnen.';

  @override
  String get customerTourStep3Title => 'Verfolgen Sie Ihre Bestellung live';

  @override
  String get customerTourStep3Body =>
      'Folgen Sie Ihrer Bestellung auf der Karte und erhalten Sie bei jedem Schritt eine Benachrichtigung, bis sie Ihre Tür erreicht.';

  @override
  String get customerTourStep4Title => 'Ihr Geldbeutel und Ihre Belohnungen';

  @override
  String get customerTourStep4Body =>
      'Behalten Sie Ihr Portemonnaie-Guthaben im Auge und sammeln Sie bei jeder Bestellung Belohnungspunkte.';

  @override
  String get customerTourStep5Title => 'Menü und Benachrichtigungen';

  @override
  String get customerTourStep5Body =>
      'Vom Seitenmenü aus erreichen Sie Ihre Bestellungen, Profile und Beschwerden, und die Glocke hält Sie auf dem Laufenden.';

  @override
  String get merchantGuideStep1Title => 'Öffnen Sie Ihre Produkte';

  @override
  String get merchantGuideStep1Body =>
      'Öffnen Sie von Ihrem Dashboard aus den Produktbildschirm, um alles zu sehen und zu verwalten, was Sie verkaufen.';

  @override
  String get merchantGuideStep2Title => 'Tippen Sie auf den Add-Button';

  @override
  String get merchantGuideStep2Body =>
      'Tippen Sie auf die +-Taste, um ein neues Produkt zu Ihrem Katalog hinzuzufügen.';

  @override
  String get merchantGuideStep3Title => 'Ein echtes Foto und ein klarer Name';

  @override
  String get merchantGuideStep3Body =>
      'Fügen Sie ein echtes Foto, einen klaren Namen und eine kurze Beschreibung hinzu, damit die Kunden schneller kaufen.';

  @override
  String get merchantGuideStep4Title => 'Preis und Lagerbestände';

  @override
  String get merchantGuideStep4Body =>
      'Legen Sie den richtigen Preis fest und halten Sie die Menge auf dem neuesten Stand, damit die Kunden immer sehen, was verfügbar ist.';

  @override
  String get merchantGuideStep5Title => 'Sparen und Verkaufen beginnen';

  @override
  String get merchantGuideStep5Body =>
      'Sobald Sie speichern, ist das Produkt in Ihrem Katalog und die Kunden sehen es, wann immer es verfügbar ist - Sie können es jederzeit bearbeiten oder anhalten.';

  @override
  String get merchantGuideOpenTooltip => 'Wie man Produkte hinzufügt';

  @override
  String get cashierLicenseTitle => 'Kassenlizenz';

  @override
  String get cashierLicenseStartTrial =>
      'Starten Sie 30 Tage kostenlose Testversion';

  @override
  String get cashierLicenseIssuePaid =>
      'Ausstellung einer kostenpflichtigen Lizenz';

  @override
  String get cashierLicenseYourKey => 'Lizenzschlüssel';

  @override
  String get cashierLicenseKeyHint =>
      'Geben Sie diesen Code in die Delwaqty Cashier App ein. Halten Sie es privat.';

  @override
  String get cashierLicenseCopy => 'Kopiercode';

  @override
  String get cashierLicenseCopied => 'Kopierter Code';

  @override
  String get cashierLicenseNone => 'Noch keine Lizenz';

  @override
  String get cashierLicenseDaysOptional => 'Tage (fakultativ)';

  @override
  String get cashierLicenseTrialUsed =>
      'Die kostenlose Testversion wurde bereits für diesen Shop genutzt.';

  @override
  String get cashierLicenseAdminOnly =>
      'Bezahlte Lizenzen werden nur vom Eigentümer der Plattform ausgestellt.';

  @override
  String get cashierLicenseNotAllowed =>
      'Sie dürfen keine Lizenz für diesen Shop ausstellen.';

  @override
  String get cashierLicenseIssueFailed =>
      'Die Lizenz konnte nicht ausgestellt werden. Versuchen Sie es noch einmal.';

  @override
  String get cashierLicenseInvalidDays =>
      'Die Tage müssen zwischen 1 und 400 liegen.';

  @override
  String get cashierLicenseNeverExpires => 'Läuft nie ab';

  @override
  String cashierLicenseExpiresOn(String date) {
    return 'Läuft $date ab';
  }

  @override
  String get cashierLicensePrices => 'Preise für Kassenlizenzen';

  @override
  String cashierLicensePlanWithPrice(String plan, int price) {
    return '$plan: $price EGP';
  }

  @override
  String cashierLicensePlanPriceSoon(String plan) {
    return '$plan: Preis kommt bald';
  }

  @override
  String get cashierLicensePlanTrial => 'Kostenloses Verfahren';

  @override
  String get cashierLicensePlanMonthly => 'Monatlich';

  @override
  String get cashierLicensePlanBimonthly => 'Zwei Monate';

  @override
  String get cashierLicensePricesUnavailable => 'Konnte die Preise nicht laden';

  @override
  String get cashierLicensePlanQuarterly => 'Vierteljährlich';

  @override
  String get cashierLicensePlanSemiannual => 'Sechs Monate';

  @override
  String get cashierLicensePlanAnnual => 'Jährlich';

  @override
  String get cashierLicensePlanLifetime => 'Lebenszeit';

  @override
  String get cashierLicenseOpen => 'Kassenlizenz';

  @override
  String get cashierLicenseIssue => 'Ausstellen';

  @override
  String get cashierLicenseStatusIssued => 'Ausgestellt, nicht aktiviert';

  @override
  String get cashierLicenseStatusActive => 'Aktiv';

  @override
  String get cashierLicenseStatusExpired => 'Abgelaufen';

  @override
  String get cashierLicenseStatusSuspended => 'ausgesetzt';

  @override
  String get cancelOrderConfirmBody =>
      'Diese Bestellung stornieren? Wenn Sie bereits bezahlt haben, wird der Betrag zurückerstattet.';

  @override
  String get cancelOrderLimitNote =>
      'Sie können 2 Bestellungen pro Monat stornieren. Eine dritte Stornierung im selben Monat sperrt Ihr Konto für einige Tage. Wenn dies geschieht, wenden Sie sich an den Support in der App, um die wiederholten Stornierungen zu erklären.';

  @override
  String get cancelOrderKeep => 'Reihenfolge beibehalten';

  @override
  String get cancelOrderDone => 'Bestellung storniert';

  @override
  String get cancelOrderOutForDelivery =>
      'Die Bestellung ist bereits zur Lieferung aus und kann hier nicht storniert werden.';

  @override
  String get cancelOrderNotAllowed =>
      'Diese Bestellung kann nicht mehr storniert werden.';

  @override
  String get cancelOrderFailed =>
      'Die Bestellung konnte nicht storniert werden. Versuchen Sie es noch einmal.';

  @override
  String get refundRequestTitle => 'Beantragen einer Erstattung';

  @override
  String get refundReasonMissingItem => 'fehlender Posten';

  @override
  String get refundReasonWrongItem => 'Falscher Eintrag';

  @override
  String get refundReasonQuality => 'Qualitätsproblem';

  @override
  String get refundReasonLate => 'Zu spät angekommen';

  @override
  String get refundReasonDamaged => 'Beschädigt';

  @override
  String get refundReasonOther => 'andere';

  @override
  String get refundDetailsHint =>
      'Erzählen Sie uns, was passiert ist (optional)';

  @override
  String get refundSubmit => 'Send Request';

  @override
  String get refundRequestSent => 'Versendeter Erstattungsantrag';

  @override
  String get refundStatusPending => 'Erstattungsantrag wird geprüft';

  @override
  String get refundStatusApproved =>
      'Eine Rückerstattung, die Ihrem Wallet hinzugefügt wurde:';

  @override
  String get refundStatusRejected => 'Antrag auf Rückerstattung abgelehnt';

  @override
  String get refundErrorAlready =>
      'Eine Rückerstattungsanfrage besteht bereits für diese Bestellung.';

  @override
  String get refundErrorWindow =>
      'Das 14-tägige Rückerstattungsfenster ist verstrichen.';

  @override
  String get refundErrorNotEligible =>
      'Diese Bestellung hat keinen Anspruch auf eine Rückerstattung.';

  @override
  String get refundErrorGeneric =>
      'Konnte die Rückerstattungsanfrage nicht senden. Versuchen Sie es noch einmal.';

  @override
  String get returnRequestTitle => 'Antrag auf Rückgabe';

  @override
  String get returnPolicyWarning =>
      'Bargeld wird nur durch Rückgabe der Bestellung zurückerstattet. Die Ware muss in gutem Zustand sein und darf kein Essen oder Trinken sein. Sie tragen beide Lieferkosten: die Originallieferung und die Rücklieferung.';

  @override
  String returnCashBackHint(String goods, String delivery) {
    return 'Warenpreis: $goods EGP. Die ursprüngliche Lieferung ($delivery EGP) wird nicht zurückerstattet; die Rücksendung wird von der Rückerstattung abgezogen.';
  }

  @override
  String get returnFoodNotAllowed =>
      'Essen und Trinken können nicht zurückgegeben werden.';

  @override
  String get returnUseReturn =>
      'Cash Orders werden nur durch Rückgabe zurückerstattet.';

  @override
  String get returnRequestSent => 'Rücksendeanforderung';

  @override
  String get returnStatusPending => 'Rücksendeantrag wird überprüft';

  @override
  String get returnStatusApproved => 'Rückgabe genehmigt — Cashback:';

  @override
  String get returnAwaitingHandover =>
      'Bargeld wird Ihnen übergeben, wenn die Rückkehr gesammelt wird.';

  @override
  String get returnHanded => 'Cash wird zurückgegeben.';

  @override
  String get adminReturnKind => 'Rückgabe (Bargeld)';

  @override
  String get adminRefundKind => 'Rückerstattung (Wallet)';

  @override
  String get adminReturnCondition => 'Waren sind in gutem Zustand';

  @override
  String get adminReturnConditionRequired =>
      'Bestätigen Sie, dass die Ware zuerst in gutem Zustand ist';

  @override
  String get adminReturnFeeHint => 'Rücksendegebühr (EGP)';

  @override
  String get adminReturnFeeRequired => 'Anzugeben ist die Rücksendegebühr';

  @override
  String get adminReturnApproveBody =>
      'Cashback an den Kunden (Ware minus Rücksendung):';

  @override
  String get adminReturnConfirmHanded => 'Bestätigen Sie Cash Handed';

  @override
  String get adminReturnHanded => 'Verbuchte Bargeldübergabe';

  @override
  String get adminRefundRequests => 'Erstattungsanträge';

  @override
  String get adminRefundNone => 'Keine anhängigen Erstattungsanträge';

  @override
  String get adminRefundApproveBody =>
      'Gutschrift dieses Betrags an die Brieftasche des Kunden:';

  @override
  String get adminRefundRejectHint => 'Begründung für den Kunden';

  @override
  String get adminRefundNoteRequired =>
      'Ein Grund ist erforderlich, um abzulehnen';

  @override
  String get adminRefundApproved =>
      'Bewilligte und gutgeschriebene Rückerstattung';

  @override
  String get adminRefundRejected => 'Antrag auf Rückerstattung abgelehnt';

  @override
  String get merchantPayouts => 'Auszahlungen und Ledger';

  @override
  String get payoutRequest => 'Anfrage Auszahlung';

  @override
  String get payoutRequested => 'Auszahlungsanfrage gesendet';

  @override
  String get payoutRequestsTitle => 'Auszahlungsanträge';

  @override
  String get payoutLedgerTitle => 'Hauptbuch';

  @override
  String get payoutLedgerEmpty => 'Noch keine Ledgereinträge';

  @override
  String get payoutStatusApproved => 'Zugelassen';

  @override
  String get payoutErrorBalance =>
      'Der Betrag ist mehr als Ihr verfügbares Guthaben.';

  @override
  String get payoutErrorPending =>
      'Sie haben bereits eine ausstehende Auszahlungsanfrage.';

  @override
  String get payoutErrorAmount =>
      'Geben Sie einen gültigen Betrag an (bis zu 2 Dezimalstellen).';

  @override
  String get payoutErrorGeneric =>
      'Konnte die Auszahlungsaktion nicht abschließen. Versuchen Sie es noch einmal.';

  @override
  String get payoutErrorForbidden => 'Sie haben keine Erlaubnis, das zu tun.';

  @override
  String get adminPayoutRequests => 'Auszahlungsanträge';

  @override
  String get adminPayoutNone => 'Keine ausstehenden Auszahlungsanträge';

  @override
  String get adminPayoutApproveBody =>
      'Genehmigen und belasten Sie das Händlerbuch von:';

  @override
  String get adminPayoutApproved => 'Auszahlung genehmigt';

  @override
  String get adminPayoutRejected => 'Auszahlung abgelehnt';

  @override
  String get payoutErrorMerchantUnsupported =>
      'Auszahlungen werden noch nicht für Konten mit mehr als einem Shop oder ohne Shop unterstützt.';

  @override
  String get adminPayoutManualNote =>
      'Die Genehmigung zeichnet nur die Belastung im Händlerbuch auf. Die eigentliche Überweisung (InstaPay, Vodafone Cash oder Cash) erfolgt manuell durch das Personal.';

  @override
  String get adminWithdrawalApproveBody =>
      'Genehmigen Sie diesen Entzug. Der Betrag wurde bereits aus dem Kontostand des Fahrers gehalten, als die Anfrage erstellt wurde.';

  @override
  String get adminWithdrawalApproved => 'Rücknahme genehmigt';

  @override
  String get adminWithdrawalRejected =>
      'Abhebung abgelehnt – der gehaltene Betrag wurde an den Fahrer zurückgegeben';

  @override
  String get adminWithdrawalMarkedPaid => 'Abhebung als bezahlt gekennzeichnet';

  @override
  String get adminWithdrawalMarkPaid => 'Bezahlte Marknote';

  @override
  String get adminWithdrawalMarkPaidBody =>
      'Aufzeichnen, dass die Banküberweisung für diese Auszahlung gesendet wurde?';

  @override
  String get adminWithdrawalManualNote =>
      'Die Genehmigung autorisiert nur die Übertragung. Der Betrag wurde bereits zum Zeitpunkt der Anfrage aus dem Kontostand des Fahrers einbehalten; die Markierung zahlte nur Aufzeichnungen, dass die Banküberweisung gesendet wurde.';

  @override
  String get adminWithdrawalRejectHint => 'Dem Fahrer angezeigter Grund';

  @override
  String get adminWithdrawalNone => 'Keine Rücknahmeanträge';

  @override
  String get adminPayoutReverse => 'Reverse Auszahlung';

  @override
  String get adminPayoutReverseHint => 'Begründung für den Händler';

  @override
  String get adminPayoutReversed => 'Auszahlung rückgängig gemacht';

  @override
  String get adminPayoutMarkedPaid => 'Auszahlung markiert als bezahlt';

  @override
  String get adminPayoutMarkPaid => 'Bezahlte Marknote';

  @override
  String get adminPayoutMarkPaidBody =>
      'Aufzeichnen, dass die Banküberweisung für diese Auszahlung gesendet wurde?';

  @override
  String get payoutStatusReversed => 'Storniert';

  @override
  String get cartConflictTitle => 'Artikel aus einem anderen Geschäft';

  @override
  String cartConflictMessage(String merchantName) {
    return 'Ihr Warenkorb hat Artikel von $merchantName. Wenn Sie diesen Artikel hinzufügen, werden sie gelöscht und ein neuer Warenkorb aus diesem Geschäft gestartet.';
  }

  @override
  String get cartConflictStartNew => 'Starten Sie neuen Warenkorb';

  @override
  String get cartConflictMultiTitle =>
      'Fügen Sie aus einem anderen Shop hinzu?';

  @override
  String cartConflictMultiMessage(String merchantName) {
    return 'Ihr Warenkorb hat Artikel von $merchantName. Sie können auch aus diesem Shop hinzufügen - nur 5 EGP zusätzliche Lieferung für den zusätzlichen Shop.';
  }

  @override
  String get cartConflictMultiAdd =>
      'Aus einem anderen Shop hinzufügen (+5 EGP)';

  @override
  String get cartMultiStoreFeeNote =>
      '+5 EGP-Lieferung für jeden zusätzlichen Laden';

  @override
  String get cartOtherStoresLabel =>
      'Ihr Warenkorb hat Artikel aus anderen Geschäften';

  @override
  String checkoutOrdersPartialFailure(int count) {
    return 'Bestellungen aus $count-Läden gingen durch, aber der Rest traf ein Problem. Die Platzierten sind in Meinen Befehlen.';
  }

  @override
  String get checkoutOrdersAlreadyPlaced =>
      'Diese Befehle wurden bereits erteilt. Ihr werdet sie in Meinen Befehlen finden.';

  @override
  String get fulfillmentTypeLabel => 'Art der Erfüllung';

  @override
  String get fulfillmentTypeDelivery => 'Lieferung';

  @override
  String get fulfillmentTypeShipping => 'Schifffahrt';

  @override
  String get fulfillmentTypeHelper =>
      'Ein Laden, der in Gouvernements verschifft wird, teilt sich niemals einen Wagen mit anderen Geschäften.';

  @override
  String get appSection => 'App.';

  @override
  String get chooseAppLanguage => 'Wählen Sie die Sprache der App';

  @override
  String get languageChangeAnytime =>
      'Sie können die Sprache der App jederzeit ändern.';

  @override
  String get contactUs => 'Kontaktieren Sie uns';

  @override
  String get adminDeliveryPricing => 'Lieferpreis';

  @override
  String get adminDeliveryPricingNote =>
      'Änderungen gelten nur für neue Lieferanfragen. Bereits angeforderte Fahrten behalten ihren Preis.';

  @override
  String get adminPricingBaseFee => 'Grundgebühr';

  @override
  String get adminPricingPerKm => 'pro km';

  @override
  String get adminPricingPerKg => 'je kg';

  @override
  String get adminPricingMinFee => 'Mindestgebühr';

  @override
  String get adminPricingPriorityX => 'Prioritätsmultiplikator';

  @override
  String get adminPricingExpressX => 'Express-Multiplikator';

  @override
  String get adminPricingActive => 'Aktiv';

  @override
  String get adminPricingInvalid =>
      'Gültig gültige Nummern eingeben. Gebühren: Basis und Minimum bis zu 500, pro km und pro kg bis zu 50. Multiplikatoren zwischen 1 und 3.';

  @override
  String get adminPricingNotSaved =>
      'Nicht gerettet. Sie haben keine Erlaubnis, die Lieferpreise zu ändern.';

  @override
  String get adminPricingDisableWarning =>
      'Wenn Sie dies ausschalten, werden neue Anforderungen dieses Diensttyps blockiert, bis er wieder eingeschaltet ist.';

  @override
  String adminPricingConfirmSample(String fare) {
    return 'Musterpreis für 5 km, 1 kg, Standard: $fare';
  }

  @override
  String get adminPricingConfirmOff =>
      'Dieser Service wird abgeschaltet. Neue Anfragen werden blockiert.';

  @override
  String get permShopTypesManage => 'Verwalten von Shop-Typen';

  @override
  String get adminPricingSaved => 'Preis eingespart';

  @override
  String get adminPricingReadOnly =>
      'Nur Administratoren auf Länderebene und der Eigentümer können die Preise bearbeiten. Sie können sie hier sehen.';

  @override
  String adminPricingConfirmTitle(String service) {
    return 'Sparen Sie Preise für $service?';
  }

  @override
  String get adminPricingConfirmNewOnly => 'Gilt nur für neue Anfragen.';

  @override
  String get loginSecurityTitle => 'Login und Sicherheit';

  @override
  String get showSavedPassword => 'Zeigen Sie mein gespeichertes Passwort';

  @override
  String get savedPasswordTitle => 'Gespeichertes Passwort';

  @override
  String get noSavedPassword =>
      'Auf diesem Gerät wird kein Passwort gespeichert. Schalten Sie den Fingerabdruck-Login ein, um ihn hier zu speichern.';

  @override
  String get deviceLockReason =>
      'Bestätigen Sie, dass Sie mit Ihrem Fingerabdruck oder Ihrer Telefonsperre sind';

  @override
  String get deviceLockFailed =>
      'Ich konnte deine Identität nicht bestätigen. Nichts wurde geändert.';

  @override
  String get setLoginPassword => 'Anmeldekennwort festlegen oder ändern';

  @override
  String get setLoginPasswordHint =>
      'Verwenden Sie dieses Passwort mit Ihrer E-Mail oder Ihrem Benutzernamen, um sich anzumelden.';

  @override
  String get loginPasswordSaved =>
      'Passwort gespeichert. Sie können sich jetzt damit anmelden.';

  @override
  String get changeEmail => 'E-Mail ändern';

  @override
  String get changeEmailHint =>
      'Wir senden einen Bestätigungslink an die neue Adresse. Ihre E-Mail ändert sich erst, nachdem Sie sie geöffnet haben.';

  @override
  String get newEmailLabel => 'Neue Email';

  @override
  String get emailChangeSent =>
      'Überprüfen Sie Ihre neue E-Mail und öffnen Sie den Link, um die Änderung zu bestätigen.';

  @override
  String get adminWorkRequests => 'Arbeitsanfragen';

  @override
  String get workRequestsEmpty => 'Keine anhängigen Arbeitsanfragen';

  @override
  String get workRequestsEmptyApproved => 'Keine genehmigten Anträge';

  @override
  String get workRequestsEmptyRejected => 'Keine abgelehnten Anträge';

  @override
  String get workRequestsEmptyAll => 'Noch keine Bewerbungen';

  @override
  String get workRequestsOwnerOnly =>
      'Nur der Eigentümer kann Arbeitsanfragen überprüfen';

  @override
  String get workRequestDetails => 'Angaben zum Antrag';

  @override
  String get workRequestViewDetails => 'Angaben zur Darstellung';

  @override
  String get workRequestSubmittedAt => 'Eingereicht';

  @override
  String get workRequestsTitleShort => 'Anträge';

  @override
  String get workRequestFilterType => 'Typ';

  @override
  String get workRequestRejectTitle => 'Antrag ablehnen';

  @override
  String get workRequestReasonRequired => 'Ablehnungsgrund erforderlich';

  @override
  String get workRequestNoDocuments => 'Keine Unterlagen beigefügt';

  @override
  String get workRequestTypeAreaAdmin => 'Gebietsverwalter';

  @override
  String get workRequestFieldFullName => 'Vollständiger Name';

  @override
  String get workRequestFieldService => 'Dienstleistungen';

  @override
  String get workRequestFieldWhy =>
      'Warum diese Person mit uns arbeiten möchte';

  @override
  String get workRequestDocuments => 'Dokumente';

  @override
  String get adminUrgentInbox => 'Benötigt jetzt Aufmerksamkeit';

  @override
  String get workRequestTypeMerchant => 'Händler';

  @override
  String get workRequestTypeProvider => 'Händler (Dienstleistungen)';

  @override
  String get workRequestTypeDriver => 'Lieferkapitän';

  @override
  String get workRequestIdCard => 'Nationales Personalausweisfoto';

  @override
  String get workRequestViewIdCard => 'Nationale ID Foto ansehen';

  @override
  String get workRequestNoIdCard =>
      'Kein ID-Foto (für Händler nicht erforderlich)';

  @override
  String get workRequestOptionalDocs => 'Zugesandte Fakultativdokumente';

  @override
  String get workRequestDrivingLicense => 'Führerschein';

  @override
  String get workRequestTradeLicense => 'Handelslizenz';

  @override
  String get workRequestCommercialRegister => 'Handelsregister';

  @override
  String get workRequestConfirmApprove =>
      'Genehmigen Sie diesen Antrag? Das mitglied wird zu diesem kontotyp und wird aufgefordert, die passende app herunterzuladen.';

  @override
  String get authOr => 'oder';

  @override
  String get authContinueWithGoogle => 'Weiter mit Google';

  @override
  String get authContinueWithFacebook => 'Weiter mit Facebook';

  @override
  String get authLoginIdentifierHint => 'Mobilgerät, Benutzername oder E-Mail';

  @override
  String get forgotPasswordIntro =>
      'Keine Sorge! Geben Sie Ihre E-Mail ein und wir senden Ihnen einen Reset-Link.';

  @override
  String get forgotPasswordSendLink => 'Senden Sie Link';

  @override
  String get forgotPasswordSent =>
      'Wenn diese E-Mail bei uns registriert ist, erreicht Sie ein Reset-Link in wenigen Minuten. Überprüfen Sie auch Ihren Spam-Ordner.';

  @override
  String get forgotPasswordEmailInvalid =>
      'Geben Sie die E-Mail-Adresse Ihres Kontos ein.';

  @override
  String get biometricSignInFirst =>
      'Melden Sie sich einmal mit Ihrem Passwort an. Danach funktioniert das Fingerabdruck-Login.';

  @override
  String forgotPasswordResendIn(int seconds) {
    return 'Erneut senden in $seconds s';
  }

  @override
  String get authFullNameHint => 'Vollständiger Name';

  @override
  String get authMobileHint => 'Mobilfunknummer';

  @override
  String get authAgreeTo => 'Ich stimme dem zu';

  @override
  String get authTermsLink => 'Allgemeine Geschäftsbedingungen';

  @override
  String get authTermsRequired =>
      'Sie müssen die Bedingungen akzeptieren, um fortzufahren.';

  @override
  String get authHaveAccount => 'Haben Sie bereits ein Konto?';

  @override
  String get authSessionExpired =>
      'Ihre Sitzung endete. Bitte melden Sie sich erneut an.';

  @override
  String get authInvalidCredentials => 'Falsche Login-Daten oder Passwort.';

  @override
  String get authTooManyAttempts =>
      'Zu viele Versuche. Bitte versuchen Sie es gleich noch einmal.';

  @override
  String get authSignupFailed =>
      'Wir konnten Ihr Konto jetzt nicht erstellen. Bitte versuchen Sie es später noch einmal.';

  @override
  String get authApplicantHint =>
      'Neu hier? Erstellen Sie zuerst ein Kundenkonto und tippen Sie dann in Ihrem Profil auf \"Arbeiten Sie mit uns\", um sich zu bewerben.';

  @override
  String get resetPasswordTitle => 'Setzen Sie ein neues Passwort';

  @override
  String get resetPasswordIntro =>
      'Wählen Sie ein neues Passwort für Ihr Konto.';

  @override
  String get resetPasswordSave => 'Passwort speichern';

  @override
  String get resetPasswordDone =>
      'Passwort geändert. Melden Sie sich mit Ihrem neuen Passwort an.';

  @override
  String get resetPasswordFailed =>
      'Das Passwort konnte nicht geändert werden. Möglicherweise ist der Link abgelaufen. Fordern Sie eine neue an.';

  @override
  String get workSvcMotorcycle => 'Krafträder';

  @override
  String get workSvcTukTuk => 'Tuk-tuk';

  @override
  String get workSvcTricycle => 'Dreirad';

  @override
  String get workSvcCar => 'Fahrzeug';

  @override
  String get workSvcRestaurant => 'Restaurant';

  @override
  String get workSvcCafe => 'Café';

  @override
  String get workSvcBakery => 'Backwaren';

  @override
  String get workSvcSweets => 'Süßigkeiten';

  @override
  String get workSvcGrocery => 'Lebensmittel';

  @override
  String get workSvcSupermarket => 'Supermarkt';

  @override
  String get workSvcFashion => 'Mode';

  @override
  String get workSvcElectronics => 'Elektronik';

  @override
  String get workSvcGeneral => 'Generallager';

  @override
  String get workSvcPlumbing => 'Sanitäranlagen';

  @override
  String get workSvcElectrical => 'Elektrisch';

  @override
  String get workSvcCleaning => 'Reinigung';

  @override
  String get workSvcHandyman => 'Handlanger';

  @override
  String get workSvcCarpentry => 'Tischlerei';

  @override
  String get workSvcAcMaintenance => 'AC-Erhaltung';

  @override
  String get workSvcPainting => 'Malerei';

  @override
  String get workSvcPestControl => 'Schädlingsbekämpfung';

  @override
  String get workSvcApplianceRepair => 'Reparatur von Geräten';

  @override
  String get workSvcDoctor => 'Arzt';

  @override
  String get workSvcClinic => 'Klinik';

  @override
  String get workSvcHomeServices => 'Dienstleistungen zu Hause';

  @override
  String get workSvcAdvertising => 'Werbung und Promotion';

  @override
  String get workSvcOther => 'andere';

  @override
  String get workWithUsTitle => 'Arbeiten Sie mit uns';

  @override
  String get workWithUsSubtitle =>
      'Wählen Sie den Kontotyp und senden Sie Ihre Anfrage';

  @override
  String get workWithUsChooseService => 'Wählen Sie den Service';

  @override
  String get workWithUsChooseVehicle => 'Wählen Sie das Fahrzeug';

  @override
  String get workWithUsBusinessName => 'Firmenname';

  @override
  String get workWithUsFullName => 'Vollständiger Name';

  @override
  String get workWithUsIdPhoto => 'ID-Foto';

  @override
  String get workWithUsRequired => 'erforderlich';

  @override
  String get workWithUsOptional => 'Fakultativ';

  @override
  String get workWithUsDrivingLicense => 'Fahrzeugführerschein';

  @override
  String get workWithUsTradeLicense => 'Handelslizenz/Steuerkarte';

  @override
  String get workWithUsCommercialRegister => 'Handelsregister';

  @override
  String get workWithUsOptionalNote =>
      'Optionale Dokumente sind jetzt nicht erforderlich und können später hinzugefügt werden.';

  @override
  String get workWithUsSubmit => 'Send Request';

  @override
  String get workWithUsReviewNote =>
      'Ihre Anfrage wird von der Verwaltung vor der Aktivierung überprüft.';

  @override
  String get workWithUsAttached => 'Beiliegend';

  @override
  String get workWithUsPendingTitle => 'Ihre Anfrage wird geprüft';

  @override
  String get workWithUsPendingBody =>
      'Wir werden Sie benachrichtigen, sobald die Verwaltung entscheidet.';

  @override
  String get workWithUsCancel => 'Antrag auf Stornierung';

  @override
  String get workWithUsCancelled => 'Antrag abgesagt.';

  @override
  String get workWithUsRejectedTitle =>
      'Ihre letzte Anfrage wurde nicht genehmigt';

  @override
  String get workWithUsSent =>
      'Versendeter Antrag. Wir werden Sie nach der Überprüfung benachrichtigen.';

  @override
  String get workWithUsIdRequired => 'Das ID-Foto ist erforderlich.';

  @override
  String get workWithUsNameRequired => 'Geben Sie den Firmennamen ein.';

  @override
  String get workWithUsFullNameRequired =>
      'Geben Sie Ihren vollständigen Namen ein.';

  @override
  String get workWithUsServiceRequired => 'Wählen Sie zuerst eine Option.';

  @override
  String get workWithUsErrPending => 'Sie haben bereits einen Antrag geprüft.';

  @override
  String get workWithUsErrRate =>
      'Heute sind es zu viele Anfragen. Versuchen Sie es morgen noch einmal.';

  @override
  String get workWithUsErrUpload =>
      'Konnte die Datei nicht hochladen. Versuchen Sie es noch einmal.';

  @override
  String get workWithUsErrNotEligible =>
      'Nur aktive Kundenkonten können diese Anfrage senden.';

  @override
  String get workWithUsAreaAdminRole =>
      'Gebietsadmin: Sie betreuen ein ganzes Gebiet - besuchen Geschäfte, nehmen sie auf, zeigen ihnen die App und melden Probleme aus Ihrem Gebiet. Der Antrag geht an das Büro, das Sie direkt kontaktiert.';

  @override
  String get workWithUsAreaAdminRegion => 'Das Gebiet, das Sie betreuen';

  @override
  String get workWithUsAreaAdminWhy => 'Warum möchten Sie mit uns arbeiten?';

  @override
  String get workWithUsAreaAdminWhyRequired =>
      'Bitte begründen Sie Ihre Bewerbung.';

  @override
  String get workWithUsAreaAdminTermsAccept =>
      'Ich akzeptiere die Bedingungen der Rolle';

  @override
  String get workWithUsAreaAdminTermsRequired =>
      'Bitte akzeptieren Sie zuerst die Bedingungen.';

  @override
  String get workWithUsAreaAdminTermsClosed =>
      'Bewerbungen für die Rolle als Gebietsadmin sind derzeit nicht offen. Versuchen Sie es bald erneut.';

  @override
  String get workWithUsAreaAdminRegionRequired =>
      'Bitte wählen Sie zuerst das Gebiet.';

  @override
  String get workWithUsAreaAdminAlready => 'Sie sind bereits Gebietsadmin.';

  @override
  String workWithUsRejectedReason(String reason) {
    return 'Grund: $reason';
  }

  @override
  String get workApprovedTitle =>
      'Herzlichen Glückwunsch! Ihr Antrag wurde genehmigt';

  @override
  String get workApprovedBody =>
      'Ihr Account ist aktiv. Laden Sie die passende App herunter und melden Sie sich mit den gleichen Details an.';

  @override
  String get workApprovedDownload => 'Laden Sie die App herunter';

  @override
  String get workApprovedLater => 'Später';

  @override
  String get authSignupClosedTitle => 'Neue Anmeldungen bald geöffnet';

  @override
  String get authSignupClosedBody =>
      'Wir bereiten uns darauf vor, neue Mitglieder zu begrüßen. Wenn Sie bereits ein Konto haben, melden Sie sich unten an.';

  @override
  String get authSignupClosedGoogle =>
      'Sie können auch mit Google über den Anmeldebildschirm fortfahren.';

  @override
  String get authSignupBusy =>
      'Viele Leute melden sich gerade an. Bitte versuchen Sie es in wenigen Minuten noch einmal.';

  @override
  String get authSignupWait =>
      'Bitte warten Sie eine Minute, dann versuchen Sie es noch einmal.';

  @override
  String get linkExpiredTitle => 'Dieser Link kann nicht mehr verwendet werden';

  @override
  String get linkExpiredBody =>
      'Der Link ist abgelaufen oder wurde bereits verwendet. Wenn Ihr Konto noch nicht aktiv ist, melden Sie sich an und wir bieten Ihnen an, eine neue Aktivierungs-E-Mail zu senden. Für ein Passwort-Reset fordern Sie einen neuen Reset-Link an.';

  @override
  String get verifiedBadgeTitle => 'Verifiziertes Abzeichen';

  @override
  String get verifiedBadgeGranted => 'Konto wird verifiziert';

  @override
  String get verifiedBadgeNotGranted => 'Konto ist nicht verifiziert';

  @override
  String get verifiedBadgeGrant => 'Verifiziertes Abzeichen der Zuwendung';

  @override
  String get verifiedBadgeRevoke => 'Verifiziertes Badge entfernen';

  @override
  String get verifiedBadgeDone => 'Verifiziertes Badge aktualisiert';

  @override
  String get verifiedBadgeDocsMissing =>
      'Erforderliche Dokumente sind nicht vollständig';

  @override
  String get verifiedBadgeReviewIncomplete =>
      'Die Account Review ist noch nicht abgeschlossen';

  @override
  String get verifiedBadgeNoPermission =>
      'Sie haben keine Erlaubnis, eine Überprüfung zu erteilen';

  @override
  String get verifiedBadgeOwnerOnly =>
      'Nur der Eigentümer oder ein Administrator, den der Eigentümer zugelassen hat, kann eine Überprüfung erteilen';

  @override
  String get verifiedBadgeDocIdCard => 'Nationaler Personalausweis';

  @override
  String get verifiedBadgeDocDrivingLicense => 'Führerschein';

  @override
  String get verifiedBadgeDocTradeLicense => 'Handelslizenz';

  @override
  String get verifiedBadgeDocCommercialRegister => 'Handelsregister';

  @override
  String verifiedBadgeMissingDocs(String docs) {
    return 'Fehlende Dokumente: $docs';
  }

  @override
  String get workApprovedRibbon => 'Herzlichen Glückwunsch!';

  @override
  String get workApprovedLine => 'Ihr Antrag wurde genehmigt.';

  @override
  String workApprovedAs(String role) {
    return 'Sie können jetzt mit uns als $role arbeiten.';
  }

  @override
  String get workRoleDriver => 'Lieferkapitän';

  @override
  String get workRoleMerchant => 'ein Händler';

  @override
  String get workRoleProvider => 'ein Händler';

  @override
  String get workApprovedDownloadDriver => 'Laden Sie die Captain App herunter';

  @override
  String get workApprovedDownloadMerchant =>
      'Laden Sie die Händler-App herunter';

  @override
  String get workApprovedDownloadProvider =>
      'Laden Sie die Händler-App herunter';

  @override
  String get saveAccountPromptTitle =>
      'Speichern Sie dieses Konto auf diesem Gerät?';

  @override
  String get saveAccountPromptMessage =>
      'Speichern fragt auch nach ihrem fingerabdruck oder gerätesperre jedes mal, wenn sie die app öffnen. Das nächste Mal können Sie sich über den Button gespeicherte Konten anmelden. Ihr Passwort bleibt nur auf diesem Gerät verschlüsselt.';

  @override
  String get saveAccountNoThanks => 'Nein danke';

  @override
  String get verifiedCelebrationLine => 'Ihr Account ist verifiziert.';

  @override
  String verifiedCelebrationAs(String role) {
    return 'Ihr Konto ist jetzt als $role verifiziert.';
  }

  @override
  String get verifiedCelebrationBodyGeneric =>
      'Ihr Konto ist jetzt verifiziert.';

  @override
  String get verifiedCelebrationGreat => 'Groß';

  @override
  String get activatedCelebrationLine => 'Ihr Account ist aktiv.';

  @override
  String get activatedCelebrationBody =>
      'Ihre E-Mail wird bestätigt. Willkommen bei Delwaqty!';

  @override
  String get activatedCelebrationContinue => 'Weiterfahren';

  @override
  String get biometricNeedsPassword =>
      'Fingerprint Login benötigt ein Passwort. Ihr Konto hat sich bei Google oder Facebook angemeldet und hat noch keines: Verwenden Sie das Passwort vergessen auf dem Anmeldebildschirm, um eines festzulegen, und kommen Sie dann zurück.';

  @override
  String get biometricNeedsIdentifier =>
      'Fügen Sie zuerst einen Benutzernamen oder eine Telefonnummer zu Ihrem Profil hinzu und schalten Sie dann die Fingerabdruckanmeldung ein.';

  @override
  String get adminHeroGmv => 'Gesamtverkäufe (GMV)';

  @override
  String get adminHeroAccrued => 'Aufgelaufen (nicht verdient)';

  @override
  String get adminAllActions => 'Alle Aktionen';

  @override
  String get adminHeroDelivered => 'Lieferaufträge';

  @override
  String get adminHeroAllTime => 'Alle Zeiten';

  @override
  String get opProofVisible =>
      'Der Händler wird das Beweisbild sehen, das Sie anhängen.';

  @override
  String get opOwnerOnly => 'Nur der Händler kann die Zahlungen verwalten.';

  @override
  String get adminNotifUnreadTab => 'ungelesen';

  @override
  String adminNotifUnreadCount(int count) {
    return '$count ungelesen';
  }

  @override
  String get adminNotifAllRead => 'Alle aufgeholt';

  @override
  String get adminNavFinance => 'Finanzen';

  @override
  String get adminNavMembers => 'Mitglieder';

  @override
  String get adminNavMore => 'Mehr';

  @override
  String get savedAccountsTitle => 'Gespeicherte Konten';

  @override
  String get savedAccountNeedsPassword =>
      'Melden Sie sich mit Ihrem Passwort an';

  @override
  String get saveAccountOffNotice =>
      'Fingerprint Save ist auf diesem Telefon ausgeschaltet. Schalten Sie es vom Schalter auf dem Anmeldeformular wieder ein.';

  @override
  String get chooseSavedAccount => 'Wählen Sie ein Konto';

  @override
  String get saveAccountPromptMessageV2 =>
      'Ihr Login wird auf diesem Telefon verschlüsselt aufbewahrt und mit Ihrem Fingerabdruck geöffnet. Wenn Sie sich abmelden, bleibt dieses Konto auf diesem Telefon angemeldet, bis Sie es entfernen.';

  @override
  String get saveAccountSwitchLabel =>
      'Speichern Sie dieses Konto (Fingerabdruck-Anmeldung)';

  @override
  String get savedAccountStaysSignedIn =>
      'Dieses Konto bleibt auf diesem Telefon angemeldet. Entfernen Sie es aus den gespeicherten Konten, um es abzumelden.';

  @override
  String get accountRemovedPendingRevoke =>
      'Von diesem Telefon entfernt. Es wird auf dem server angemeldet, wenn sie wieder online sind.';

  @override
  String get fingerprintSavedAccountsOff =>
      'Gespeicherte Konten benötigen einen Fingerabdruck auf diesem Telefon.';

  @override
  String get setPasswordPromptTitle => 'Ein Passwort festlegen';

  @override
  String get setPasswordPromptMessage =>
      'Sie haben sich bei Google angemeldet. Fügen Sie ein Passwort hinzu, damit Sie sich auch mit Ihrem Benutzernamen oder Ihrer Telefonnummer anmelden können.';

  @override
  String get setPasswordLater => 'Später';

  @override
  String get setPasswordNow => 'Setzen Sie das Passwort';

  @override
  String get signOutAllDevices => 'Abmelden von allen Geräten';

  @override
  String get signOutAllDevicesConfirm =>
      'Dies signiert Ihr Konto überall, einschließlich dieses Telefons. Weiter so?';

  @override
  String get passwordSetOthersSignedOut =>
      'Passwort-Set. Andere Geräte wurden abgemeldet.';

  @override
  String get welcomeBackLabel => 'Willkommen zurück,';

  @override
  String get signInWithFingerprint => 'Melden Sie sich mit Fingerabdruck an';

  @override
  String get usePasswordInstead => 'Verwenden Sie stattdessen das Passwort';

  @override
  String get switchAccount => 'Wechselkonto';

  @override
  String get addAnotherAccount => 'Einen anderen Account hinzufügen';

  @override
  String get removeFromThisPhone =>
      'Entfernen Sie dieses Konto von diesem Telefon';

  @override
  String get turnOnFingerprintTitle => 'Fingerprint Login einschalten?';

  @override
  String get turnOnFingerprintYes => 'Ja, einschalten';

  @override
  String get turnOnFingerprintNotNow => 'Nicht jetzt';

  @override
  String removeSessionConfirm(String name) {
    return 'Entfernen Sie $name von diesem Telefon? Es wird auf diesem Telefon und auf allen Ihren anderen Geräten angemeldet, und die Fingerabdruck-Anmeldung dafür wird ausgeschaltet.';
  }

  @override
  String get accountRemovedNotRevoked =>
      'Von diesem Telefon entfernt, konnte aber nicht auf dem Server angemeldet werden. Um seine sitzungen auf anderen geräten zu beenden, melden sie sich an und verwenden sie sign aus allen geräten.';

  @override
  String get fingerprintLoginToggleTitle => 'Fingerabdruck-Login';

  @override
  String get fingerprintLoginToggleSubtitle =>
      'Melden Sie sich bei diesem Konto auf diesem Telefon mit Ihrem Fingerabdruck an.';

  @override
  String get fingerprintLoginTurnedOff =>
      'Fingerprint Login ist ausgeschaltet. Dieses Telefon bleibt angemeldet, bis Sie sich abmelden.';

  @override
  String get adminFinanceTools => 'Finanzinstrumente';

  @override
  String get financeMerchantCommission => 'Handelskommission';

  @override
  String get commissionSpecificAccount => 'Spezifisches Konto';

  @override
  String get markDelivering => 'Mark liefert';

  @override
  String adminOrdersToday(int count) {
    return 'Bestellungen heute: $count';
  }

  @override
  String get adminOrderStatusUpdated => 'Auftragsstatus aktualisiert';

  @override
  String get adminOrderMsgUnauthenticated => 'Bitte melden Sie sich erneut an.';

  @override
  String get adminOrderMsgNotFound => 'Ordnung nicht gefunden.';

  @override
  String get adminOrderMsgForbidden =>
      'Sie haben keine Erlaubnis, diese Reihenfolge zu ändern.';

  @override
  String get adminOrderMsgInvalidStatus => 'Dieser Status ist nicht gültig.';

  @override
  String get adminOrderMsgTerminal =>
      'Dieser Auftrag ist bereits abgeschlossen.';

  @override
  String get adminOrderMsgCompletionFlow =>
      'Die Lieferung erfolgt durch den Händler oder den Fahrer, nicht von hier.';

  @override
  String get adminOrderMsgInvalidTransition =>
      'Diese Reihenfolge kann sich noch nicht in diesen Status bewegen.';

  @override
  String get adminOrderMsgDriverRequired =>
      'Weisen Sie zuerst einen Fahrer zu.';

  @override
  String get adminOrderMsgAssignedFlow =>
      'Diese Bestellung wird durch die verknüpfte Lieferung verwaltet.';

  @override
  String get adminDeliveryCancelTitle => 'Stornierung der Lieferung';

  @override
  String get adminOrderMsgReasonRequired => 'Geben Sie zuerst einen Grund ein.';

  @override
  String get adminDeliveryMsgLinkedToOrder =>
      'Diese Lieferung gehört zu einer Bestellung. Ändern Sie es aus der Reihenfolge.';

  @override
  String get adminDeliveryMsgNotDelivery => 'Das ist keine Lieferung.';

  @override
  String get adminDeliveryMsgProofRequired =>
      'Die Lieferung erfordert ein Proof-Foto oder Bargeld gesammelt zuerst.';

  @override
  String get adminDeliveryMsgPaymentSettled =>
      'Diese Lieferung ist bereits bezahlt. Stornieren Sie es von der Bestellung, so dass es zurückerstattet wird.';

  @override
  String get adminDeliveryMsgInCustody =>
      'Die Ware ist beim Fahrer. Dies ist ein Vorfall, keine Absage.';

  @override
  String get adminOrderMsgNotCancellable =>
      'Diese Bestellung kann nicht mehr storniert werden.';

  @override
  String get adminOrderMsgOutForDelivery =>
      'Die Bestellung ist zur Lieferung aus und kann nicht storniert werden.';

  @override
  String get adminOrderCancelConfirmTitle => 'Diese Bestellung stornieren?';

  @override
  String get adminOrderCancelConfirmBody =>
      'Wenn der Kunde bereits bezahlt hat, wird der Betrag an seine Brieftasche zurückgegeben. Stock wird freigegeben. Das kann nicht rückgängig gemacht werden.';

  @override
  String get adminOrderKeepOrder => 'Reihenfolge beibehalten';

  @override
  String adminActiveOrdersBadge(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count aktive Bestellungen',
      one: '$count aktive Bestellung',
      zero: 'Keine aktiven Bestellungen',
    );
    return '$_temp0';
  }

  @override
  String adminPendingMerchantsBadge(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Händler in Prüfung',
      one: '$count Händler in Prüfung',
      zero: 'Keine Händler in Prüfung',
    );
    return '$_temp0';
  }

  @override
  String get homeSearchPill => 'Suchen';

  @override
  String get homeSearchHint => 'Nahrung suchen, Märkte...';

  @override
  String get homeSearchRecentTitle => 'Kürzlich gesucht';

  @override
  String get homeSearchRecentClear => 'klar';

  @override
  String get homeSearchSuggestTitle => 'Vorschläge';

  @override
  String get homeSearchSectionCategories => 'Kategorien';

  @override
  String get homeSearchSectionMerchants => 'Geschäfte und Dienstleistungen';

  @override
  String get homeSearchRemoveRecent => 'Aus der Geschichte entfernen';

  @override
  String get homeLocationCollapse => 'Standort des Verstecks';

  @override
  String get homeLocationShow => 'Zeigen Sie mir meinen Standort';

  @override
  String get homeSuggestRestaurants => 'Restaurants in Ihrer Nähe';

  @override
  String get homeSuggestSupermarkets => 'Supermärkte';

  @override
  String get homeSuggestFruitVeg => 'Obst und Gemüse';

  @override
  String homeAreYouIn(String village) {
    return 'Bist du in $village?';
  }

  @override
  String get homeAreaSaved => 'Dein Bereich ist gerettet';

  @override
  String get homeChange => 'Änderung';

  @override
  String get homeChooseAnotherArea => 'Wählen Sie einen anderen Bereich';

  @override
  String get homeDismiss => 'Entlassung';

  @override
  String get homeCloseSearch => 'Enge Suche';

  @override
  String get homeYourLocation => 'Ihr Standort';

  @override
  String get homeSearchSeeAll => 'Sehen Sie alle Ergebnisse';

  @override
  String get orderChatWithStore => 'Chat mit dem Shop';

  @override
  String get orderChatWithDriver => 'Chat mit dem Fahrer';

  @override
  String get orderChatClosedMerchant =>
      'Der Laden hat diesen Chat geschlossen. Sie können es immer noch lesen.';

  @override
  String get orderChatClosedDriver =>
      'Der Fahrer hat diesen Chat geschlossen. Sie können es immer noch lesen.';

  @override
  String get orderChatClosedAdmin =>
      'Der Support hat diesen Chat geschlossen. Sie können es immer noch lesen.';

  @override
  String get orderChatClosedRated =>
      'Chat geschlossen: Die Bestellung wurde geliefert und bewertet.';

  @override
  String get orderChatClosedAuto =>
      'Der chat wurde nach einem tag automatisch geschlossen.';

  @override
  String get orderChatClosedCancelled =>
      'Chat geschlossen, weil die bestellung storniert wurde.';

  @override
  String get orderChatRate => 'Bewerte diesen Chat';

  @override
  String get orderChatRatedThanks => 'Vielen Dank für Ihre Bewertung.';

  @override
  String get orderChatComplain => 'Melden Sie ein Problem';

  @override
  String get orderChatComplainSent =>
      'Ihr Bericht wurde an das Team geschickt.';

  @override
  String get orderChatCategoryConduct => 'Unangemessenes Verhalten im Chat';

  @override
  String get orderChatCategoryNotAsExpected => 'Bestellung nicht wie erwartet';

  @override
  String get orderChatErrNotActive =>
      'Der chat öffnet sich, sobald der laden ihre bestellung bestätigt.';

  @override
  String get orderChatErrClosed => 'Dieser Chat ist geschlossen.';

  @override
  String get orderChatErrForbidden => 'Sie dürfen diesen chat nicht verwenden.';

  @override
  String get orderChatErrNoDriver =>
      'Für diesen Auftrag ist noch kein Fahrer zugewiesen.';

  @override
  String get orderChatErrAlreadyClosed =>
      'Dieser chat ist bereits geschlossen.';

  @override
  String get orderChatErrAlreadyComplained =>
      'Sie haben diesen chat bereits gemeldet.';

  @override
  String get orderChatErrInvalidCategory =>
      'Bitte wählen Sie einen gültigen Berichtstyp.';

  @override
  String get orderChatErrInvalidRating => 'Bitte wählen Sie 1 bis 5 Sterne.';

  @override
  String get orderChatErrNotRateable =>
      'Sie können den chat bewerten, nachdem die bestellung geliefert wurde.';

  @override
  String get orderChatCloseConfirm =>
      'Schließen Sie diesen Chat? Es können keine neuen Nachrichten verschickt werden, aber jeder kann sie trotzdem lesen.';

  @override
  String get checkoutPinHint =>
      'Der Zustellstift bleibt am Kartenpunkt. Verwenden Sie die Map-Taste, um es zu bewegen.';

  @override
  String get quickRateTitle => 'Wie war deine letzte Bestellung?';

  @override
  String get quickRateLater => 'Nicht jetzt';

  @override
  String quickRateStarLabel(int n) {
    return '$n von 5 Sternen';
  }

  @override
  String get orderChatClose => 'Close Chat';

  @override
  String get orderChatWithCustomer => 'Chat mit dem Kunden';

  @override
  String get earningsToday => 'Heute';

  @override
  String get dailyTargetSet => 'Setzen Sie ein Ziel';

  @override
  String get dailyTargetEditButton => 'Ziel bearbeiten';

  @override
  String get dailyTargetEdit => 'Tägliches Ziel';

  @override
  String get dailyTargetReached => 'Ziel erreicht. Tolle Arbeit!';

  @override
  String dailyTargetProgress(String earned, String target) {
    return '$earned von $target';
  }

  @override
  String get problemRadarTitle => 'Problemradar';

  @override
  String get problemRadarOwnerOnly =>
      'Dieser Bildschirm ist nur für den Besitzer.';

  @override
  String get problemRadarAllClear => 'Alles klar';

  @override
  String get problemRadarOverallGreen => 'Alles sieht gut aus';

  @override
  String get problemRadarOverallAmber => 'braucht Aufmerksamkeit';

  @override
  String get problemRadarOverallRed => 'Etwas ist kaputt';

  @override
  String get problemRadarLevelGreen => 'OK';

  @override
  String get problemRadarLevelAmber => 'Uhrzeit';

  @override
  String get problemRadarLevelRed => 'Problem';

  @override
  String get problemRadarWindow15 => '15 min.';

  @override
  String get problemRadarWindow60 => '1 Stunde';

  @override
  String get problemRadarWindow1440 => '24 Stunden';

  @override
  String get problemRadarFilterAll => 'alle';

  @override
  String get problemRadarClassCode => 'Code';

  @override
  String get problemRadarClassOps => 'Betrieb';

  @override
  String get problemRadarClassUx => 'Design';

  @override
  String problemRadarWhere(String where) {
    return 'Wo: $where';
  }

  @override
  String get problemRadarSuggested => 'Vorgeschlagene Maßnahmen';

  @override
  String problemRadarTrend(String delta) {
    return '$delta vs. vorherige Periode';
  }

  @override
  String get problemRadarDetailsTitle => 'Einzelheiten';

  @override
  String problemRadarAgeMinutes(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n Minuten',
      one: '$n Minute',
    );
    return '$_temp0';
  }

  @override
  String problemRadarAgeHours(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n Stunden',
      one: '$n Stunde',
    );
    return '$_temp0';
  }

  @override
  String problemRadarAgeDays(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n Tage',
      one: '$n Tag',
    );
    return '$_temp0';
  }

  @override
  String get problemRadarStatusPending => 'Ausstehend';

  @override
  String get problemRadarStatusConfirmed => 'Bestätigt';

  @override
  String get problemRadarStatusPreparing => 'Vorbereitung';

  @override
  String get problemRadarStatusReady => 'Fertig';

  @override
  String get problemRadarStatusDelivering => 'Auf dem Weg';

  @override
  String get problemRadarStatusDelivered => 'Geliefert';

  @override
  String get problemRadarStatusFailed => 'Fehlgeschlagen';

  @override
  String get problemRadarStatusSent => 'Abgesandt';

  @override
  String get problemRadarStatusLocked => 'Verriegelt';

  @override
  String get problemRadarStatusExpired => 'Abgelaufen';

  @override
  String get problemRadarStatusWithinAllowance => 'Innerhalb der Zulage';

  @override
  String get problemRadarStatusOverAllowance => 'Überprovision';

  @override
  String get problemRadarWhereMerchantConfirm =>
      'Bestellungen: Warten auf die Bestätigung des Händlers';

  @override
  String get problemRadarWhereDispatch => 'Dispatch: Einen Fahrer finden';

  @override
  String get problemRadarWhereRedispatch => 'Dispatch: erneut senden';

  @override
  String get problemRadarWherePreparing => 'Bestellungen: Vorbereitung';

  @override
  String get problemRadarWhereInTransit => 'Lieferung: unterwegs';

  @override
  String get problemRadarWhereCashCollection => 'Lieferung: Bargeldabholung';

  @override
  String get problemRadarWhereTopupReview => 'Wallet: Top-up-Review';

  @override
  String get problemRadarWhereDriverDelay => 'Lieferung: Fahrerverspätung';

  @override
  String get problemRadarWherePush => 'Benachrichtigungen: Push';

  @override
  String get problemRadarWherePayment => 'Checkout: Zahlung';

  @override
  String get problemRadarWhereVerifyOtp => 'Login: Code-Check';

  @override
  String get problemRadarWhereOtpSent => 'Login: gesendeter Code';

  @override
  String get problemRadarNoRows => 'Nichts für dieses Signal zu zeigen.';

  @override
  String problemRadarRef(String ref) {
    return '#$ref';
  }

  @override
  String get problemRadarRules => 'Regeln und Schwellenwerte';

  @override
  String get problemRadarThresholdAmber => 'Bernstein von';

  @override
  String get problemRadarThresholdRed => 'Rot von';

  @override
  String get problemRadarRuleEnabled => 'Zeigen Sie dieses Signal';

  @override
  String get problemRadarClassLabel => 'Klasse';

  @override
  String get problemRadarActionEn => 'Suggested Action (Englisch)';

  @override
  String get problemRadarActionAr => 'Suggested Action (Arabisch)';

  @override
  String get problemRadarSaved => 'Gerettet';

  @override
  String get problemRadarInvalidThreshold =>
      'Rot muss mindestens der Bernsteinwert sein.';

  @override
  String get problemRadarSignalOrderPendingUnconfirmed =>
      'Bestellungen warten auf den Händler';

  @override
  String get problemRadarSignalOrderReadyNoDriver =>
      'Bereite Bestellungen ohne Fahrer';

  @override
  String get problemRadarSignalOrderDispatchFailed => 'Dispatch fehlgeschlagen';

  @override
  String get problemRadarSignalOrderPrepLate => 'Späte Vorbereitung';

  @override
  String get problemRadarSignalOrderDeliveryLate => 'Verspätete Lieferungen';

  @override
  String get problemRadarSignalMerchantUnanswered => 'Händler antworten nicht';

  @override
  String get problemRadarSignalCashNotCollected =>
      'Nicht eingezahlte Barmittel';

  @override
  String get problemRadarSignalTopupPendingLong =>
      'Top-ups warten auf Überprüfung';

  @override
  String get problemRadarSignalDriverDelays =>
      'Verspätungsmeldungen des Fahrers';

  @override
  String get problemRadarSignalPushFailed => 'Fehlgeschlagene Meldungen';

  @override
  String get problemRadarSignalPaymentFailed => 'Fehlgeschlagene Zahlungen';

  @override
  String get problemRadarSignalOtpLockouts => 'Telefone aus OTP ausgesperrt';

  @override
  String get problemRadarSignalOtpExpiredUnverified =>
      'Codes abgelaufen ungenutzt';

  @override
  String get orderAgain => 'erneut bestellen';

  @override
  String get orderAgainClosed =>
      'Dieser Laden ist jetzt geschlossen. Versuchen Sie es noch einmal, wenn es sich öffnet.';

  @override
  String get orderAgainNoneAvailable =>
      'Diese Artikel sind derzeit nicht verfügbar.';

  @override
  String orderAgainSomeUnavailable(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count Artikel wurden ausgelassen: Sie sind nicht verfügbar oder brauchen eine Auswahl auf ihrer eigenen Seite.',
      one:
          '$count Artikel wurde ausgelassen: Er ist nicht verfügbar oder braucht eine Auswahl auf seiner eigenen Seite.',
    );
    return '$_temp0';
  }

  @override
  String get directTitle => 'Direkte Übertragung';

  @override
  String get directMethods => 'Zahlungsmethoden für Kunden';

  @override
  String get directEnable => 'Direkte Überweisungen akzeptieren';

  @override
  String get directExplain =>
      'Kunden bezahlen Ihren Shop direkt. Sie schulden der Plattform die volle Liefergebühr, die monatlich nach der Bestätigung des Eigentümers bezahlt wird. Dies sind keine Balance-Top-up-Details.';

  @override
  String get directAdd => 'Zahlungsmethode hinzufügen';

  @override
  String get directPayee => 'Empfängernummer oder InstaPay-Adresse';

  @override
  String get directLabel => 'Etikett (fakultativ)';

  @override
  String get directWallet => 'Mobile Wallet';

  @override
  String get directInsta => 'InstaPay';

  @override
  String get directEmpty => 'Noch keine Zahlungsmethoden';

  @override
  String get directEmptyHelp =>
      'Fügen Sie bis zu 3 Methoden hinzu und aktivieren Sie dann direkte Überweisungen, wenn die Plattform sie verfügbar macht.';

  @override
  String get directError =>
      'Diese Aktion konnte nicht abgeschlossen werden. Erfrischen und versuchen Sie es erneut.';

  @override
  String get directNotLive =>
      'Direkte Überweisungen sind noch nicht verfügbar. Ihre Zahlungsmethoden werden gespeichert.';

  @override
  String get directNeedMethod => 'Fügen Sie zuerst eine Zahlungsmethode hinzu.';

  @override
  String get directInvalid =>
      'Überprüfen Sie die Details. Verwenden Sie 3–80 lateinische Buchstaben, Zahlen, Leerzeichen oder @ . _ + - für die empfangende Adresse.';

  @override
  String get directLimit => 'Sie können bis zu 3 Zahlungsmethoden speichern.';

  @override
  String get directRate =>
      'Zu viele Veränderungen. Versuchen Sie es später noch einmal.';

  @override
  String get directDuplicate =>
      'Diese Zahlungsmethode ist bereits gespeichert.';

  @override
  String get directSaved => 'Gerettet';

  @override
  String get directRemove => 'Entfernen Sie die Zahlungsmethode?';

  @override
  String get directRemoveHelp =>
      'Bestehende Bestellungen behalten ihre ursprünglichen Empfangsdaten.';

  @override
  String get directDues => 'Geschuldete Liefergebühren';

  @override
  String get directDuesHelp =>
      'Vollständige Liefergebühren für abgeschlossene Direct-Transfer-Aufträge. Das Markieren einer Zahlung begleicht sie erst, wenn der Eigentümer dies bestätigt. Die letzten 200 Einträge.';

  @override
  String get directDuesEmpty => 'Noch keine Liefergebühren geschuldet';

  @override
  String get directDueOpen => 'fällige Zahlung';

  @override
  String get directDueMarked => 'Warten auf die Bestätigung des Eigentümers';

  @override
  String get directDueSettled => 'Abgerechnet';

  @override
  String get directDueWaived => 'Freistellung';

  @override
  String get directDisputed => 'Eigentümerüberprüfung';

  @override
  String get directDueDate => 'Fälligkeitsdatum';

  @override
  String get directMarkDue => 'Ich habe die Plattform bezahlt';

  @override
  String get directMarkDueConfirm =>
      'Bestätigen Sie erst, nachdem Sie die Plattform bezahlt haben. Der Eigentümer wird die Übertragung überprüfen.';

  @override
  String get directAwaitQuote => 'Warten auf eine Liefergebühr';

  @override
  String get directAwaitDriver => 'Warten auf Annahme durch den Fahrer';

  @override
  String get directAcceptTotal => 'Abnahmegebühr und Gesamtsumme';

  @override
  String get directPay => 'Überführung in den Laden';

  @override
  String get directMarkPaid => 'Ich habe den vollen Betrag überwiesen';

  @override
  String get directMarkPaidHelp =>
      'Bestätigen Sie erst, nachdem die Überweisung in Ihrer Zahlungs-App erfolgreich ist. Dies macht keinen Transfer für Sie.';

  @override
  String get directPaidMarked =>
      'Überführung gemeldet. Warten auf den Laden, um den Empfang zu bestätigen.';

  @override
  String get directConfirmed => 'Der Laden bestätigte den Empfang';

  @override
  String get directClosed => 'Geschlossen ohne bestätigte Zahlung';

  @override
  String get directCancelledPaid =>
      'Bestellung annulliert. Wenn Sie einen Betrag überwiesen haben, kontaktieren Sie den Laden für eine direkte Rückerstattung.';

  @override
  String get directFee => 'Liefergebühr';

  @override
  String get directPropose => 'Vorgeschlagene Liefergebühr';

  @override
  String get directReceived => 'Ich habe den vollen Betrag erhalten';

  @override
  String get directNotReceived => 'Nicht erhaltene Zahlung';

  @override
  String get directNotReceivedHelp =>
      'Dies eröffnet einen Streit für den Eigentümer. Es wird keine Strafe verhängt.';

  @override
  String get directQuoteExpiry => 'Angebot läuft ab';

  @override
  String get directConfirmDeadline => 'Frist für die Eingangsbestätigung';

  @override
  String get directExpired =>
      'Das Angebot ist abgelaufen oder hat sich geändert. Erfrischen Sie sich, bevor Sie fortfahren.';

  @override
  String get directDecline => 'Rückgangsangebot';

  @override
  String get directAcceptFee => 'Annahmezustellungsgebühr';

  @override
  String get directInactive => 'Kein Direct Transfer Flow für diesen Auftrag';

  @override
  String get directUnknown =>
      'Zahlungsstatus nicht verfügbar. Erfrischen Sie sich, bevor Sie handeln.';

  @override
  String get directNoOffers => 'Keine Direktüberweisungsaufträge warten';

  @override
  String get directDriverQueue => 'Angebotsangebote für Liefergebühren';

  @override
  String get directReceivedHelp =>
      'Bestätigen Sie erst, nachdem die vollständige Überweisung in Ihrem eigenen Konto erscheint. Ein Kundenbericht ist kein Beleg für den Erhalt.';

  @override
  String get directAcceptHelp =>
      'Dies sperrt die angezeigte Liefergebühr und Total. Transfer erst nach der Annahme.';

  @override
  String get directDriverHelp =>
      'Die Annahme legt diese Liefergebühr fest. Der Händler schuldet der Plattform die volle Liefergebühr für Direktüberweisungsaufträge.';

  @override
  String get directFeeInvalid =>
      'Geben Sie einen nicht negativen Betrag mit bis zu 2 Dezimalstellen ein. Der Server überprüft die Limits des Besitzers.';

  @override
  String get directWaiting => 'Warten auf den nächsten Schritt';

  @override
  String get directCancelled =>
      'Die direkte Überweisung wurde geschlossen, weil die Bestellung storniert wurde.';

  @override
  String get directFeeBounds =>
      'Die Liefergebühr liegt außerhalb der Eigentümergrenzen. Bitten Sie um Unterstützung für die erlaubte Reichweite.';

  @override
  String get directNoDriver =>
      'Ein Fahrer muss zugewiesen werden, bevor eine Gebühr vorgeschlagen wird.';

  @override
  String get directLimitsMissing =>
      'Der Eigentümer hat noch keine Liefergebührenlimits festgelegt.';

  @override
  String directExpiresIn(String time) {
    return 'Läuft ab in $time min';
  }

  @override
  String directDeadlineIn(String time) {
    return 'Quittung innerhalb von $time h bestätigen';
  }

  @override
  String get directTimeExpired => 'Läuft ab. Refresh für den neuesten Status.';

  @override
  String get directDriverOffer => 'Der Laden bietet diese Liefergebühr an';

  @override
  String get directDuesShort => 'Geschuldete Gebühren';

  @override
  String get directCustomerExplain =>
      'Sie bezahlen den Laden direkt nach Annahme der Liefergebühr und insgesamt. Es wird kein Geld automatisch überwiesen.';

  @override
  String get directOffersShort => 'Lieferangebote';

  @override
  String get podTitle => 'Liefernachweis';

  @override
  String get podNoCode => 'Kann ich den Liefercode nicht verwenden?';

  @override
  String get podPhoto => 'Machen Sie ein Lieferfoto';

  @override
  String get podPhotoHint =>
      'Fotografieren Sie das Paket am Lieferort. Vermeiden Sie Gesichter, Ausweise und private Dokumente.';

  @override
  String get podReason => 'Warum wurde kein Code verwendet?';

  @override
  String get podAbsent => 'Kunde abwesend';

  @override
  String get podCodeFailed => 'Code funktioniert nicht';

  @override
  String get podOther => 'Sonstige Gründe';

  @override
  String get podReasonText => 'Kurze Erläuterung';

  @override
  String get podFlag =>
      'Diese Fertigstellung wird zur Überprüfung markiert. Cash Collection bleibt ein separater Schritt.';

  @override
  String get podSubmit => 'Komplett mit Foto';

  @override
  String get podRetryPhoto => 'Foto aufnehmen';

  @override
  String get podReady => 'Foto bereit';

  @override
  String get podError =>
      'Konnte den Liefernachweis nicht speichern. Ihre Lieferung wurde nicht bestätigt. Versuchen Sie es noch einmal.';

  @override
  String get podInvalidPhoto =>
      'Verwenden Sie ein JPEG-, PNG- oder WebP-Bild unter 10 MB.';

  @override
  String get podReasonRequired =>
      'Wählen Sie einen Grund oder schreiben Sie 3–300 Zeichen.';

  @override
  String get podCode => 'Ausgefüllt mit verifiziertem Code';

  @override
  String get podFallback => 'Fotovervollständigung ohne Code. Bedarfsprüfung.';

  @override
  String get podUnknown => 'Keine verifizierten Nachweise';

  @override
  String get podViewPhoto => 'Lieferfoto ansehen';

  @override
  String get podReadError =>
      'Der Liefernachweis ist nicht verfügbar. Wiederholung.';

  @override
  String get podPhotoError =>
      'Das Foto konnte nicht geladen werden. Schließen und wieder öffnen.';

  @override
  String get podCustomerDone => 'Geliefert mit einem Bestätigungsfoto';

  @override
  String get podCameraDenied =>
      'Erlauben Sie den Kamerazugriff in Ihren Geräteeinstellungen und versuchen Sie es dann erneut.';

  @override
  String get podWrongState =>
      'Diese Lieferung ist nicht mehr in Arbeit. Geh zurück und erfrische dich.';

  @override
  String get podNotAssigned =>
      'Diese Lieferung wird Ihnen nicht zugewiesen. Geh zurück und erfrische dich.';

  @override
  String get podDisabledHint =>
      'Machen Sie ein Foto und wählen Sie einen Grund, um die Fertigstellung zu ermöglichen.';

  @override
  String get adminOwnerOnly => 'Nur der Kontoinhaber kann dies vorerst tun.';

  @override
  String get walletTitle => 'Provision';

  @override
  String get walletOwed => 'Du schuldest der Plattform';

  @override
  String get walletAvailable => 'verfügbar';

  @override
  String get walletAvailableUnknown => 'Noch nicht verfügbar';

  @override
  String get walletDues => 'Du schuldest';

  @override
  String walletDuesLine(String amount) {
    return 'Sie schulden $amount';
  }

  @override
  String get walletDuesUnknown => 'Noch nicht endgültig';

  @override
  String get walletCompensations => 'Ausgleichszahlungen';

  @override
  String get walletPrepaidCredit => 'Vorauszahlungsguthaben';

  @override
  String get walletCredit => 'Dein Kredit';

  @override
  String get walletSettled => 'Konto ist klar';

  @override
  String get walletStateGrace =>
      'Bezahlen Sie innerhalb der Gnadenfrist, um weiterhin Bestellungen entgegenzunehmen.';

  @override
  String get walletStateWarning =>
      'Ihr Shop wird bald schließen, es sei denn, Sie steigen auf.';

  @override
  String get walletStateLocked =>
      'Ihr Shop ist für neue Bestellungen geschlossen, bis Sie aufladen. Bereits laufende Bestellungen werden immer noch beendet.';

  @override
  String walletGraceEnds(String date) {
    return 'Bezahlen vor $date';
  }

  @override
  String walletDebtCap(String amount) {
    return 'Schließt automatisch bei $amount geschuldet';
  }

  @override
  String get walletTopupAction => 'Ich schickte ein Top-up';

  @override
  String get walletTopupHelp =>
      'Senden Sie den Betrag an die Plattform und teilen Sie uns dann den Betrag und Ihre Überweisungsreferenz mit. Die Plattform überprüft es und schreibt Ihrem Konto gut.';

  @override
  String get walletTopupHelpNoDestination =>
      'Sie haben bereits ein Top-up verschickt? Sagen Sie uns den Betrag und Ihre Überweisungsreferenz hier. Die Plattform überprüft es und schreibt Ihrem Konto gut. Senden Sie neue Top-ups erst nach den Zahlungsdetails.';

  @override
  String get walletTopupAmount => 'Betrag';

  @override
  String get walletTopupRef => 'Übertragungsnummer';

  @override
  String get walletTopupSent =>
      'Top-up-Anfrage gesendet. Es wird nach der Überprüfung gutgeschrieben.';

  @override
  String get walletTopupPending => 'Warten auf Überprüfung';

  @override
  String get walletTopupApproved => 'Gutgeschrieben';

  @override
  String get walletTopupRejected => 'abgelehnt';

  @override
  String get commissionTopupsTitle => 'Aufstockungen der Provision';

  @override
  String get commissionTopupsEmpty => 'Keine Provisions-Top-ups hier';

  @override
  String get commissionTopupApproveTitle => 'Genehmigung von Top-up';

  @override
  String get commissionTopupRejectTitle => 'Top-up ablehnen';

  @override
  String commissionTopupRequestedLine(Object amount, Object symbol) {
    return 'Gefragt: $amount $symbol';
  }

  @override
  String get commissionTopupCreditedAmount => 'Gutgeschriebener Betrag';

  @override
  String get commissionTopupReason => 'Grund';

  @override
  String get commissionTopupReasonHint =>
      'Erforderlich, wenn weniger gutgeschrieben oder abgelehnt wird';

  @override
  String get commissionTopupReasonRequired =>
      'Fügen Sie einen Grund hinzu, wenn Sie weniger gutschreiben oder ablehnen';

  @override
  String commissionTopupReasonLine(Object reason) {
    return 'Hinweis: $reason';
  }

  @override
  String get commissionTopupReplyAttach =>
      'Anfügen eines Antwort-Screenshots (optional)';

  @override
  String get commissionTopupReplyChange => 'Änderung des Antwort-Screenshots';

  @override
  String commissionTopupCreditedOf(
    Object credited,
    Object requested,
    Object symbol,
  ) {
    return 'Gutgeschrieben $credited von $requested $symbol';
  }

  @override
  String commissionTopupPriorClaims(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Dieselbe Referenz wurde in $count früheren geprüften Anfragen verwendet',
      one:
          'Dieselbe Referenz wurde in $count früheren geprüften Anfrage verwendet',
    );
    return '$_temp0';
  }

  @override
  String get commissionTopupProofView => 'Sichtnachweis';

  @override
  String get commissionTopupProofTitle => 'Nachweis';

  @override
  String get commissionTopupCreditScale =>
      'Verwenden Sie höchstens 2 Dezimalstellen.';

  @override
  String get commissionTopupCreditTooHigh =>
      'Der Kredit kann nicht mehr als den beantragten Betrag betragen.';

  @override
  String get commissionTopupErrInvalidAmount =>
      'Dieser Betrag ist nicht gültig. Überprüfen Sie es und versuchen Sie es erneut.';

  @override
  String get commissionTopupErrReasonRequired =>
      'Fügen Sie zuerst einen Grund hinzu.';

  @override
  String get commissionTopupErrInvalidProof =>
      'Der Antwort Screenshot konnte nicht verifiziert werden. Befestigen Sie es noch einmal.';

  @override
  String get commissionTopupErrForbidden =>
      'Sie können diese Anfrage nicht überprüfen.';

  @override
  String get commissionTopupReplyView => 'Siehe Antwort';

  @override
  String get commissionTopupSaved => 'Review Saved';

  @override
  String get commissionTopupConfirmTitle => 'Bestätigung der Überprüfung';

  @override
  String commissionTopupConfirmShop(Object name) {
    return 'Laden: $name';
  }

  @override
  String commissionTopupConfirmRef(Object reference) {
    return 'Referenz: $reference';
  }

  @override
  String commissionTopupConfirmRequested(Object requested, Object symbol) {
    return 'Gefragt: $requested $symbol';
  }

  @override
  String commissionTopupConfirmCredit(Object credited, Object symbol) {
    return 'Kredit für den Laden: $credited $symbol';
  }

  @override
  String commissionTopupConfirmCreditLower(Object credited, Object symbol) {
    return 'Gutschrift für den Laden: $credited $symbol (weniger als angefordert)';
  }

  @override
  String get commissionTopupConfirmRejectNote => 'Dieses Top-up wird abgelehnt';

  @override
  String get commissionTopupProofFailed =>
      'Ich konnte den Beweis nicht öffnen. Versuchen Sie es noch einmal.';

  @override
  String commissionTopupFailed(Object code) {
    return 'Bewertung fehlgeschlagen ($code)';
  }

  @override
  String get walletTopupsTitle => 'Top-up-Anfragen';

  @override
  String walletTopupCreditedOf(Object credited, Object requested) {
    return 'Gutschrift von $credited des angeforderten $requested';
  }

  @override
  String walletTopupReason(Object reason) {
    return 'Hinweis: $reason';
  }

  @override
  String get walletTopupViewReply => 'Siehe die Antwort';

  @override
  String get walletTopupReplyUnavailable => 'Konnte die Antwort nicht öffnen';

  @override
  String get walletLedgerTitle => 'Kontoverlauf';

  @override
  String get walletLedgerEmpty => 'Noch keine Einträge';

  @override
  String get walletKindTopup => 'Aufstockung';

  @override
  String get walletKindCommission => 'Auftragsvergabe';

  @override
  String get walletKindDelivery => 'Lieferprovision';

  @override
  String get walletKindReversal => 'Rücksendung der Provision';

  @override
  String get walletKindAdjust => 'Anpassung';

  @override
  String get walletLocked =>
      'Ihr Shop ist gesperrt, weil das Provisionskonto überfällig ist.';

  @override
  String get walletDebt =>
      'Löschen Sie Ihr Provisionskonto, bevor Sie dies ändern.';

  @override
  String get handoffConfirm => 'Ich habe die Liefergebühr übergeben';

  @override
  String get handoffConfirmDriver => 'Ich habe die Liefergebühr erhalten';

  @override
  String get handoffConfirmBody =>
      'Bestätigen Sie nur, wenn das Geld den Besitzer gewechselt hat.';

  @override
  String get handoffComplain => 'Melden Sie ein Problem';

  @override
  String get handoffReasonHint => 'Was ist schief gelaufen?';

  @override
  String get handoffDone => 'Gerettet';

  @override
  String get handoffComplaintSent => 'Bericht an die Plattform gesendet.';

  @override
  String get handoffUnderReview =>
      'Versendeter Bericht. Die Plattform überprüft es.';

  @override
  String get handoffWaitingOther =>
      'Sie haben es bestätigt. Warten auf die andere Seite zu bestätigen.';

  @override
  String get handoffAwaitDriver =>
      'Warten auf Sie: Bestätigen Sie, sobald der Händler Ihnen die Liefergebühr gezahlt hat.';

  @override
  String get handoffAwaitMerchant =>
      'Warten auf Sie: Bestätigen Sie, sobald Sie dem Fahrer die Liefergebühr gezahlt haben.';

  @override
  String get handoffLoadFailed =>
      'Konnte keine Liefergebührenbestätigungen laden.';

  @override
  String get handoffErrNotFound =>
      'Diese Zustellungsgebühr wurde nicht gefunden.';

  @override
  String get handoffErrState =>
      'Dieser Versandkostensatz hat sich bereits geändert. Zeigen Sie den neuesten Zustand.';

  @override
  String get handoffReasonShort => 'Mindestens 3 Zeichen.';

  @override
  String handoffShopLabel(String shop) {
    return 'Geschäft: $shop';
  }

  @override
  String get handoffScopeUnknown =>
      'Die Bestätigungen der Liefergebühr werden aktualisiert. Versuchen Sie es gleich noch einmal.';

  @override
  String get walletAmountInvalid =>
      'Geben Sie einen Betrag über Null ein, wie 200 oder 150,50.';

  @override
  String get walletErrPending =>
      'Sie haben bereits mehrere Top-up-Anfragen warten. Warten Sie zuerst auf die Überprüfung.';

  @override
  String get walletErrProof => 'Der beigefügte Nachweis ist nicht gültig.';

  @override
  String get walletErrNoMerchant => 'Kein Shop für dieses Konto gefunden.';

  @override
  String get walletAccountInstapay => 'InstaPay';

  @override
  String get walletAccountVodafone => 'Vodafone Cash';

  @override
  String get walletAccountsUnavailable =>
      'Zahlungsdetails nicht verfügbar. Ziehen Sie zum Erfrischen.';

  @override
  String get walletErrKeyStore =>
      'Konnte diese Anfrage nicht sicher auf diesem Gerät speichern, so dass nichts gesendet wurde. Befreien Sie etwas Speicherplatz und versuchen Sie es erneut.';

  @override
  String get walletPayeeCopy => 'Kopie';

  @override
  String get walletPayeeCopied => 'kopiert';

  @override
  String get walletGraceNeutral =>
      'Bezahlen Sie den Betrag, den Sie schulden, um Ihren Shop offen zu halten.';

  @override
  String get merchantRemoved => 'Händler abgesetzt';

  @override
  String get complaintDelete => 'Löschung der Beschwerde';

  @override
  String get complaintDeleteConfirmTitle => 'Löschen Sie diese Beschwerde?';

  @override
  String get complaintDeleteConfirmBody =>
      'Die Beschwerde und ihre Benachrichtigungen werden für immer entfernt. Ein verknüpfter Chat oder eine verknüpfte Sanktion bleibt bestehen, ist aber nicht mehr damit verknüpft.';

  @override
  String get complaintDeleted => 'Beschwerde gelöscht';

  @override
  String get complaintDeleteFailed =>
      'Die Beschwerde konnte nicht gelöscht werden. Bitte versuchen Sie es noch einmal.';

  @override
  String get complaintStatusSaved => 'Status aktualisiert';

  @override
  String get complaintNoteAdded => 'Anmerkung hinzugefügt';

  @override
  String get complaintDeleteNoPermission =>
      'Sie haben keine Erlaubnis, diese Beschwerde zu löschen.';

  @override
  String get complaintDecisionLabel => 'Entscheidung für den Kunden';

  @override
  String get complaintDecisionHint =>
      'Der Kunde sieht diesen Text. Interne Admin-Notizen bleiben privat.';

  @override
  String get complaintResolutionNote => 'Lösung';

  @override
  String get complaintUnderReview => 'Zur Überprüfung';

  @override
  String get myRolesTitle => 'Ihre Konten';

  @override
  String get myRolesExplain =>
      'Sie können Delwaqty in mehr als einer Weise mit dem gleichen Login verwenden. Um zu wechseln, öffnen Sie die andere Delwaqty-App und melden Sie sich mit demselben Konto an.';

  @override
  String get myRolesSignInWith => 'Melden Sie sich an mit:';

  @override
  String get myRolesMainAccount => 'Dies ist Ihr Hauptkonto';

  @override
  String myRolesOpenApp(String app) {
    return 'Öffnen Sie die $app App';
  }

  @override
  String get myRolesAppCustomer => 'Delwaqty';

  @override
  String get myRolesAppDriver => 'Delwaqty Lieferung';

  @override
  String get myRolesAppProvider => 'Delwaqty-Händler';

  @override
  String myRolesOpenAppStore(String app) {
    return 'Öffnen Sie die $app App. Ihr Store Dashboard ist da.';
  }

  @override
  String get permMemberView => 'Siehe Mitglieder';

  @override
  String get permMemberViewTimeline =>
      'Sehen Sie die Geschichte eines Mitglieds';

  @override
  String get permMemberViewComplaints =>
      'Siehe die Beschwerden eines Mitglieds';

  @override
  String get permMemberViewDocuments => 'Siehe die Dokumente eines Mitglieds';

  @override
  String get permMemberViewLocation => 'Sehen Sie den Standort eines Mitglieds';

  @override
  String get permMemberViewChatHistory => 'Lesen Sie die Chats eines Mitglieds';

  @override
  String get permMemberWarn => 'Mitglieder warnen';

  @override
  String get permMemberRestrict => 'Mitglieder mit beschränkter Haftung';

  @override
  String get permMemberSuspend => 'Aussetzen von Mitgliedern';

  @override
  String get permMemberModerate => 'Anträge von Prüfmitgliedern';

  @override
  String get permMemberBan => 'Verbotsmitglieder';

  @override
  String get permMemberDelete => 'Streichung von Mitgliedern';

  @override
  String get permOrderView => 'Siehe Anweisungen';

  @override
  String get permOrderManage => 'Verwalten von Aufträgen';

  @override
  String get permOrderDispatch => 'Senden Sie Bestellungen an Fahrer';

  @override
  String get permOrderCancel => 'Stornierung von Aufträgen';

  @override
  String get permMerchantView => 'Siehe Händler';

  @override
  String get permMerchantEdit => 'Bearbeiten von Händlern';

  @override
  String get permMerchantApprove => 'Zugelassene Händler';

  @override
  String get permMerchantSuspend => 'Händler aussetzen';

  @override
  String get permPharmacyLicenseApprove => 'Apothekenlizenzen genehmigen';

  @override
  String get permDriverView => 'Sehen Sie die Fahrer';

  @override
  String get permDriverApprove => 'Zulassung von Fahrern';

  @override
  String get permDriverVerify => 'Prüfen Sie die Fahrer';

  @override
  String get permDriverSuspend => 'Fahrer aussetzen';

  @override
  String get permOfferCreate => 'Erstellen von Angeboten';

  @override
  String get permOfferReview => 'Überprüfungsangebote';

  @override
  String get permOfferApprove => 'Genehmigen von Angeboten';

  @override
  String get permOfferPublish => 'Veröffentlichung von Angeboten';

  @override
  String get permFinancialView => 'Sehen Sie die Geld-Bildschirme';

  @override
  String get permFinancialSettlementApprove => 'Abrechnungen genehmigen';

  @override
  String get permFinancialTopupApprove => 'Genehmigung von Top-ups';

  @override
  String get permFinancialWalletManage => 'Verwalten von Wallets';

  @override
  String get permFinancialCollect => 'Sammeln Sie Bargeld';

  @override
  String get permPlatformRevenue => 'Siehe Plattformeinnahmen';

  @override
  String get permEscalationView => 'Siehe eskalierte Fälle';

  @override
  String get permEscalationResolve => 'Lösen Sie eskalierte Fälle';

  @override
  String get permEmergencyView => 'Notfälle sehen';

  @override
  String get permEmergencyAudio => 'Hören Sie Notfall-Audio';

  @override
  String get permAdminCreate => 'Erstellen Sie Admins';

  @override
  String get permAdminAssign => 'Zuweisen von Admins';

  @override
  String get permAdminRoleAssign => 'Ändern der Admin Rollen';

  @override
  String get permAdminRegionAssign => 'Admin-Bereiche festlegen';

  @override
  String get permAdminSupervisorAssign =>
      'Stellen Sie fest, an wen ein Admin berichtet';

  @override
  String get permAdminSuspend => 'Admins aussetzen';

  @override
  String get permAnalyticsView => 'Siehe Berichte';

  @override
  String get permAuditLogView => 'Siehe das Aktivitätsprotokoll';

  @override
  String get permSettingsView => 'Siehe Einstellungen';

  @override
  String get permSettingsEdit => 'Einstellungen ändern';

  @override
  String get permVerificationGrant => 'Geben Sie das verifizierte Abzeichen';

  @override
  String get permGroupMembers => 'Mitglieder';

  @override
  String get permGroupOrders => 'Bestellungen';

  @override
  String get permGroupMerchants => 'Händler';

  @override
  String get permGroupDrivers => 'Kuriere';

  @override
  String get permGroupOffers => 'Angebote';

  @override
  String get permGroupFinance => 'Geld';

  @override
  String get permGroupSupport => 'Unterstützung und Notfälle';

  @override
  String get permGroupAdmins => 'Administratoren';

  @override
  String get permGroupPlatform => 'Berichte und Einstellungen';

  @override
  String permGroupCount(int granted, int total) {
    return '$granted von $total auf';
  }

  @override
  String get permOwnerOnlyHint =>
      'Einige Berechtigungen (Geld, Sperren, Löschen, Admin-Verwaltung und andere) können nur vom Kontoinhaber geändert werden.';

  @override
  String get permNeedAreaFirst =>
      'Wählen Sie zuerst den Bereich dieses Admins und versuchen Sie es dann erneut.';

  @override
  String get permNothingToRevoke =>
      'Sie können diese Berechtigung nicht entfernen. Der Besitzer legt es fest, oder es ist außerhalb Ihrer Region.';

  @override
  String get permNotHeld =>
      'Sie können nur Berechtigungen geben, die Sie selbst haben.';

  @override
  String get permAreaOutOfScope =>
      'Dieser Bereich liegt außerhalb Ihres Bereichs.';

  @override
  String get permNotYourAdmin => 'Dieser admin ist nicht unter dir.';

  @override
  String permPartialFail(int count, String names) {
    return 'Die Rolle wurde gespeichert, aber $count-Berechtigungsänderungen gingen nicht durch: $names.';
  }

  @override
  String permGroupCountLocked(int granted, int total, int locked) {
    return '$granted von $total auf · $locked Besitzer nur';
  }

  @override
  String get permStateOn => 'Ein';

  @override
  String get permStateOff => 'Aus';

  @override
  String get permStateOwnerOnly => 'Nur Eigentümer';

  @override
  String get permLockedReason =>
      'Nur der Kontoinhaber kann diese Berechtigung ändern.';

  @override
  String get permSearchEmpty => 'Keine Erlaubnis passt zu Ihrer Suche.';

  @override
  String get permConfirmTitle => 'Geben Sie diese Erlaubnis?';

  @override
  String permConfirmBody(String name) {
    return '\"$name\" bietet Zugang zu Geld oder zur Verwaltung anderer Administratoren. Sind Sie sicher?';
  }

  @override
  String get permConfirmYes => 'Ja, geben Sie es';

  @override
  String permGroupAllLocked(int locked) {
    return '$locked nur Besitzer';
  }

  @override
  String get permDifferentScope =>
      'Diese Berechtigung existiert bereits für diesen Administrator in einem anderen Bereich. Entfernen Sie es zuerst dort.';

  @override
  String get permStateOnOwnerOnly => 'Ein · nur Eigentümer';

  @override
  String get idVerificationTitle => 'ID-Prüfung';

  @override
  String get idVerificationNone => 'Nicht vorgelegt';

  @override
  String get idVerificationNoneSubtitle =>
      'Machen Sie ein Foto von Ihrem Ausweis und senden Sie es';

  @override
  String get idVerificationPending => 'Zur Überprüfung';

  @override
  String get idVerificationPendingSubtitle => 'Wir prüfen Ihre Anfrage';

  @override
  String get idVerificationVerified => 'Geprüft';

  @override
  String get idVerificationVerifiedSubtitle => 'Ihr Konto ist verifiziert';

  @override
  String get idVerificationRejected => 'abgelehnt';

  @override
  String idVerificationRejectedReason(String reason) {
    return 'Verworfen: $reason';
  }

  @override
  String get idVerificationSheetIntro =>
      'Machen Sie ein Foto von Ihrem nationalen Ausweis und Ihr Konto wird verifiziert';

  @override
  String get idVerificationPickPhoto => 'Fotografieren Sie den ID';

  @override
  String get idVerificationRetakePhoto => 'Nimm das Foto wieder auf';

  @override
  String get idVerificationPrivacy => 'Nur das Admin-Team kann das Foto sehen';

  @override
  String get idVerificationSubmit => 'Send Request';

  @override
  String get idVerificationSuccessTitle => 'Erhaltener Antrag';

  @override
  String get idVerificationSuccessBody =>
      'Wir werden das Foto überprüfen und kommen bald zu Ihnen zurück';

  @override
  String get idVerificationAlreadyPending =>
      'Sie haben bereits eine Anfrage in Prüfung';

  @override
  String get idVerificationAlreadyVerified =>
      'Ihr Konto ist bereits verifiziert';

  @override
  String get idVerificationSubmitFailed =>
      'Die Anfrage ging nicht durch. Versuchen Sie es noch einmal';

  @override
  String get idVerificationUnsupportedType =>
      'Dieser Dateityp wird nicht unterstützt. Wählen Sie ein Foto';

  @override
  String get idVerificationTooLarge =>
      'Die Datei ist zu groß. Es muss 10 MB oder weniger';

  @override
  String get workRequestsTabApplications => 'Anträge';

  @override
  String get workRequestsTabIdVerifications => 'ID-Prüfung';

  @override
  String get idVerificationsEmpty => 'Keine Verifizierungsanfragen hier';

  @override
  String get idVerificationRejectReasonHint =>
      'Schreiben Sie den Ablehnungsgrund hier';

  @override
  String get idVerificationReasonShownToCustomer =>
      'Der Kunde wird diesen Grund sehen';

  @override
  String get driverNotOperational =>
      'Ihr Konto kann derzeit keine Lieferungen tätigen. Kontakt-Support.';

  @override
  String get rolesMatrixTitle => 'Rollen und Berechtigungen';

  @override
  String get rolesMatrixIntro =>
      'Der Besitzer hält jede Erlaubnis. Andere admins halten den standard für ihre eigene ebene innerhalb ihrer eigenen region und branche, plus was auch immer der eigentümer oder sein vorgesetzter gewährt. Die Standardwerte unterscheiden sich je nach Ebene: Ein Dorfadministrator erhält Befehle in seinem Dorf, ein Zentrum oder ein Gouvernement verwaltet den Betriebssatz, so dass die Standardspalte diejenige für Ihre eigene Ebene ist. Eine Eigentümerverweigerung entfernt eine Berechtigung, auch wenn der Standard sie geben würde, und eine Gewährung löscht keine Verweigerung. Der server erzwingt all dies; diese seite zeigt es nur.';

  @override
  String get rolesMatrixColPermission => 'Berechtigung';

  @override
  String get rolesMatrixColOwner => 'Eigentümer';

  @override
  String get rolesMatrixColAdmin => 'Default für dein Level';

  @override
  String get rolesMatrixColGrant => 'Wer kann es gewähren';

  @override
  String get rolesMatrixColYouHold => 'Sie halten';

  @override
  String get rolesMatrixYouHoldYes => 'Ja';

  @override
  String get rolesMatrixYouHoldNo => 'Nein';

  @override
  String get rolesMatrixYouHoldFailed =>
      'Ihre eigenen Berechtigungen konnten nicht gelesen werden, so dass die Spalte, die zeigt, was Sie halten, versteckt ist.';

  @override
  String get permissionReachMemberChanged =>
      'Das mitglied änderte sich, während dies offen war, also wurde nichts geändert. Öffnen Sie es erneut für das Mitglied, das Sie gemeint haben.';

  @override
  String get permissionReachReplaceEverywhere =>
      'Diese Erlaubnis gilt derzeit überall. Das Hinzufügen einer Region ersetzt dies: Der Admin behält sie nur in dieser Region, nicht überall.';

  @override
  String get permissionReachReplaceFailedRestored =>
      'Der Regionszuschuss scheiterte, so dass der Überallzuschuss zurückgestellt wurde. Nichts hat sich geändert.';

  @override
  String get permissionReachReplaceFailedLost =>
      'Der Regionszuschuss scheiterte und der Überallzuschuss konnte nicht zurückgestellt werden. Dieser admin hat die erlaubnis verloren; geben sie es wieder.';

  @override
  String get permissionReachChanged =>
      'Diese Zuschüsse änderten sich, während Sie bestätigten, so dass nichts entfernt wurde. Überprüfen Sie die Liste und bestätigen Sie erneut.';

  @override
  String get rolesMatrixYes => 'Ja';

  @override
  String get rolesMatrixIfGranted => 'Nur wenn gewährt';

  @override
  String get rolesMatrixOwnerOnly => 'Nur Eigentümer';

  @override
  String get rolesMatrixOwnerOrSupervisor => 'Eigentümer oder Vorgesetzter';

  @override
  String get rolesMatrixLoadFailed =>
      'Die Berechtigungstabelle konnte nicht geladen werden. Versuchen Sie es noch einmal.';

  @override
  String get extraRolesTitle => 'Extra-App-Rollen';

  @override
  String get extraRoleMerchant => 'Händler';

  @override
  String get extraRoleDriver => 'Kurier';

  @override
  String get extraRoleDelivery => 'Lieferkapitän';

  @override
  String get extraRoleProvider => 'Händler (Dienstleistungen)';

  @override
  String get extraRoleRemoveTitle => 'Entfernen Sie diese Rolle?';

  @override
  String get extraRoleRemoveBody =>
      'Das mitglied kann nicht mehr zu dieser app wechseln.';

  @override
  String get extraRoleAdded => 'Rolle hinzugefügt';

  @override
  String get extraRoleRemoved => 'Rolle entfernt';

  @override
  String get extraRoleRemoveConfirm => 'Entfernt';

  @override
  String get permAdminCreateNotGranted =>
      'Sie benötigen den Besitzer, um Ihnen die Erlaubnis zu geben, zuerst Administratoren zu erstellen.';

  @override
  String get capEditorOpen => 'Rollen und Fähigkeiten';

  @override
  String get capEditorTitle => 'Rollen und Fähigkeiten';

  @override
  String get capEditorRolesTitle => 'Rollen';

  @override
  String get capEditorCapsTitle => 'Kapazitäten';

  @override
  String get capEditorDefaultNote =>
      'Funktionen, die standardmäßig mit der admin-rolle geliefert werden, werden als ein angezeigt und können hier nicht ausgeschaltet werden.';

  @override
  String get capEditorNotAdmin =>
      'Dieses Mitglied ist noch kein Admin. Machen Sie sie zuerst zu einem Admin und gewähren Sie dann Fähigkeiten.';

  @override
  String get capEditorNoAccess =>
      'Sie können die fähigkeiten dieses mitglieds nicht sehen.';

  @override
  String get capEditorLoadFailedTitle => 'Konnte nicht laden Fähigkeiten';

  @override
  String get capEditorLoadFailedBody =>
      'Überprüfen Sie Ihre Verbindung und versuchen Sie es erneut.';

  @override
  String capEditorScopeArea(String area) {
    return 'Änderungen gelten für: $area';
  }

  @override
  String get capEditorScopeAll => 'Änderungen gelten überall';

  @override
  String capEditorSave(int count) {
    return 'Änderungen speichern ($count)';
  }

  @override
  String get capEditorSaveNone => 'Keine Änderungen';

  @override
  String get capEditorDiscard => 'Rückwurf';

  @override
  String get capEditorSaved => 'Aktualisierung der Kapazitäten';

  @override
  String capEditorPartial(int failed, int total) {
    return '$failed von $total Änderungen wurden abgelehnt. Der Rest wurde gerettet.';
  }

  @override
  String capEditorPending(int count) {
    return '$count nicht gespeichert';
  }

  @override
  String get capEditorLeaveTitle => 'Gehen Sie ohne zu sparen?';

  @override
  String get capEditorLeaveBody =>
      'Deine unerretteten Veränderungen werden verloren gehen.';

  @override
  String get capEditorLeaveYes => 'Urlaub';

  @override
  String get capEditorStateDefault => 'Standardmäßig eingeschaltet';

  @override
  String get storeShareTitle => 'Teilen Sie den Shop';

  @override
  String get storeShareScan =>
      'Scannen Sie den Code, um den Shop in Delwaqty zu öffnen';

  @override
  String get storeShareCopyLink => 'Kopierlink';

  @override
  String get storeShareCopied => 'Link kopiert';

  @override
  String get acceptDeliveries => 'Annahmelieferungen';

  @override
  String get acceptingDeliveries => 'Sie akzeptieren neue Lieferungen';

  @override
  String get notAcceptingDeliveries =>
      'Sie akzeptieren keine neuen Lieferungen';

  @override
  String get driverApplicationTitle => 'Anwendung des Triebfahrzeugführers';

  @override
  String get plateOnRegistration => 'Kennzeichen auf der Eintragung';

  @override
  String get plateOnProfile => 'Platte auf dem Profil';

  @override
  String get plateMismatch =>
      'Die Platte auf dem Profil stimmt nicht mit dem Registrierungsfoto überein';

  @override
  String get duplicateIdentityBanner => 'Möglicher Doppelkapitän';

  @override
  String get duplicatePhoneMatches =>
      'Ein anderer Kurier hat die gleiche Telefonnummer';

  @override
  String get duplicateNationalIdMatches =>
      'Ein anderer Kurier hat die gleiche nationale ID';

  @override
  String get identityReviewTitle => 'Überprüfungsidentität';

  @override
  String get nationalIdHint => '14 Ziffern, getippt vom Foto';

  @override
  String get nationalIdInvalid => 'Die nationale ID muss 14 Ziffern haben';

  @override
  String get nationalIdRequired =>
      'Vor der Genehmigung ist die nationale ID-Nummer einzutragen';

  @override
  String get identityDocumentMissing => 'Kein Ausweisdokument in der Akte';

  @override
  String get duplicateNationalId =>
      'Dieser nationale Ausweis gehört bereits einem anderen Kurier';

  @override
  String get duplicateIdentity =>
      'Ein anderer Kurier hat bereits dieses Telefon oder diese nationale ID';

  @override
  String get identityOnFile => 'Ausweisdokument';

  @override
  String get identityGraceUntil => 'Identitätsgnade bis';

  @override
  String get identitySuspended =>
      'Neue Angebote werden gestoppt, bis die Identität genehmigt ist';

  @override
  String get backgroundCheckTitle => 'Hintergrundprüfung';

  @override
  String get backgroundCheckNotChecked => 'Nicht geprüft';

  @override
  String get backgroundCheckInProgress => 'Im Gange';

  @override
  String get backgroundCheckClean => 'Geprüft - klar';

  @override
  String get backgroundCheckNotClean => 'Geprüft - nicht klar';

  @override
  String get backgroundCheckRecord => 'Hintergrundprüfung der Aufzeichnungen';

  @override
  String get backgroundCheckStatus => 'Ergebnis';

  @override
  String get backgroundCheckNote => 'Anmerkung:';

  @override
  String get backgroundNoteMissing =>
      'Eine Notiz ist für eine Hintergrundprüfung erforderlich';

  @override
  String get rejectReasonMissing => 'Ein Grund ist erforderlich, um abzulehnen';

  @override
  String get insuranceExpires => 'Läuft ab';

  @override
  String get insuranceExpired => 'Versicherung abgelaufen';

  @override
  String get readyToApproveHint =>
      'Dem Antrag fehlen die erforderlichen Dokumente';

  @override
  String get activeVehicleRequired => 'Ein aktives Fahrzeug ist erforderlich';

  @override
  String get driverNotFound => 'Kurier nicht gefunden';

  @override
  String get noPermission => 'Sie haben dafür keine Erlaubnis';

  @override
  String get backgroundStatusInvalid =>
      'Wählen Sie ein gültiges Hintergrundprüfergebnis aus';

  @override
  String get notRecorded => 'Nicht erfasst';

  @override
  String get rereviewRequired => 'Notwendigkeit einer erneuten Überprüfung';

  @override
  String get expiryRequired =>
      'Legen Sie das Ablaufdatum des Dokuments vor der Genehmigung fest';

  @override
  String get plateShared =>
      'Diese Platte befindet sich auch auf einem anderen Kapitänsfahrzeug';

  @override
  String get documentExpiryMissing => 'Keine Verfallsfrist';

  @override
  String get offersOnHold =>
      'Fügen Sie eine Telefonnummer hinzu oder erneuern Sie Ihr Dokument, um die Angebote wieder einzuschalten';

  @override
  String get addPhoneNumber => 'Telefonnummer hinzufügen';

  @override
  String get renewDocument => 'Erneuertes Dokument';

  @override
  String get setExpiryDate => 'Setzverfall';

  @override
  String get missingDocuments => 'Fehlende Unterlagen';

  @override
  String homeMoreCategories(int count) {
    return '+$count';
  }

  @override
  String get customerRefusedAction => 'Der Kunde lehnte die Lieferung ab';

  @override
  String get customerRefusedTitle => 'Der Kunde lehnte die Lieferung ab';

  @override
  String get customerRefusedBody =>
      'Der Kunde wird die Bestellung nicht annehmen. Die Liefergebühr bleibt bei ihnen, der Rest wird zurückerstattet und die Plattform zahlt Ihnen die Liefergebühr.';

  @override
  String get customerRefusedNoteHint =>
      'Hinweis (optional, bis zu 300 Zeichen)';

  @override
  String get customerRefusedRecorded =>
      'Aufgezeichnet. Die Liefergebühr wird für Sie gezählt und die Plattform zahlt sie.';

  @override
  String get customerRefusedAlready =>
      'Diese Weigerung wurde bereits gemeldet. Es wurde nichts anderes getan.';

  @override
  String get customerRefusedFeeHeld =>
      'Gemeldet. Ihre Liefergebühr wird bis zu einer Entscheidung erhoben, so dass sie noch nicht für Sie gezählt wird.';

  @override
  String get customerRefusedDeliveryProven =>
      'Der Kunde hat den Liefercode gescannt, sodass die Bestellung als geliefert gilt. Eine Ablehnung kann nicht gemeldet werden.';

  @override
  String get customerRefusedFailed =>
      'Konnte die Ablehnung nicht aufzeichnen. Versuchen Sie es noch einmal.';

  @override
  String get insInsuranceIsStoppedRightNow =>
      'Die Versicherung wird jetzt gestoppt.';

  @override
  String get insTheAmountIsNotValid => 'Der Betrag ist nicht gültig.';

  @override
  String get insAddTheTransferScreenshotFirst =>
      'Fügen Sie zuerst den Transfer-Screenshot hinzu.';

  @override
  String get insTheTransferImageWasNot =>
      'Das Transferbild wurde nicht akzeptiert. Laden Sie es noch einmal hoch.';

  @override
  String get insTheAmountIsBelowThe =>
      'Der Betrag liegt unter der Mindestversicherung.';

  @override
  String get insYouHaveTooManyTop =>
      'Sie haben zu viele Top-up-Anfragen, die noch überprüft werden. Warten Sie, bis Sie fertig sind.';

  @override
  String get insThereIsNoFreeBalance =>
      'Es gibt kein freies Gleichgewicht zu begleichen.';

  @override
  String get insYouAlreadyHaveASettlement =>
      'Sie haben bereits einen Abrechnungsantrag in Prüfung.';

  @override
  String get insEnterTheAccountNumberThe =>
      'Geben Sie die Kontonummer ein, auf die das Geld gehen soll.';

  @override
  String get insTheTimeYouPickedHas =>
      'Die Zeit, die Sie gewählt haben, ist bereits vergangen.';

  @override
  String get insTheHalfHourForEditing =>
      'Die halbe Stunde für die Bearbeitung ist vorbei.';

  @override
  String get insThisOrderHasNoCaptain =>
      'Dieser Befehl hat noch keinen Kurier.';

  @override
  String get insThisOrderIsInsideA =>
      'Diese Reihenfolge befindet sich in einem Batch. Akzeptieren Sie es vom Batch-Bildschirm.';

  @override
  String get insNotAMerchant => 'Dieses Konto ist kein Händler.';

  @override
  String get insNotACaptain => 'Dieser Account ist kein Captain.';

  @override
  String get insTheOrderChangedRefreshThe =>
      'Die Reihenfolge änderte sich. Erfrischen Sie den Bildschirm.';

  @override
  String get insSomethingWentWrongTryAgain =>
      'Irgendetwas ging schief. Versuchen Sie es noch einmal.';

  @override
  String get insCaptain => 'Kurier';

  @override
  String get insMerchant => 'Händler';

  @override
  String get insCancel => 'Stornierung';

  @override
  String get insConfirm => 'Bestätigung';

  @override
  String get insInsuranceManagement => 'Versicherungsmanagement';

  @override
  String get insTryAgain => 'Versuchen Sie es noch einmal';

  @override
  String get insInsuranceIsOn => 'Die Versicherung ist auf';

  @override
  String get insStoppedBalancesStillOut =>
      'Die Versicherung wird gestoppt (Gleichgewichte können immer noch durch Abrechnung zurückgezogen werden)';

  @override
  String insCaptainsMoneyEgpMerchantsMoney(String p1, String p2) {
    return 'Kapitänsgeld: $p1 EGP · Händlergeld: $p2 EGP';
  }

  @override
  String get insTopUpRequests => 'Top-up-Anfragen';

  @override
  String get insOnlyTheOwnerCanApprove =>
      'Nur der Eigentümer kann Top-ups genehmigen.';

  @override
  String insPartyLine(String p1, String p2, String p3) {
    return '$p1: $p2 · $p3 EGP';
  }

  @override
  String insReferenceNumber(String p1) {
    return 'Bezugsnummer: $p1';
  }

  @override
  String get insTopUpApproved => 'Top-up genehmigt.';

  @override
  String get insRejectTopUp => 'Top-up ablehnen';

  @override
  String get insReason => 'Grund';

  @override
  String get insTopUpRejected => 'Top-up abgelehnt.';

  @override
  String get insSettlementRequests => 'Abrechnungsanträge';

  @override
  String insAccountRequestedTime(String p1, String p2) {
    return 'Konto: $p1\nAngeforderte Zeit: $p2';
  }

  @override
  String get insApproveSettlement => 'Abrechnung genehmigen';

  @override
  String get insTransferTimeForExampleToday =>
      'Transferzeit (zum Beispiel: heute nach dem Nachmittagsgebet)';

  @override
  String get insSettlementApproved => 'Abrechnung genehmigt.';

  @override
  String get insPostponeSettlement => 'Abrechnung verschieben';

  @override
  String get insReasonForPostponing => 'Grund für den Aufschub';

  @override
  String get insSettlementPostponed => 'Abrechnung verschoben.';

  @override
  String get insTransfersWaiting => 'Transfers warten';

  @override
  String insAccountPromisedTime(String p1, String p2) {
    return 'Konto: $p1\nGelobte Zeit: $p2';
  }

  @override
  String get insTransferRecorded => 'Überführung aufgezeichnet.';

  @override
  String get insRejectTransfer => 'Verweigerung der Übertragung';

  @override
  String get insTransferRejected => 'Übertragung abgelehnt.';

  @override
  String get insOrdersWithoutFullCover14 =>
      'Bestellungen ohne volle Deckung (14 Tage)';

  @override
  String insOrdersShortByEgp(String p1, String p2) {
    return '$p1 Bestellungen · kurz von $p2 EGP';
  }

  @override
  String get insCaptainInsurance => 'Kapitänsversicherung';

  @override
  String get insShopInsurance => 'Ladenversicherung';

  @override
  String get insInsurance => 'Versicherungen';

  @override
  String insBalanceEgp(String p1) {
    return 'Saldo $p1 EGP';
  }

  @override
  String insStoppedYourBalanceIsEgp(String p1) {
    return 'Angehalten. Ihr Guthaben ist $p1 EGP und Sie können es abheben';
  }

  @override
  String insMoneyEgp(String p1) {
    return '$p1 EGP';
  }

  @override
  String get insTopUp => 'Aufstockung';

  @override
  String get insWithdrawal => 'Rücknahme';

  @override
  String get insHeldForAnOrder => 'Zurückgehalten für einen Auftrag';

  @override
  String get insHoldReleased => 'Freigegebener Zeitraum';

  @override
  String get insGuaranteePaidToTheMerchant => 'Garantie an den Händler';

  @override
  String get insRefundToACustomer => 'Rückerstattung an einen Kunden';

  @override
  String get insSettlement => 'Abrechnung';

  @override
  String get insUnderReview => 'Zur Überprüfung';

  @override
  String get insApproved => 'Zugelassen';

  @override
  String get insRejected => 'abgelehnt';

  @override
  String get insTransferred => 'Übertragen';

  @override
  String get insPostponed => 'Vertagt';

  @override
  String get insEnterAValidAmount => 'Geben Sie einen gültigen Betrag ein.';

  @override
  String get insAttachTheTransferImageFirst =>
      'Befestigen Sie zuerst das Transferbild.';

  @override
  String get insTheTopUpRequestWas =>
      'Die Top-up-Anfrage wurde gesendet. Nach der Überprüfung geht das Gleichgewicht nach oben.';

  @override
  String get insSettlementRequestTitle => 'Abrechnungsantrag';

  @override
  String insAmountLine(String p1) {
    return 'Betrag: $p1';
  }

  @override
  String get insAccountNumberForTheTransfer =>
      'Kontonummer für die Übertragung';

  @override
  String get insNow => 'Jetzt';

  @override
  String get insTomorrow => 'Morgen';

  @override
  String get insAnotherDay => 'Ein anderer Tag';

  @override
  String get insContinue => 'Weiterfahren';

  @override
  String get insConfirmTheNumber => 'Bestätige die Nummer';

  @override
  String insTheMoneyWillBeSent(String p1) {
    return 'Das Geld wird an genau diese Nummer geschickt:\n$p1\nIst das richtig?';
  }

  @override
  String get insFinalConfirmation => 'Endgültige Bestätigung';

  @override
  String insYouAreAskingToSettle(String p1) {
    return 'Sie bitten, $p1 zu begleichen. Nach der Überweisung haben Sie eine Nachfrist, um wieder aufzuladen, sonst stoppt das Konto.';
  }

  @override
  String get insTheSettlementRequestWasSent =>
      'Der Abrechnungsantrag wurde gesendet. Sie können die Nummer innerhalb einer halben Stunde ändern.';

  @override
  String get insNo => 'Nein';

  @override
  String get insYes => 'Ja';

  @override
  String get insEditAccountNumber => 'Nummer des Edit-Kontos';

  @override
  String get insSave => 'Sparen';

  @override
  String get insTheNumberWasUpdated => 'Die Nummer wurde aktualisiert.';

  @override
  String get insThisServiceIsNotAvailable =>
      'Dieser Service ist derzeit nicht verfügbar.';

  @override
  String get insStoppedBanner =>
      'Die Versicherung wird jetzt gestoppt. Ihr Geld ist sicher und Sie können eine Einigung beantragen, um es abzuheben. Es gibt kein Top-up oder neues Cover, bis es wieder läuft.';

  @override
  String get insInsuranceBalance => 'Versicherungsbilanz';

  @override
  String insHeldForActiveOrders(String p1) {
    return 'Für aktive Bestellungen gehalten: $p1';
  }

  @override
  String insFreeForNewOrders(String p1) {
    return 'Kostenlos für neue Bestellungen: $p1';
  }

  @override
  String insMinimum(String p1) {
    return 'Mindestens $p1';
  }

  @override
  String get insBelowMinimumCaptain =>
      'Ihr Gleichgewicht ist unter dem Minimum. Top-up, um Cash Orders zu nehmen.';

  @override
  String get insBelowMinimumMerchant =>
      'Ihr Gleichgewicht ist unter dem Minimum. Top up, um die Versicherung am Laufen zu halten.';

  @override
  String get insAfterTheLastSettlementThe =>
      'Nach der letzten Abrechnung ist die Nachfrist für die Aufladung abgelaufen. Laden Sie bis zum Minimum auf.';

  @override
  String get insTopUpInsurance => 'Top-up Versicherung';

  @override
  String get insInstapay => 'InstaPay';

  @override
  String get insVodafoneCash => 'Vodafone Cash';

  @override
  String get insSendTheAmountToOne =>
      'Senden Sie den Betrag an eines dieser Konten und laden Sie den Transfer-Screenshot hoch. Das Gleichgewicht steigt, nachdem der Besitzer es überprüft hat.';

  @override
  String get insAmountEgp => 'Betrag (EGP)';

  @override
  String get insReferenceNumberOptional => 'Bezugsnummer (fakultativ)';

  @override
  String get insAddTheTransferScreenshot =>
      'Hinzufügen des Transfer-Screenshots';

  @override
  String insScreenshotAdded(String p1) {
    return 'Screenshot hinzugefügt: $p1';
  }

  @override
  String get insSendTheTopUpRequest => 'Senden Sie die Top-up-Anfrage';

  @override
  String get insWithdrawBalance => 'Abzugssaldo';

  @override
  String get insYouCanRequestASettlement =>
      'Sie können eine Abrechnung Ihres freien Guthabens beantragen. Der Eigentümer prüft sie und legt die Transferzeit fest.';

  @override
  String get insRequestASettlement => 'Abrechnung beantragen';

  @override
  String insSettlementRequestAmount(String p1) {
    return 'Abrechnungsantrag $p1';
  }

  @override
  String get insEditTheNumber => 'Bearbeiten der Nummer';

  @override
  String get insTransfers => 'Übertragungen';

  @override
  String get insOrdersDeliveredToYouWithout =>
      'Bestellungen, die ohne volle Deckung an Sie geliefert werden';

  @override
  String insShortBy(String p1) {
    return 'Kurzfilm von $p1';
  }

  @override
  String insFromGoodsValue(String p1, String p2) {
    return 'Von $p1 · $p2';
  }

  @override
  String get insActivity => 'Tätigkeit';

  @override
  String get insNoActivityYet => 'Noch keine Aktivität.';

  @override
  String get insAcceptedTheShortfallIsOn =>
      'Angenommen. Das Defizit liegt bei Ihnen, wenn der Kurier weniger liefert.';

  @override
  String get insCaptainCoverIncomplete =>
      'Die Versicherung des Kuriers deckt nicht die gesamte Bestellung ab';

  @override
  String insCoverLine(String p1, String p2, String p3) {
    return 'Umfasst $p1 von $p2 EGP. Kurz von $p3 EGP.';
  }

  @override
  String get insYouAcceptedThisDifference =>
      'Sie haben diesen Unterschied akzeptiert.';

  @override
  String get insAcceptAndCarryTheDifference =>
      'Akzeptieren und tragen Sie den Unterschied';

  @override
  String pswitchTurnOnQuestion(String p1) {
    return '$p1 einschalten?';
  }

  @override
  String pswitchStopQuestion(String p1) {
    return '$p1 stoppen?';
  }

  @override
  String get pswitchReasonRequired => 'Grund (erforderlich)';

  @override
  String get pswitchTurnOnAction => 'Einschalten';

  @override
  String get pswitchStopAction => 'Stoppen';

  @override
  String pswitchCaptainsHoldEgp(String p1, String p2) {
    return '$p1 Kuriere halten $p2 EGP';
  }

  @override
  String pswitchMerchantsHoldEgp(String p1, String p2) {
    return '$p1 Händler halten $p2 EGP';
  }

  @override
  String get pswitchPeopleStillHoldMoneyInside =>
      'Menschen halten immer noch Geld in diesem Service';

  @override
  String pswitchIfYouStopItTheir(String p1) {
    return '$p1\n\nWenn Sie es stoppen: Ihre Brieftasche verschwindet aus ihrer App und es gibt kein Top-up oder neues Cover. Ihr Geld wird nicht berührt, und jeder von ihnen kann immer noch seine Brieftasche öffnen, eine Einigung beantragen und sein Guthaben abheben.\n\nStoppen Sie es weiter?';
  }

  @override
  String get pswitchNoKeepItRunning => 'Nein, halte es am Laufen';

  @override
  String pswitchStopNamed(String p1) {
    return 'Stopp $p1';
  }

  @override
  String pswitchTurnedOnDone(String p1) {
    return '$p1 eingeschaltet';
  }

  @override
  String pswitchStoppedDone(String p1) {
    return '$p1 gestoppt';
  }

  @override
  String get pswitchNothingChangedTryAgain =>
      'Nichts hat sich geändert. Versuchen Sie es noch einmal.';

  @override
  String pswitchLastChange(String p1, String p2) {
    return 'Letzte Änderung: $p1, $p2';
  }

  @override
  String get pswitchPlatformSwitches => 'Plattformschalter';

  @override
  String get pswitchRefresh => 'Erfrischend';

  @override
  String get pswitchCouldNotLoadTheSwitches =>
      'Konnte die Schalter nicht laden';

  @override
  String get pswitchOn => 'am';

  @override
  String get pswitchStopped => 'Angehalten';

  @override
  String pswitchWhenOn(String p1) {
    return 'Wenn auf: $p1';
  }

  @override
  String pswitchWhenStopped(String p1) {
    return 'Wenn gestoppt: $p1';
  }

  @override
  String pswitchMoneyHeldRightNowEgp(String p1, String p2) {
    return 'Geld jetzt gehalten: $p1 EGP in $p2 Konten';
  }

  @override
  String get denialCardTitle => 'Verweigerte Erlaubnisse';

  @override
  String get denialCardEmpty => 'Diesem Admin wird keine Erlaubnis verweigert.';

  @override
  String get denialDeny => 'Verweigern einer Erlaubnis';

  @override
  String get denialDenyTitle => 'Verweigern einer Erlaubnis';

  @override
  String get denialDenied => 'Erlaubnis verweigert.';

  @override
  String get denialLift => 'Aufheben';

  @override
  String get denialLiftTitle => 'Eine Leugnung aufheben';

  @override
  String denialLiftBody(String permission) {
    return 'Die Ablehnung von $permission für diesen Administrator wird aufgehoben. Weiter so?';
  }

  @override
  String get denialLifted => 'Denial aufgehoben.';

  @override
  String get denialReasonLabel => 'Grund';

  @override
  String get denialReasonHelper =>
      'Schreiben Sie warum, damit die Entscheidung später verstanden werden kann';

  @override
  String get denialPermissionLabel => 'Berechtigung';

  @override
  String get denialReplaced =>
      'Eine neuere Verweigerung existiert für die gleiche Erlaubnis. Überprüfen Sie es und heben Sie es erneut auf.';

  @override
  String get denialNotIdentified =>
      'Die Leugnung, die Sie aufheben, wird nicht identifiziert. Öffnen Sie den Bildschirm erneut.';

  @override
  String get denialOwnerCannotBeDenied =>
      'Eine Erlaubnis kann dem Eigentümer nicht verweigert werden.';

  @override
  String get denialUnknownPermission => 'Diese Erlaubnis existiert nicht.';

  @override
  String get appointmentCardTitle => 'Ernennungsrechte';

  @override
  String get appointmentCardEmpty =>
      'Dieser Admin besitzt keine Ernennungsrechte.';

  @override
  String get appointmentGrant => 'Gewähren eines Rechts';

  @override
  String get appointmentGrantTitle => 'Erteilung eines Ernennungsrechts';

  @override
  String get appointmentGranted => 'Recht gewährt.';

  @override
  String get appointmentRevokePathMissing =>
      'Dieser Server kann einen Termin noch nicht zurücknehmen, so dass die Gewährung eines solchen irreversibel wäre. Aktualisieren Sie zuerst den Server.';

  @override
  String get appointmentRevoke => 'Widerruf';

  @override
  String get appointmentRevokeTitle => 'Widerruf eines Berufungsrechts';

  @override
  String appointmentRevokeBody(String permission, String region) {
    return 'Das Recht auf $permission für $region wird von diesem Administrator widerrufen. Weiter so?';
  }

  @override
  String get appointmentRevoked => 'Recht widerrufen.';

  @override
  String get appointmentAllRegions => 'Jede Region';

  @override
  String get appointmentUnknownRegion => 'Unbekannte Region';

  @override
  String get appointmentGrantChanged =>
      'Dieser Zuschuss wurde ersetzt, seit Sie ihn geöffnet haben. Die Liste wurde aktualisiert; Überprüfen Sie sie, bevor Sie sie erneut widerrufen.';

  @override
  String get ownerCheckFailed =>
      'Konnte nicht überprüfen, ob dies das Eigentümerkonto ist.';

  @override
  String get appointmentChooseRegion => 'Wählen Sie eine Region';

  @override
  String get appointmentRightLabel => 'rechts';

  @override
  String get appointmentNoSuchRight => 'Dieses Recht ist bereits weg.';

  @override
  String get posCustomersTitle => 'Kunden und Schulden';

  @override
  String get posCustomersEmpty =>
      'Noch keine Kunden. Fügen Sie die erste unten hinzu.';

  @override
  String get posCustomersSearchHint => 'Suche nach Name oder Telefon';

  @override
  String get posCustomerNew => 'Neuer Kunde';

  @override
  String get posCustomerSaved => 'Kunden gerettet';

  @override
  String get posCustomerOwes => 'Edelstahl';

  @override
  String get posCustomerTotalOutstanding => 'Ausstehende Gesamtsumme';

  @override
  String get posDebtLedgerTitle => 'Kontotätigkeit';

  @override
  String get posDebtEmpty => 'Keine Aktivität auf diesem Konto noch';

  @override
  String get posDebtCharge => 'auf Kredit';

  @override
  String get posDebtPayment => 'Zahlung';

  @override
  String get posDebtReversal => 'Umkehrung';

  @override
  String get posCustomerErrorGeneric =>
      'Konnte die Kunden nicht belasten. Versuchen Sie es noch einmal.';

  @override
  String get posCustomerErrorSave =>
      'Konnte den Kunden nicht retten. Versuchen Sie es noch einmal.';

  @override
  String get posCustomerErrorNoShop =>
      'Kein Shop ist mit Ihrem Konto verknüpft.';

  @override
  String get posCustomerErrorForbidden =>
      'Der Kunden- und Schuldenbildschirm ist für den Ladenbesitzer.';

  @override
  String payoutErrorOverRequestLimit(String amount) {
    return 'Eine Auszahlungsanfrage kann höchstens $amount sein.';
  }

  @override
  String payoutErrorOverDailyLimit(String limit, String remaining) {
    return 'Die heutigen Auszahlungen würden $limit passieren. Sie haben $remaining heute verlassen.';
  }

  @override
  String adminPayoutCapsLine(String perRequest, String perDay) {
    return 'Limit: $perRequest pro Anfrage, $perDay pro Tag.';
  }

  @override
  String get supplyReceiptsTotalLabel => 'Erhaltene Gesamtsumme';

  @override
  String get supplyReceiptsTotalNote =>
      'Berechnet aus den Quittungen zum Lesezeitpunkt - kein gespeicherter Saldo';

  @override
  String get supplyReceiptsRangeToday => 'Heute';

  @override
  String get supplyReceiptsRangeMonth => 'Diesen Monat';

  @override
  String get supplyReceiptsRangeAll => 'alle';

  @override
  String get supplyReceiptsFresh => 'Aktualität';

  @override
  String get supplyReceiptsStale => 'Datum abgelaufen';

  @override
  String supplyReceiptsLastSync(String when) {
    return 'Letzte Synchronisierung: $when';
  }

  @override
  String get supplyReceiptsSection => 'Eingänge';

  @override
  String supplyReceiptsCount(int count) {
    return '$count-Eingänge';
  }

  @override
  String get supplyReceiptsEmptyTitle => 'Keine Quittungen in diesem Zeitraum';

  @override
  String get supplyReceiptsEmptyBody =>
      'In diesem Zeitraum wurde noch kein Geld erhalten. Das bedeutet nicht, dass es keine Verkäufe gab - nur, dass hier noch keine Quittung registriert wurde.';

  @override
  String supplyReceiptsOrderRef(String ref) {
    return 'Ordnung #$ref';
  }

  @override
  String supplyReceiptsInvoiceRef(String ref) {
    return 'Rechnung #$ref';
  }

  @override
  String get supplyReceiptsNoReference => 'Keine Angabe';

  @override
  String supplyReceiptsReference(String ref) {
    return 'Referenz: $ref';
  }

  @override
  String get supplyReceiptsWithCaptain => 'Immer noch mit dem Kurier';

  @override
  String get supplyReceiptsCaptainTotal => 'Immer noch mit dem Kurier';

  @override
  String get supplyReceiptsWithCaptainNote =>
      'Liefergebühren, die noch nicht an den Kurier gezahlt wurden. Bestätigen Sie, wenn Sie sie bezahlen.';

  @override
  String get supplyReceiptsDriverHeading =>
      'Liefergebühren noch fällig für Sie';

  @override
  String get supplyReceiptsDriverNote =>
      'Liefergebühren, die Sie noch nicht vom Shop bezahlt wurden. Bestätigen Sie, sobald Sie sie erhalten haben.';

  @override
  String get supplyReceiptsMethodVodafoneCash => 'Vodafone Cash';

  @override
  String get supplyReceiptsTotalMixed =>
      'Dieser Zeitraum enthält mehr als eine Währung, so dass es keine einzige Gesamtsumme gibt.';

  @override
  String get supplyReceiptsRangeFailed =>
      'Konnte die Quittungen dieses Zeitraums nicht lesen. Das ist nicht dasselbe wie keine Ankunft.';

  @override
  String get supplyReceiptsRefreshFailed =>
      'Der letzte Refresh ist fehlgeschlagen. Was Sie sehen, ist die letzte erfolgreiche Lektüre.';

  @override
  String get supplyReceiptsPayerCounter => 'Kassierer';

  @override
  String supplyReceiptsCaptainName(String name) {
    return 'Hauptmann $name';
  }

  @override
  String get adminPayoutCapsUnknown =>
      'Das Auszahlungslimit konnte nicht gelesen werden, daher ist das Limit für diese Genehmigung unbekannt.';

  @override
  String get reversalReasonRequired => 'Umkehrgrund (erforderlich)';

  @override
  String get reversalReasonHint =>
      'Was hat sich seit der Ablehnung geändert? Dies wird im Audit festgehalten.';

  @override
  String get remittanceExtNoPendingRequest =>
      'Es ist kein Verlängerungsantrag für diese Verpflichtung anhängig. Zeigen Sie den neuesten Zustand.';

  @override
  String get remittanceExtOverdueRefusal =>
      'Die Frist ist bereits abgelaufen, so dass eine Verlängerung nicht mehr möglich ist. Geben Sie das Geld so schnell wie möglich in den Laden.';

  @override
  String get remittanceExtAlreadyRequestedToday =>
      'Sie haben heute bereits eine Verlängerung beantragt. Eine Anfrage pro Tag.';

  @override
  String get remittanceExtNotFound =>
      'Diese Verpflichtung wurde nicht gefunden oder ist nicht Ihre. Zeigen Sie den neuesten Zustand.';

  @override
  String get remittanceExtInvalidState =>
      'Diese Verpflichtung ist geschlossen oder bereits geändert. Zeigen Sie den neuesten Zustand.';

  @override
  String get remittanceExtNotMerchant =>
      'Nur der Shop-Besitzer-Account kann die Verlängerung gewähren.';

  @override
  String get remittanceExtNotDriver =>
      'Nur das Captain-Konto kann die Verlängerung beantragen.';

  @override
  String get remittanceExtUnauthenticated =>
      'Melden Sie sich erneut an und versuchen Sie es erneut.';

  @override
  String get remittanceExtFailed =>
      'Irgendetwas ging schief, und der Antrag wurde nicht ausgeführt. Wiederholung.';

  @override
  String remittanceDueOverdue(String due) {
    return 'War fällig $due und ist überfällig';
  }

  @override
  String remittanceDueBy(String due) {
    return 'Übergeben von $due';
  }

  @override
  String remittanceDueByMinutes(String due, int minutes) {
    return 'Übergabe durch $due · $minutes Minuten links';
  }

  @override
  String get remittanceExtGrantConfirmTitle => 'Geben Sie noch eine Stunde?';

  @override
  String get remittanceExtRequestConfirmTitle =>
      'Fragen Sie den Shop noch eine Stunde?';

  @override
  String get remittanceExtGrantConfirmBody =>
      'Der Kurier erhält eine zusätzliche Stunde nach Ablauf der Frist für die Bargeldübergabe. Die neue Frist wird hier angezeigt, nachdem Sie sie gewährt haben.';

  @override
  String get remittanceExtRequestConfirmBody =>
      'Der Shop entscheidet, und die Frist bewegt sich nicht ohne seine Genehmigung. Eine Anfrage pro Tag und nur vor Ablauf der Frist.';

  @override
  String get remittanceExtGranted =>
      'Verlängert um eine Stunde. Die neue Frist ist unten.';

  @override
  String get remittanceExtRequestSent =>
      'Anfrage an den Shop gesendet. Die Frist bleibt so, wie sie ist, bis sie genehmigt.';

  @override
  String get remittanceObligationsLoadFailed =>
      'Konnte die Barübergabeverpflichtungen nicht belasten.';

  @override
  String get remittanceCashWithCaptain => 'Cash Still mit dem Kurier';

  @override
  String get remittanceCashToHandShop => 'Bargeld zur Hand in den Shop';

  @override
  String get remittanceCashMerchantHint =>
      'Der Kurier übergibt das Geld innerhalb von zwei Stunden. Wenn er um eine weitere Stunde bittet, gewähren Sie sie hier, bevor die Frist vergeht.';

  @override
  String get remittanceCashDriverHint =>
      'Geben Sie das Shop-Bargeld innerhalb von zwei Stunden. Wenn Sie noch eine Stunde benötigen, fragen Sie den Shop, bevor die Frist vergeht.';

  @override
  String remittanceCaptainName(String name) {
    return 'Hauptmann: $name';
  }

  @override
  String remittanceShopName(String name) {
    return 'Geschäft: $name';
  }

  @override
  String get remittanceOverdueMerchant =>
      'Die Frist verstrichen, so dass keine Verlängerung möglich ist. Der Kurier bekommt keine neue Arbeit, bis er das Geld übergibt.';

  @override
  String get remittanceOverdueDriver =>
      'Die Frist verstrichen, so dass keine Verlängerung möglich ist. Geben Sie das Geld in den Laden, um die Arbeit wieder aufzunehmen.';

  @override
  String get remittanceExtNotRequested =>
      'Der Kurier hat keine Verlängerung dieser Verpflichtung beantragt.';

  @override
  String get remittanceExtWaitingShop =>
      'Verlängerung beantragt; Warten auf den Shop. Die Frist bleibt so, wie sie ist, bis sie genehmigt.';

  @override
  String get remittanceExtCaptainAsked =>
      'Der Kurier bat um eine weitere Stunde zu diesem Termin.';

  @override
  String get remittanceExtGrantButton => 'Geben Sie eine weitere Stunde';

  @override
  String get remittanceExtRequestButton =>
      'Fragen Sie den Shop noch eine Stunde';

  @override
  String get remittanceQrTitle => 'Handgeld an den Händler';

  @override
  String get remittanceScanHint =>
      'Scannen Sie den QR, den der Händler nach dem Zählen des Bargelds zeigt, oder geben Sie den Code ein. Dieser Scan ist, was schließt Ihre Verpflichtung.';

  @override
  String get remittanceEnterCode => 'Überweisungscode';

  @override
  String get remittanceSuccess =>
      'Bargeld übergeben und die Verpflichtung ist geschlossen.';

  @override
  String get remittanceTokenInvalid =>
      'Dieser Code ist nicht gültig. Bitten Sie den Händler, ein neues QR zu zeigen.';

  @override
  String get remittanceTokenExpired =>
      'Dieser QR ist abgelaufen. Bitten Sie den Händler, einen neuen zu zeigen.';

  @override
  String get remittanceNoObligations =>
      'Es gibt keine offene Bargeldverpflichtung, die jetzt zu begleichen ist.';

  @override
  String get remittanceAmountTooHigh =>
      'Der Betrag ist mehr als die offene Verpflichtung. Erzählen Sie mit dem Händler.';

  @override
  String get remittanceNotDriver => 'Dieser Account ist kein Captain Account.';

  @override
  String get remittanceMerchantTitle => 'Erhalten Sie Bargeld vom Kurier';

  @override
  String get remittanceAmountHint =>
      'Zählen Sie das Bargeld, das der Kurier übergeben hat, geben Sie den tatsächlichen Betrag ein und zeigen Sie ihm dann den QR zum Scannen.';

  @override
  String get remittanceCreateQr => 'Überweisungs-QR erstellen';

  @override
  String get remittanceQrValidHint =>
      'Der QR ist für 10 Minuten gültig und Single-Use.';

  @override
  String get pickupQrTitle => 'Pickup QR für den Shop';

  @override
  String get pickupQrShow => 'Show Pickup QR zum Shop';

  @override
  String get pickupQrCreate => 'Erstellen Sie Pickup QR';

  @override
  String get pickupQrHint =>
      'Zeigen Sie diesen QR dem Shop. Der Kassierer oder der Händler aus der Händler-App scannt es und die Lieferung beginnt.';

  @override
  String get pickupQrValidHint =>
      'Der QR ist für 5 Minuten und Einmalgebrauch gültig.';

  @override
  String get pickupQrNotReady =>
      'Die Bestellung ist noch nicht bereit für die Abholung.';

  @override
  String get pickupQrNotYours => 'Diese Lieferung wird Ihnen nicht zugewiesen.';

  @override
  String get pickupQrNoRide =>
      'Es gibt keine aktive Lieferung, um jetzt zu beginnen.';

  @override
  String get pickupQrSuspended =>
      'Ihr Konto ist jetzt gesperrt, so dass diese Lieferung nicht starten kann.';

  @override
  String get pickupQrUseCashierScan =>
      'In diesem Shop beginnt die Lieferung, wenn der Shop Ihren Pickup QR, an der Kasse oder von der Händler-App scannt. Zeigen Sie den QR im Shop.';

  @override
  String get pickupQrOrderNotFound =>
      'Die Bestellung für diese Lieferung wurde nicht gefunden.';

  @override
  String pickupQrExpiresIn(String time) {
    return 'Der QR läuft in $time ab';
  }

  @override
  String get pickupQrExpired =>
      'Dieser QR ist abgelaufen. Erstellen Sie eine neue und zeigen Sie sie dem Shop.';

  @override
  String get pickupQrStarted => 'Die Lieferung begann.';

  @override
  String get merchantScanCaptainQr => 'Scan Kurier QR';

  @override
  String get merchantScanCaptainQrTitle =>
      'Scannen Sie den Captain\'s Pickup QR';

  @override
  String get merchantScanCaptainQrAim =>
      'Richten Sie die Kamera auf das QR auf dem Telefon des Kuriers';

  @override
  String get merchantScanCaptainQrManual => 'Code unter dem QR des Kuriers';

  @override
  String get merchantPickupStarted =>
      'Die Lieferung begann. Die Bestellung ist aus für die Lieferung.';

  @override
  String get merchantPickupNotFound =>
      'Diese Bestellung gehört nicht zu den Bestellungen Ihres Shops. Aktualisieren Sie die Liste und versuchen Sie es erneut.';

  @override
  String get merchantPickupNotAllowed =>
      'Dieses Konto kann keine Bestellungen an Kuriere in diesem Shop übergeben.';

  @override
  String get merchantPickupTokenInvalid =>
      'Dieses QR ist nicht gültig. Bitten Sie den Kurier, ein neues QR zu zeigen und es erneut zu scannen.';

  @override
  String get merchantPickupTokenUsed =>
      'Dieses QR wurde bereits verwendet. Aktualisieren Sie die Liste, um den Status der Bestellung zu sehen.';

  @override
  String get merchantPickupTokenExpired =>
      'Dieser QR ist abgelaufen. Bitten Sie den Kurier, einen neuen zu zeigen und ihn sofort zu scannen.';

  @override
  String get merchantPickupTokenOrderMismatch =>
      'Dieses QR ist für eine andere Bestellung. Öffnen Sie die richtige Reihenfolge und scannen Sie den QR des Kuriers.';

  @override
  String get merchantPickupCaptainMismatch =>
      'Der Kurier, der dieses QR zeigt, ist nicht der Kurier, der diesem Befehl zugewiesen ist.';

  @override
  String get merchantPickupRideNotReady =>
      'Die Reise des Kuriers kann jetzt nicht beginnen. Warten Sie, bis der Kurier angekommen ist, und scannen Sie dann erneut.';

  @override
  String get merchantPickupOrderNotReady =>
      'Die Bestellung ist noch nicht bereit zu gehen. Beginnen Sie zuerst mit der Vorbereitung und scannen Sie dann den QR des Kuriers.';

  @override
  String get merchantPickupPriceNotAgreed =>
      'Der Kurier hat den Lieferpreis noch nicht akzeptiert. Warten Sie auf die Annahme, dann scannen Sie.';

  @override
  String get merchantPickupCaptainSuspended =>
      'Das Konto dieses Kuriers ist gesperrt, so dass die Lieferung nicht beginnen kann. Die Bestellung bleibt bei Ihnen.';

  @override
  String get merchantPickupUseCashier =>
      'Dieser Shop beginnt Lieferungen an der Kasse. Scannen Sie stattdessen den QR des Kuriers im Kassenprogramm.';

  @override
  String get pharmacyLicenseTitle => 'Apothekerlizenz';

  @override
  String get pharmacyLicenseOpen => 'Apothekerlizenz';

  @override
  String get pharmacyLicenseIntro =>
      'Nur eine Apotheke mit einem genehmigten Lizenznachweis kann Medikamente verkaufen oder die Kassiererin dafür verwenden. Reichen sie ihren lizenznachweis hier ein; die genehmigung öffnet das tor, und eine ablehnung sagt ihnen warum.';

  @override
  String get pharmacyLicenseStatusNone => 'Noch kein Beweis vorgelegt';

  @override
  String get pharmacyLicenseStatusSubmitted => 'Zur Überprüfung';

  @override
  String get pharmacyLicenseStatusApproved => 'Zugelassen';

  @override
  String get pharmacyLicenseStatusRevoked => 'widerrufen';

  @override
  String get pharmacyLicenseStatusRejected =>
      'Abgelehnt - Einen neuen Beweis einreichen';

  @override
  String get pharmacyLicenseStatusExpired =>
      'Abgelaufen — Einreichen eines neuen Nachweises';

  @override
  String get pharmacyLicenseStatusInactive =>
      'Die Genehmigung ist derzeit nicht in Kraft - legen Sie einen neuen Beweis vor';

  @override
  String get pharmacyLicenseNumber => 'Nummer der Lizenz';

  @override
  String pharmacyLicenseNumberValue(String number) {
    return 'Lizenznummer: $number';
  }

  @override
  String pharmacyLicenseExpiresOn(String date) {
    return 'Läuft $date ab';
  }

  @override
  String pharmacyLicenseReason(String reason) {
    return 'Grund: $reason';
  }

  @override
  String get pharmacyLicensePickProof => 'Wählen Sie die Lizenznachweisdatei';

  @override
  String get pharmacyLicensePickProofFirst =>
      'Geben Sie die Lizenznummer ein und wählen Sie zuerst die Proof-Datei';

  @override
  String get pharmacyLicenseSubmit => 'Vorlage zur Überprüfung';

  @override
  String get pharmacyLicenseSubmitted => 'Zur Überprüfung vorgelegte Beweise';

  @override
  String get pharmacyLicenseSubmitConfirmTitle =>
      'Überprüfen Sie, bevor Sie senden';

  @override
  String pharmacyLicenseSubmitConfirmFile(String file) {
    return 'Datei: $file';
  }

  @override
  String get pharmacyLicenseSubmitConfirmBody =>
      'Sie werden zur Überprüfung geschickt. Sicher?';

  @override
  String get pharmacyLicenseViewProof => 'Sichtnachweis';

  @override
  String get pharmacyLicenseInvalidNumber => 'Die Lizenznummer ist zu kurz';

  @override
  String get pharmacyLicenseInvalidDocument =>
      'Die Proof-Datei konnte nicht akzeptiert werden';

  @override
  String get pharmacyLicenseProofTypeNotAllowed =>
      'Diese Datei wird nicht akzeptiert - der Beweis muss ein PDF oder ein Bild (JPG, PNG oder WebP) sein.';

  @override
  String get pharmacyLicenseProofTooBig =>
      'Die Datei ist größer als 10 MB - wählen Sie eine kleinere Datei';

  @override
  String get pharmacyLicenseNotAllowed =>
      'Nur der Ladenbesitzer kann den Nachweis vorlegen';

  @override
  String get pharmacyLicenseFailed =>
      'Irgendetwas ging schief. Versuchen Sie es noch einmal';

  @override
  String get pharmacyLicenseAdminTitle => 'Apothekenlizenzen';

  @override
  String get pharmacyLicenseAdminNone => 'Nichts in dieser Warteschlange';

  @override
  String get pharmacyLicenseAdminApprove => 'Genehmigen';

  @override
  String get pharmacyLicenseAdminReject => 'Ablehnung';

  @override
  String get pharmacyLicenseAdminRevoke => 'Widerruf';

  @override
  String get pharmacyLicenseAdminReason => 'Grund';

  @override
  String get pharmacyLicenseAdminReasonOptional => 'Grund (fakultativ)';

  @override
  String get pharmacyLicenseAdminExpiryOptional => 'Ablaufdatum (fakultativ)';

  @override
  String get pharmacyLicenseAdminDone => 'Geschehen';

  @override
  String get pharmacyLicenseAdminNotAllowed =>
      'Sie können den Beweis dieses Shops nicht entscheiden';

  @override
  String get pharmacyLicenseAdminReasonRequired => 'Ein Grund ist erforderlich';

  @override
  String get pharmacyLicenseAdminInvalidExpiry =>
      'Das Verfallsdatum ist bereits vergangen';

  @override
  String get pharmacyLicenseAdminAlreadyDecided =>
      'Dieser Beweis wurde bereits entschieden';

  @override
  String get pharmacyLicenseAdminNotSubmitted =>
      'Kein Beweis wartet auf diesen Shop';

  @override
  String get pharmacyLicenseAdminNotApproved =>
      'Diese Lizenz ist nicht genehmigt';

  @override
  String get pharmacyLicenseAdminFailed =>
      'Irgendetwas ging schief. Versuchen Sie es noch einmal';

  @override
  String get pharmacyLicenseAdminVersionChanged =>
      'Der Beweis hat sich geändert, nachdem Sie ihn gesehen haben - überprüfen Sie ihn erneut, bevor Sie sich entscheiden';

  @override
  String get typePharmacy => 'Pharmazie';

  @override
  String get typeJuiceShop => 'Juice Shop';

  @override
  String get typeFood => 'Zubereitete Lebensmittel';

  @override
  String get typeGeneral => 'Generallager';

  @override
  String get shopTypeRequestsTitle => 'Antragsformular für Shops';

  @override
  String get shopTypeRequestsSubtitle =>
      'Händler, die ihre Aktivität von Hand schrieben und auf eine Typentscheidung warteten';

  @override
  String get shopTypeCurrentType => 'Aktueller Typ:';

  @override
  String get shopTypeRequestedActivity => 'Angeforderte Tätigkeit';

  @override
  String shopTypeRequestedNameValue(String name) {
    return 'Angeforderte Aktivität: $name';
  }

  @override
  String shopTypeSubmittedAt(String date) {
    return 'Eingereicht $date';
  }

  @override
  String shopTypeReviewedAt(String date) {
    return 'Bewertet $date';
  }

  @override
  String shopTypeApprovedType(String type) {
    return 'Zugelassener Typ: $type';
  }

  @override
  String shopTypeReviewNote(String note) {
    return 'Review Note: $note';
  }

  @override
  String get shopTypeApproveTitle => 'Art der Werkstatt genehmigen';

  @override
  String get shopTypeRejectTitle => 'Antrag ablehnen';

  @override
  String get shopTypeSearchType => 'Art des Suchvorgangs';

  @override
  String get shopTypeNoTypeMatches => 'Kein Shop-Typ passt zu Ihrer Suche';

  @override
  String get shopTypeNoteOptional => 'Anmerkung (fakultativ)';

  @override
  String get shopTypePickTypeRequired =>
      'Wählen Sie einen Shop-Typ, um fortzufahren';

  @override
  String get shopTypeConfirmApprove => 'Bestätigung der Genehmigung';

  @override
  String get shopTypeConfirmReject => 'Ablehnung bestätigen';

  @override
  String get shopTypeApprovedDone => 'Antrag genehmigt';

  @override
  String get shopTypeRejectedDone => 'Antrag abgelehnt';

  @override
  String get shopTypeEmptyPending => 'Keine anhängigen Shop-Typ-Anfragen';

  @override
  String get shopTypeEmptyApproved =>
      'Noch keine genehmigten Shop Type Requests';

  @override
  String get shopTypeEmptyRejected =>
      'Noch keine abgelehnten Shop-Typ-Anfragen';

  @override
  String get shopTypeUnavailableTitle => 'Noch nicht verfügbar';

  @override
  String get shopTypeUnavailableBody =>
      'Shop Type Requests sind noch nicht eingeschaltet. Versuchen Sie es später noch einmal.';

  @override
  String get shopTypeLoadFailed => 'Konnte Shop-Typ-Anfragen nicht laden';

  @override
  String get shopTypeLoadMore => 'Mehr Ladung';

  @override
  String get shopTypeNotCashierType =>
      'Dieser Typ kann nicht mit der Kasse verwendet werden. Wählen Sie einen anderen Typ.';

  @override
  String get shopTypeAlreadyDecided =>
      'Dieser Antrag wurde bereits entschieden und wurde von der Liste gestrichen.';

  @override
  String get shopTypeNotFound =>
      'Diese Anforderung existiert nicht mehr und wurde aus der Liste entfernt.';

  @override
  String get shopTypeMerchantNotFound =>
      'Der Händler existiert nicht mehr, daher wurde diese Anfrage aus der Liste entfernt.';

  @override
  String get shopTypeDecideFailed =>
      'Konnte die Entscheidung nicht retten. Versuchen Sie es noch einmal.';

  @override
  String get merchantPenaltiesTitle =>
      'Annullierung von Geldbußen für den Kurier';

  @override
  String get merchantPenaltiesSubtitle =>
      'Bußgelder für Bestellungen, die storniert wurden, nachdem der Kurier angekommen war. Bestätigen oder Einspruch vor Ablauf der Frist.';

  @override
  String get merchantPenaltiesEntryHint =>
      'Bußgelder überprüfen und vor Ablauf der Frist bestätigen oder Einwände erheben';

  @override
  String get merchantPenaltiesEmpty => 'Keine Geldbußen';

  @override
  String get merchantPenaltiesEmptyHint =>
      'Sie haben keine Kurier-Ankunft Stornierung Bußgelder.';

  @override
  String get mpStatePendingAck => 'Warten auf Ihre Bestätigung';

  @override
  String get mpStateDisputed =>
      'Ihr Einspruch befindet sich unter Admin Review';

  @override
  String get mpStateEscalated =>
      'Unter admin review nach Ablauf der Bestätigungsfrist';

  @override
  String get mpStateOutstanding => 'Herausragend — noch nicht gesammelt';

  @override
  String get mpStateExecuted => 'Hingerichtet';

  @override
  String get mpStateCollected => 'Gesammelt';

  @override
  String get mpStateRejected => 'abgelehnt';

  @override
  String get mpStateWaived => 'Freistellung';

  @override
  String get mpAckButton => 'Geldbuße bestätigen';

  @override
  String get mpObjectButton => 'Objekt';

  @override
  String get mpAckConfirmTitle => 'Bestätigen Sie diese Geldstrafe?';

  @override
  String get mpAckConfirmBody =>
      'Die Bestätigung führt die Geldbuße aus Ihrer Brieftasche aus. Sie können stattdessen widersprechen, wenn Sie nicht einverstanden sind.';

  @override
  String get mpObjectTitle => 'Einspruch gegen diese Geldbuße';

  @override
  String get mpObjectNoteHint =>
      'Warum haben Sie Einwände? (Weitergeleitet von Admin Review)';

  @override
  String get mpObjectSubmit => 'Einspruch senden';

  @override
  String mpDeadlineRemaining(Object hours, Object minutes) {
    return '${hours}h ${minutes}m links zu bestätigen oder Objekt';
  }

  @override
  String get mpDeadlinePassed => 'Die Bestätigungsfrist ist abgelaufen';

  @override
  String mpOrderLabel(Object order) {
    return 'Ordnung $order';
  }

  @override
  String get mpRecordedAt => 'Aufgezeichnet';

  @override
  String get mpReasonLabel => 'Grund';

  @override
  String get mpCodeExecuted => 'Die Geldbuße wurde ausgeführt';

  @override
  String get mpCodeDisputed => 'Ihr Einspruch wurde an admin review gesendet';

  @override
  String get mpCodeEscalatedObjectionRecorded =>
      'Ihr Einspruch wurde aufgezeichnet und wird mit der Eskalation überprüft';

  @override
  String get mpCodeInAdminReview => 'Diese Geldbuße wird unter Admin Review';

  @override
  String get mpCodeNotPending =>
      'Diese Geldstrafe wartet jetzt nicht auf eine Entscheidung';

  @override
  String get mpCodeGenericError =>
      'Irgendetwas ging schief. Bitte versuchen Sie es noch einmal';

  @override
  String get adminMerchantPenaltiesTitle => 'Fine Review für Händler';

  @override
  String get adminMpFilterDisputed => 'Einwände';

  @override
  String get adminMpFilterEscalated => 'Eskaliert';

  @override
  String get adminMpFilterAll => 'alle';

  @override
  String get adminMpEmpty => 'Nichts zu überprüfen';

  @override
  String get adminMpEmptyHint =>
      'Keine Händlerstrafen passen zu diesem Filter.';

  @override
  String get adminMpAccept => 'Bemessungsgrundlage';

  @override
  String get adminMpReject => 'Geldbuße ablehnen';

  @override
  String get adminMpDecisionNoteHint => 'Entscheidungsvermerk (fakultativ)';

  @override
  String get adminMpDecisionDone => 'Entscheidung gerettet';

  @override
  String get adminMpDecisionFailed =>
      'Die Entscheidung konnte nicht gerettet werden';

  @override
  String get adminMpTotalAmount => 'Geldbuße insgesamt';

  @override
  String get adminMpCaptainShare => 'Kapitänsanteil';

  @override
  String get adminMpPlatformShare => 'Plattformanteil';

  @override
  String get adminMpObjectionNote => 'Widerspruchsvermerk';

  @override
  String get adminMpEscalationEvidence => 'Eskalationsnachweise';

  @override
  String get adminMpAckDeadline => 'Frist für Ack';

  @override
  String get adminMpObjectedAt => 'Einspruch bei';

  @override
  String get adminMpEscalatedAt => 'Eskaliert in';

  @override
  String get adminMpAckTimeoutLabel =>
      'Frist für die Bestätigung durch den Händler (Stunden)';

  @override
  String adminMpAckTimeoutCurrent(Object hours) {
    return 'Aktuelle Frist: $hours Stunden';
  }

  @override
  String get adminMpAckTimeoutUnknown => 'Aktuelle Frist ist nicht festgelegt';

  @override
  String get adminMpAckTimeoutHint => 'Stunden, z.B. 48';

  @override
  String get adminMpAckTimeoutSave => 'Speicherfrist';

  @override
  String adminMpAckTimeoutSaved(Object hours) {
    return 'Gespeicherte Frist: $hours Stunden';
  }

  @override
  String get adminMpAckTimeoutInvalid => 'Eine gültige Stundenzahl eingeben';

  @override
  String get captainCompensationsTitle => 'Annullierungsentschädigung';

  @override
  String get captainCompensationsEmpty =>
      'Noch keine Entschädigungen. Wenn ein Händler nach Ihrer Ankunft storniert, erscheint Ihre Entschädigung hier.';

  @override
  String get capStatePendingAck => 'Warten auf Händlerbestätigung';

  @override
  String get capStateDisputed => 'Unter Admin Review';

  @override
  String get capStateEscalated =>
      'Unter Admin-Überprüfung nach Ablauf der Händlerfrist';

  @override
  String get capStateOutstanding => 'Bestätigt — Warten auf Sammlung';

  @override
  String get capStateExecuted => 'Hingerichtet';

  @override
  String get capStateRejected => 'abgelehnt';

  @override
  String get capStateWaived => 'Verzicht des Händlers';

  @override
  String get adminMpMerchant => 'Händler';

  @override
  String get adminMpAcceptedDistance => 'Zulässige Entfernung';

  @override
  String get adminMpArrivalDistance => 'Ankunftsstrecke bei Annullierung';

  @override
  String get adminMpEvidenceOrder => 'Bestellung';

  @override
  String get adminMpEvidenceAmount => 'Sanktion insgesamt';

  @override
  String get adminMpEvidenceCaptainShare => 'Kapitänsanteil';

  @override
  String get adminMpEvidencePlatformShare => 'Plattformanteil';

  @override
  String get adminMpEvidenceReason => 'Annullierungsgrund';

  @override
  String get adminMpEvidenceCreatedAt => 'Verbuchte Strafe bei';

  @override
  String get adminMpEvidenceDeadline => 'Frist für Ack';

  @override
  String get adminMpEvidenceReminderAt => 'Ermahnung gesendet an';

  @override
  String get adminMpEvidenceEscalatedAt => 'Eskaliert in';

  @override
  String get adminMpEvidenceNotifications =>
      'Benachrichtigungen an den Händler';

  @override
  String adminMpEvidenceDistanceKm(String value) {
    return '$value km';
  }

  @override
  String adminMpEvidenceDistanceM(String value) {
    return '$value m';
  }

  @override
  String get adminHandoffFollowups => 'Handoff Follow-ups';

  @override
  String get handoffFollowupsEmpty => 'Nichts braucht ein Follow-up';

  @override
  String get handoffFollowupsEmptyBody =>
      'Eine beschwerde oder eine handoff eine seite bestätigt und die andere seit mehr als 24 stunden verlassen, zeigt sich hier.';

  @override
  String get handoffFollowupOrder => 'Bestellung';

  @override
  String get handoffFollowupResolve => 'Schließen Sie das Follow-up';

  @override
  String get handoffFollowupResolveHint => 'Anmerkung (fakultativ)';

  @override
  String get handoffFollowupResolved => 'Follow-up geschlossen';

  @override
  String get handoffStatePending => 'Warten auf beide Seiten';

  @override
  String get handoffStateMerchantConfirmed =>
      'Shop bestätigt, wartet auf den Kurier';

  @override
  String get handoffStateDriverConfirmed =>
      'Captain bestätigt, wartet auf den Laden';

  @override
  String get handoffStateComplaint => 'Eine Beschwerde wird eingereicht';

  @override
  String get handoffComplaintFromDriver => 'Beschwerde des Kuriers';

  @override
  String get handoffComplaintFromMerchant => 'Reklamation des Shops';

  @override
  String get handoffStateBothConfirmed => 'Beide bestätigten';

  @override
  String get handoffStateResolved => 'Geschlossen';

  @override
  String get languagePhoneOption => 'Telefonsprache';

  @override
  String get languageFirstRunTitle => 'Wählen Sie Ihre Sprache';

  @override
  String get authSignInCancelled => 'Die Anmeldung wurde abgesagt.';

  @override
  String get locationLatitudeLabel => 'Standort (Lat.)';

  @override
  String get locationLongitudeLabel => 'Standort (Lng)';

  @override
  String get unitKilo => 'Kilo';

  @override
  String unitKilos(int count) {
    return '$count Kilo';
  }

  @override
  String get unitKiloAndQuarter => 'Kilo und ein Viertel';

  @override
  String get unitKiloAndHalf => 'Eineinhalb Kilo';

  @override
  String get unitThreeQuarterKilo => 'Drei Viertel Kilo';

  @override
  String unitGrams(int count) {
    return '$count Gramm';
  }

  @override
  String unitForAmount(String amount) {
    return 'Für $amount EGP';
  }

  @override
  String get unitBundle => 'Bündel';

  @override
  String get unitOnePiece => 'Ein Stück';

  @override
  String unitPack(int count) {
    return 'Packung von $count';
  }

  @override
  String get unitCarton => 'Karton';

  @override
  String get unitLiter => 'Liter';

  @override
  String unitLiters(String count) {
    return '$count Liter';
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
