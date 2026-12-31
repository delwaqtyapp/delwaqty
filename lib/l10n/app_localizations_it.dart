// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Italian (`it`).
class AppLocalizationsIt extends AppLocalizations {
  AppLocalizationsIt([String locale = 'it']) : super(locale);

  @override
  String get noSavedAddressesMessage =>
      'Salva la tua casa, il lavoro o qualsiasi posto per ordinare più velocemente la prossima volta.';

  @override
  String get accuracyApproximate =>
      'La vostra posizione è approssimativa. Regolare il perno sulla mappa se necessario.';

  @override
  String get appTitle => 'Delwaqty';

  @override
  String get home => 'Home';

  @override
  String get hello => 'Ciao.';

  @override
  String helloName(String name) {
    return 'Ciao. $name 👋';
  }

  @override
  String get goodEvening => 'Buonasera.';

  @override
  String get fastestWayToOrder => 'modo più veloce per ordinare';

  @override
  String get places => 'posti';

  @override
  String get freeDeliveryPromoSub => 'Su ordini superiori a 200 EGP';

  @override
  String get offersPromoSub => 'Offerte esclusive su negozi selezionati';

  @override
  String get welcome => 'Benvenuto';

  @override
  String get login => 'Accedi';

  @override
  String get signIn => 'Accedi';

  @override
  String get emailOrPhone => 'Email o telefono';

  @override
  String get emailOrUsername => 'Email o nome utente';

  @override
  String get rememberMe => 'Ricordati di me';

  @override
  String get or => 'o';

  @override
  String get logout => 'Esci';

  @override
  String get confirmLogout => 'Sei sicuro di voler uscire?';

  @override
  String get register => 'Registrati';

  @override
  String get createAccount => 'Crea account';

  @override
  String get fillDetailsToStart => 'Compila i tuoi dati per iniziare';

  @override
  String get preferencesTitle => 'Preferenze';

  @override
  String get customizeExperience => 'Personalizza la tua esperienza';

  @override
  String get receiveUpdatesOffers => 'Ricevi aggiornamenti e offerte';

  @override
  String get findNearbyServices => 'Trova i servizi nelle vicinanze';

  @override
  String get reviewAndConfirm => 'Revisione e conferma';

  @override
  String get reviewSummaryHint =>
      'Assicurarsi che tutto sia corretto prima di creare il tuo account';

  @override
  String get accountTypeLabel => 'Tipo di account';

  @override
  String get documentsAttached => 'Documenti allegati';

  @override
  String get noDocumentsRequired => 'Nessun documento richiesto';

  @override
  String get email => 'Email';

  @override
  String get location => 'Posizione';

  @override
  String get password => 'Password';

  @override
  String get forgotPassword => 'Password dimenticata?';

  @override
  String get resetPassword => 'Reimpostare la password';

  @override
  String get settings => 'Impostazioni';

  @override
  String get openSettings => 'Impostazioni aperte';

  @override
  String get profile => 'Profilo';

  @override
  String get language => 'Lingua';

  @override
  String get theme => 'Tema';

  @override
  String get darkMode => 'Modalità oscura';

  @override
  String get lightMode => 'Modalità di luce';

  @override
  String get systemMode => 'Sistema';

  @override
  String get save => 'Salva';

  @override
  String get merchantDeliveryPolicyTitle => 'Termini di consegna';

  @override
  String get merchantDeliveryPolicySaved => 'Termini di consegna aggiornati';

  @override
  String get merchantDeliveryPolicyFailed =>
      'Non è possibile aggiornare i termini di consegna';

  @override
  String merchantDeliveryPolicyOpenGroup(int otherStoreCount) {
    return 'Questo negozio fa parte di un gruppo di checkout aperto. Altri negozi nel gruppo: $otherStoreCount. Attendi che il checkout termini prima di cambiare il tipo di evasione, oppure contatta l\'assistenza se resta aperto.';
  }

  @override
  String merchantDeliveryPolicyOpenGroupsWithOthers(int groupCount) {
    return 'Questo negozio fa parte di $groupCount gruppi di checkout aperti, con altri negozi coinvolti. Attendi che terminino prima di cambiare il tipo di evasione, oppure contatta l\'assistenza se restano aperti.';
  }

  @override
  String merchantDeliveryPolicyOpenGroupsOwnStore(int groupCount) {
    return 'Questo negozio fa parte di $groupCount gruppi di checkout aperti, tutti relativi solo a questo negozio. Attendi che terminino prima di cambiare il tipo di evasione, oppure contatta l\'assistenza se restano aperti.';
  }

  @override
  String merchantDeliveryPolicyRange(String min, String max) {
    return 'Inserisci $min a $max';
  }

  @override
  String get merchantDeliveryPolicyMinutes => 'min.';

  @override
  String get merchantDeliveryPolicyReasonOptional => 'Facoltativo';

  @override
  String get cancel => 'Annulla';

  @override
  String get delete => 'Elimina';

  @override
  String get edit => 'Modifica';

  @override
  String get submit => 'Invia';

  @override
  String get loading => 'Caricamento...';

  @override
  String get error => 'Errore';

  @override
  String get success => 'Successo';

  @override
  String get noData => 'Nessun dato disponibile';

  @override
  String get retry => 'Riprova';

  @override
  String get confirm => 'Conferma';

  @override
  String get yes => 'Sì';

  @override
  String get no => 'No';

  @override
  String get ok => 'OK';

  @override
  String get appName => 'Delwaqty';

  @override
  String get share => 'Condividi';

  @override
  String get appNameAr => 'دلوقتي';

  @override
  String get splashTagline => 'Ogni esigenza. Un\'app.';

  @override
  String get splashTaglineAlt => 'Every need. One app.';

  @override
  String get egyptStatementLead => 'Egitto.';

  @override
  String get egyptStatementBody => 'Fa sempre avanzare il mondo.';

  @override
  String get egyptStatementLeadAlt => 'Egypt.';

  @override
  String get egyptStatementBodyAlt => 'Always moving the world forward.';

  @override
  String get madeInEgypt => 'Prodotto in Egitto';

  @override
  String get madeInEgyptAlt => 'Made in Egypt 🇪🇬';

  @override
  String get splashLoading => 'Preparare la tua esperienza...';

  @override
  String get onboardingNext => 'Avanti';

  @override
  String get onboardingSkip => 'Salta!';

  @override
  String get onboardingDone => 'Iniziare';

  @override
  String get onboardingTitle1 => 'Tutte le tue esigenze... in un\'app';

  @override
  String get onboardingDesc1 =>
      'Ordina cibo, servizi di libro e negozio online da negozi vicino a te. Tutto quello di cui hai bisogno, a portata di mano.';

  @override
  String get onboardingTitle2 => 'Ordinare cibo';

  @override
  String get onboardingDesc2 =>
      'Sfoglia i ristoranti, esplora i menu, personalizza il tuo pasto, e portalo consegnato velocemente alla tua porta.';

  @override
  String get onboardingTitle3 => 'Servizi di prenotazione';

  @override
  String get onboardingDesc3 =>
      'Pulizia, elettricista, idraulico, riparazione AC — prenota professionisti affidabili in pochi secondi.';

  @override
  String get onboardingTitle4 => 'Traccia il tuo ordine';

  @override
  String get onboardingDesc4 =>
      'Inseguimento in tempo reale, mappa dal vivo, driver ETA e notifiche istantanee per ogni ordine.';

  @override
  String get onboardingTitle5 => 'Iniziare';

  @override
  String get onboardingDesc5 =>
      'Tutto ruota intorno Delwaqty. La tua super app per la vita quotidiana.';

  @override
  String get welcomeTitle => 'Benvenuti a Delwaqty';

  @override
  String get welcomeSubtitle => 'Ordine. Negozio. Tutto in Delwaqty.';

  @override
  String get welcomeLoginButton => 'Ho già un account';

  @override
  String get welcomeRegisterButton => 'Creare un nuovo account';

  @override
  String get welcomeGuestButton => 'Continuare come ospite';

  @override
  String get fullName => 'Nome completo';

  @override
  String get confirmPassword => 'Confermare la password';

  @override
  String get alreadyHaveAccount => 'Hai gia\' un account?';

  @override
  String get dontHaveAccount => 'Non hai un account?';

  @override
  String get resetEmailSent =>
      'La tua password è stata modificata. Puoi iscriverti ora.';

  @override
  String get resetEmailHint =>
      'Inserisci il tuo numero di telefono e verificalo tramite WhatsApp, quindi scegli una nuova password.';

  @override
  String get backToLogin => 'Torna all’accesso';

  @override
  String get noConnection => 'Nessun collegamento internet';

  @override
  String get connectionRestored => 'Collegamento internet restaurato';

  @override
  String get continueAsGuest => 'Continuare come ospite';

  @override
  String get getStarted => 'Iniziare';

  @override
  String get appearance => 'Aspetto';

  @override
  String get notifications => 'Notifiche';

  @override
  String get rewards => 'Ricompense';

  @override
  String get rewardsHint => 'Compense di compleanno e anniversario';

  @override
  String get noRewards => 'Ancora nessuna ricompensa';

  @override
  String get noRewardsMessage =>
      'I premi sono concessi per il tuo compleanno e per l\'anniversario del tuo account.';

  @override
  String get rewardBirthday => 'Compleanno di compleanno';

  @override
  String get rewardAnniversary => 'Ricompenso anniversario';

  @override
  String rewardPeriodBirthday(int year) {
    return 'Regalo di compleanno per $year';
  }

  @override
  String rewardPeriodAnniversary(int years) {
    return 'Con noi per $years anni';
  }

  @override
  String get rewardStatusGranted => 'Sovvenzione';

  @override
  String get rewardStatusClaimed => 'Pregiudiziale';

  @override
  String get rewardStatusExpired => 'Scadenza';

  @override
  String get benefitNone => 'Grazie regalo';

  @override
  String get benefitCoupon => 'Coupon';

  @override
  String get benefitPromoCode => 'Codice Promozionale';

  @override
  String get benefitOffer => 'Offerta';

  @override
  String get benefitCodeCopy => 'Codice Promozionale';

  @override
  String get benefitFreeDelivery => 'Consegna gratuita';

  @override
  String get back => 'Indietro';

  @override
  String get requiredField => 'Obbligo';

  @override
  String get search => 'Cerca';

  @override
  String get searchHint => 'Cerca...';

  @override
  String get searchNoResults => 'Nessun risultato trovato';

  @override
  String get searchNoResultsMessage =>
      'Prova un termine di ricerca diverso o sfoglia le categorie.';

  @override
  String get sortBy => 'Ordina per';

  @override
  String get sortByDistance => 'Distanza';

  @override
  String get sortByRating => 'Valutazione';

  @override
  String get sortByPrice => 'Prezzo';

  @override
  String get popular => 'Popolari';

  @override
  String get restaurants => 'Ristoranti';

  @override
  String get grocery => 'Alimentari';

  @override
  String get supermarket => 'Supermercato';

  @override
  String get fruits => 'Frutta e verdura';

  @override
  String get meat => 'Carni e pollame';

  @override
  String get seafood => 'Frutti di mare';

  @override
  String get bakery => 'Panificio';

  @override
  String get sweets => 'Dolci e dessert';

  @override
  String get flowers => 'Fiori e regali';

  @override
  String get clothing => 'Abbigliamento';

  @override
  String get shoes => 'Scarpe sportive';

  @override
  String get electronics => 'Elettronica';

  @override
  String get mobile => 'Telefoni cellulari';

  @override
  String get furniture => 'Mobili per mobili';

  @override
  String get fashion => 'Moda';

  @override
  String get appliances => 'Home Appliativi';

  @override
  String get homeServices => 'Home Servizi';

  @override
  String get cafe => 'Caffè e bevande';

  @override
  String get petShop => 'Negozi di animali domestici';

  @override
  String get fitness => 'Fitness e palestre';

  @override
  String get gas => 'Stazioni di gas';

  @override
  String get carwash => 'Lavaggio auto';

  @override
  String get delivery => 'Consegna';

  @override
  String get offers => 'Offerte';

  @override
  String get recommended => 'Consigliato';

  @override
  String get nearby => 'Nelle vicinanze';

  @override
  String get recentOrders => 'Ordini recenti';

  @override
  String get viewAll => 'Vedi tutto';

  @override
  String get mainCategories => 'Categorie principali';

  @override
  String get discoverNearby => 'Scoprire intorno a te';

  @override
  String get homeHeadline => 'Delwaqty . tutto ciò di cui hai bisogno';

  @override
  String get homeHeadlineSub => 'Ristoranti • negozi • servizi .. e più';

  @override
  String get discoverBest => 'Scopri il meglio';

  @override
  String get nearbySubtitle => 'Le migliori opzioni vicino alla tua posizione';

  @override
  String get closest => 'Più vicino';

  @override
  String get topRated => 'Più votati';

  @override
  String get egyptStatementTitle => 'Egitto';

  @override
  String get egyptStatementTagline => 'Sempre in movimento per il mondo';

  @override
  String get greetingSubtitle =>
      'Sempre con te... tutte le tue esigenze in un unico luogo';

  @override
  String get addToCart => 'Aggiungi al carrello';

  @override
  String get cart => 'Carrello';

  @override
  String get checkout => 'Vai alla cassa';

  @override
  String get placeOrder => 'Ordine di Luogo';

  @override
  String get orderPlaced => 'Ordine posto!';

  @override
  String get orderTracking => 'Tracciamento dell\'ordine';

  @override
  String get orderHistory => 'Storia dell\'ordine';

  @override
  String get myOrders => 'I miei ordini';

  @override
  String get deliveryAddress => 'Indirizzo di consegna';

  @override
  String get paymentMethod => 'Metodo di pagamento';

  @override
  String get orderSummary => 'Sommario dell\'ordine';

  @override
  String get subtotal => 'Totale parziale';

  @override
  String get deliveryFee => 'Costo di consegna';

  @override
  String get tax => 'Tassa fiscale';

  @override
  String get total => 'Totale';

  @override
  String get estimatedTime => 'Tempo stimato';

  @override
  String get estimatedArrival => 'Arrivo stimato';

  @override
  String get minutes => 'min.';

  @override
  String get orderStatus => 'Stato dell\'ordine';

  @override
  String get deliveryStatus => 'Stato di consegna';

  @override
  String get driverAssignedPending => 'Autista sarà assegnato presto';

  @override
  String get driverSearchRetried => 'Ricerca di un autista di nuovo';

  @override
  String get dispatchStuckMessage =>
      'Nessun autista ha ancora accettato. Assicurarsi di avere una connessione internet e riprovare.';

  @override
  String get deliveryAddressNotFound =>
      'Non ho trovato questo indirizzo. Si prega di inserire un indirizzo più specifico.';

  @override
  String get loginRequired => 'Accedi prima';

  @override
  String get thisDevice => 'Questo dispositivo';

  @override
  String get accountDeletionInfo =>
      'Hai effettuato l\'uscita. Se l\'eliminazione dell\'account non va a buon fine, scrivici a delwaqty.app@gmail.com';

  @override
  String get emptyCart => 'Il tuo carrello è vuoto';

  @override
  String get emptyCartMessage =>
      'Aggiungi articoli da ristoranti e negozi per iniziare.';

  @override
  String get clearCart => 'Carrozzeria trasparente';

  @override
  String get browseMerchants => 'Sfoglia i prodotti';

  @override
  String get proceedToCheckout => 'Procedere al Checkout';

  @override
  String get noOrders => 'Nessun ordine ancora';

  @override
  String get noOrdersMessage => 'La cronologia degli ordini apparirà qui.';

  @override
  String get categoriesTitle => 'Categorie';

  @override
  String get workingHours => 'Ore lavorative';

  @override
  String get deliveryTime => 'Tempi di consegna';

  @override
  String get rating => 'Valutazione';

  @override
  String get reviews => 'Recensioni';

  @override
  String get menu => 'Menu';

  @override
  String get details => 'Dettagli';

  @override
  String get gallery => 'Galleria';

  @override
  String get offersTab => 'Offerte';

  @override
  String get branches => 'Filiali';

  @override
  String get addBranch => 'Aggiungi Branch';

  @override
  String get branchName => 'Nome del ramo';

  @override
  String get phone => 'Telefono';

  @override
  String get address => 'Indirizzo';

  @override
  String get selectBranch => 'Seleziona Branch';

  @override
  String get applyCoupon => 'Applicare Coupon';

  @override
  String get couponCode => 'Codice Coupon';

  @override
  String get removeCoupon => 'Rimuovere Coupon';

  @override
  String get couponApplied => 'Coupon applicato!';

  @override
  String get couponInvalid => 'Codice coupon non valido';

  @override
  String get quantity => 'Quantità';

  @override
  String get specialInstructions => 'Istruzioni speciali';

  @override
  String get specialInstructionsHint => 'Eventuali allergie o preferenze?';

  @override
  String get orderConfirmed => 'Ordine confermato';

  @override
  String get orderConfirmedMessage =>
      'Il vostro ordine è stato confermato e il commerciante lo sta preparando.';

  @override
  String get preparing => 'Preparazione';

  @override
  String get ready => 'Pronti';

  @override
  String get outForDelivery => 'Fuori per la consegna';

  @override
  String get delivered => 'Consegnato';

  @override
  String get cancelled => 'Annullato';

  @override
  String get rateOrder => 'Tasso d\'ordine';

  @override
  String get reorder => 'Riordina';

  @override
  String get callDriver => 'Chiama il conducente';

  @override
  String get chatDriver => 'Parlare con il driver';

  @override
  String get shareLocation => 'Condividi';

  @override
  String get thankYou => 'Grazie!';

  @override
  String get orderSuccessMessage =>
      'Il tuo ordine è stato effettuato. Puoi seguirlo in tempo reale.';

  @override
  String get backToHome => 'Torna a casa';

  @override
  String get trackYourOrder => 'Traccia il tuo ordine';

  @override
  String get itemAddedToCart => 'Articolo aggiunto al carrello';

  @override
  String get viewCart => 'Vedi il carrello';

  @override
  String get selectDeliveryAddress => 'Indirizzo di consegna';

  @override
  String get addNewAddress => 'Aggiungi nuovo indirizzo';

  @override
  String get addressLabel => 'Etichetta (ad es. Home)';

  @override
  String get addressLocationRequired =>
      'Scegli la posizione sulla mappa per salvare questo indirizzo.';

  @override
  String get addressSaved => 'Indirizzo salvato.';

  @override
  String get savedAddresses => 'Indirizzi salvati';

  @override
  String get myAddresses => 'I miei indirizzi';

  @override
  String get addAddress => 'Aggiungi l\'indirizzo';

  @override
  String get addressLabelHint => 'Nome (Casa, Lavoro...)';

  @override
  String get setAsDefaultAddress => 'Impostare come predefinito';

  @override
  String get defaultAddressBadge => 'Predefinito';

  @override
  String get deleteAddressConfirm => 'Eliminare questo indirizzo salvato?';

  @override
  String get addressDeleted => 'Indirizzo cancellato';

  @override
  String get addressUpdated => 'Indirizzo aggiornato';

  @override
  String get noSavedAddresses => 'Nessun indirizzo salvato';

  @override
  String get addressLine1 => 'Indirizzo Linea 1';

  @override
  String get addressLine2 => 'Indirizzo Linea 2';

  @override
  String get city => 'Città';

  @override
  String get postalCode => 'Codice Postale';

  @override
  String get cashOnDelivery => 'Pagamento alla consegna';

  @override
  String get cashOnDeliveryHint => 'Collezionato dal corriere alla consegna';

  @override
  String get totalIncludesDelivery => 'Totale, consegna inclusa';

  @override
  String get creditCard => 'Carta di credito';

  @override
  String get digitalWallet => 'Portafoglio digitale';

  @override
  String get selectPaymentMethod => 'Selezionare il metodo di pagamento';

  @override
  String get apply => 'Applica';

  @override
  String get orderDetails => 'Dettagli ordine';

  @override
  String get orderTimeline => 'Ordine Timeline';

  @override
  String itemCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count articoli',
      one: '$count articolo',
      zero: 'Nessun articolo',
    );
    return '$_temp0';
  }

  @override
  String get itemCountOther => 'Articolo';

  @override
  String get egp => 'EGP';

  @override
  String get provTabCashier => 'Cassa';

  @override
  String get provTabMenu => 'Menu';

  @override
  String get provManageMenu => 'Gestisci menu';

  @override
  String get provTabItems => 'Articoli';

  @override
  String get provManageItems => 'Gestire gli elementi';

  @override
  String get provTabTableBookings => 'Prenotazioni della tabella';

  @override
  String get provTabJobs => 'Lavori';

  @override
  String get provServiceRequests => 'Richiesta di assistenza';

  @override
  String get provTabLessonRequests => 'Richieste di lezione';

  @override
  String get provTabAppointments => 'Nomine';

  @override
  String get provTabMyServices => 'I miei servizi';

  @override
  String get provTabMyLessons => 'Le mie lezioni';

  @override
  String get provMyServicesPrices => 'I miei servizi e prezzi';

  @override
  String get provMyLessonsPrices => 'Le mie lezioni e prezzi';

  @override
  String get provPricesAdminManaged =>
      'I prezzi sono fissati dal team di amministrazione. Contattare il supporto per cambiarli.';

  @override
  String get provEmptyServices =>
      'Nessun servizio è ancora registrato sul tuo account';

  @override
  String get provEmptyLessons =>
      'Non sono ancora registrate lezioni sul tuo account';

  @override
  String get provHourlyRate => 'Tasso orario';

  @override
  String get provFixedPrice => 'Prezzo fisso';

  @override
  String get provPriceNotSet => 'Prezzo non fissato da admin';

  @override
  String get searchRestaurants => 'Ricerca di ristoranti...';

  @override
  String get searchProducts => 'Cerca prodotti...';

  @override
  String get filters => 'Filtri';

  @override
  String get openNow => 'Aperto ora';

  @override
  String get priceRange => 'Gamma di prezzo';

  @override
  String get freeDelivery => 'Consegna gratuita';

  @override
  String get minOrder => 'Min.';

  @override
  String addMoreToReachMinOrder(String amount, String currency) {
    return 'Aggiungi $amount $currency più per raggiungere l\'ordine minimo';
  }

  @override
  String get highestRated => 'Più alto tasso';

  @override
  String get discount => 'Sconto';

  @override
  String get enterCouponCode => 'Inserisci il codice coupon';

  @override
  String get resolved => 'Risolto';

  @override
  String get pending => 'In attesa';

  @override
  String get confirmed => 'Confermato';

  @override
  String get pickedUp => 'Preso in su';

  @override
  String get inTransit => 'In transito';

  @override
  String get onboardingTitle6 => 'Negozio Online';

  @override
  String get onboardingDesc6 =>
      'Dalla spesa all\'elettronica, alla moda ai mobili — negozio da centinaia di negozi e ottenere consegna veloce.';

  @override
  String get loginWithGoogle => 'Continua con Google';

  @override
  String get loginWithApple => 'Continuare con Apple';

  @override
  String get loginWithFacebook => 'Continua con Facebook';

  @override
  String get loginWithPhone => 'Continuare con il telefono';

  @override
  String get orContinueWith => 'O continuare con';

  @override
  String get agreementPrefix => 'Continuando, accetti il nostro ';

  @override
  String get termsOfService => 'Termini di servizio';

  @override
  String get and => ' e ';

  @override
  String get privacyPolicy => 'Informativa sulla privacy';

  @override
  String get superAppTagline => 'La tua super app quotidiana';

  @override
  String get allServicesInOneApp => 'Tutti i servizi in una sola app';

  @override
  String get fastDelivery => 'Consegna veloce';

  @override
  String get fastDeliveryDesc =>
      'Ricevi i tuoi ordini consegnati in pochi minuti';

  @override
  String get trustedMerchants => 'Venditori fidati';

  @override
  String get trustedMerchantsDesc => 'Solo negozi verificati e top-rated';

  @override
  String get liveTracking => 'Tracciamento dal vivo';

  @override
  String get liveTrackingDesc => 'Traccia i tuoi ordini in tempo reale';

  @override
  String get guestMode => 'Modalità degli ospiti';

  @override
  String get guestModeHint =>
      'Accedi per accedere agli ordini, ai preferiti e al profilo.';

  @override
  String get noResults => 'Nessun risultato trovato';

  @override
  String get errorLoading =>
      'Qualcosa e\' andato storto. Per favore riprovate.';

  @override
  String get nearbyEmptyHint =>
      'Nessun mercante trovato nelle vicinanze. Provi ad espandere la tua ricerca.';

  @override
  String get nearbyServiceEmptyHint =>
      'Nessun fornitore di servizi nelle vicinanze. Prova ad ampliare la ricerca.';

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
      'Non molti posti vicino, quindi questi sono i più vicini.';

  @override
  String get checkYourEmail => 'Controlla la tua email';

  @override
  String emailConfirmationSent(Object email) {
    return 'Abbiamo inviato un link di conferma a $email. Si prega di controllare la casella di posta e fare clic sul link per attivare il tuo account.';
  }

  @override
  String get goToLogin => 'Vai all’accesso';

  @override
  String get admin => 'Admin';

  @override
  String get discover => 'Scopri di più';

  @override
  String get searchMerchantsProducts => 'Cerca commercianti, prodotti...';

  @override
  String get all => 'Tutti';

  @override
  String get featured => 'In primo piano';

  @override
  String get allMerchants => 'Tutti i Venditori';

  @override
  String get noMerchantsFound => 'Nessun mercante trovato';

  @override
  String get open => 'Apri';

  @override
  String get closed => 'Chiuso';

  @override
  String get markAllRead => 'Mark tutte le letture';

  @override
  String get noNotifications => 'Nessuna notifica';

  @override
  String get noNotificationsMessage =>
      'Siete tutti in trappola! Le nuove notifiche verranno visualizzate qui.';

  @override
  String get totalUsers => 'Totale utenti';

  @override
  String get totalMerchants => 'Venditori';

  @override
  String get totalOrders => 'Ordini totali';

  @override
  String get revenue => 'Entrate';

  @override
  String get activeDrivers => 'Driver attivi';

  @override
  String get recentActivity => 'Attività recenti';

  @override
  String get noDataAvailable => 'Nessun dato disponibile';

  @override
  String get noRecentActivity => 'Nessuna attività recente';

  @override
  String get errorLoadingMetrics => 'metriche di caricamento degli errori';

  @override
  String get errorLoadingActivity => 'Attività di carico di errore';

  @override
  String get userManagement => 'Gestione utente';

  @override
  String get searchUsers => 'Cerca utenti...';

  @override
  String get addUser => 'Aggiungi utente Admin';

  @override
  String get noUsersFound => 'Nessun utente trovato';

  @override
  String get activate => 'Attivare';

  @override
  String get suspend => 'Sospendere';

  @override
  String get role => 'Ruolo';

  @override
  String get create => 'Creare';

  @override
  String get orderManagement => 'Gestione degli ordini';

  @override
  String get searchOrders => 'Ordini di ricerca...';

  @override
  String get filterOrders => 'Filtro ordini';

  @override
  String get noOrdersFound => 'Nessun ordine trovato';

  @override
  String get noOrdersFoundHint => 'Nuovi ordini verranno qui.';

  @override
  String get markInTransit => 'Segna in transito';

  @override
  String get markDelivered => 'Mark Consegnato';

  @override
  String get cancelOrder => 'Annulla l\'ordine';

  @override
  String get merchantManagement => 'Gestione dei Venditori';

  @override
  String get searchMerchantsAdmin => 'Cerca i commercianti...';

  @override
  String get noMerchantsAdmin => 'Nessun mercante trovato';

  @override
  String get filter => 'Fissaggio';

  @override
  String get verify => 'Verifica';

  @override
  String get setPending => 'Imposta in attesa';

  @override
  String get platformSettings => 'Impostazioni della piattaforma';

  @override
  String get generalSettings => 'Impostazioni generali';

  @override
  String get supportEmail => 'Email di supporto';

  @override
  String get maxDriversPerZone => 'Max Drivers per Zona';

  @override
  String get defaultDeliveryRadiusKm =>
      'Raggio di consegna max predefinito (km)';

  @override
  String get maintenanceMode => 'Modalità di manutenzione';

  @override
  String get maintenanceModeDesc => 'Temporaneamente disabilitare l\'app';

  @override
  String get saveSettings => 'Salvare le impostazioni';

  @override
  String get settingsSaved => 'Impostazioni salvate';

  @override
  String get settingsFailed => 'Non riuscito a salvare le impostazioni';

  @override
  String get account => 'Account';

  @override
  String get privacySecurity => 'Privacy e sicurezza';

  @override
  String get helpCenter => 'Centro assistenza';

  @override
  String get about => 'Informazioni';

  @override
  String get version => 'Versione 1.0.0';

  @override
  String get legal => 'Legale';

  @override
  String get verified => 'Verificato';

  @override
  String get riyadhSaudiArabia => 'Riyadh, Arabia Saudita';

  @override
  String get searchingForLocation => 'Ricerca di posizione...';

  @override
  String get locationUnavailable => 'Posizione non disponibile';

  @override
  String get dineIn => 'Condividi su Google';

  @override
  String get takeaway => 'Assaggi';

  @override
  String get reserveATable => 'Prenota un tavolo';

  @override
  String get noBranches => 'Nessun ramo disponibile';

  @override
  String get primaryBranch => 'Principale';

  @override
  String get distanceAway => 'di distanza';

  @override
  String get km => 'km';

  @override
  String get prepTime => 'Tempo di preparazione';

  @override
  String avgPrepTime(Object minutes) {
    return 'Media $minutes min';
  }

  @override
  String opensAt(Object time) {
    return 'Apre a $time';
  }

  @override
  String closesAt(Object time) {
    return 'Chiude a $time';
  }

  @override
  String get closedToday => 'Chiuso oggi';

  @override
  String get openToday => 'Aperto oggi';

  @override
  String get selectDate => 'Seleziona la data';

  @override
  String get selectTime => 'Selezionare il tempo';

  @override
  String get partySize => 'Dimensione del partito';

  @override
  String get guests => 'ospiti';

  @override
  String get availableSlots => 'Fessure disponibili';

  @override
  String get noSlotsAvailable => 'Nessuna slot disponibile per questa data';

  @override
  String get confirmReservation => 'Conferma della prenotazione';

  @override
  String get reservationConfirmed => 'Prenotazione Confermata!';

  @override
  String get reservationPending => 'Prestiti di prenotazione';

  @override
  String get reservationCancelled => 'Prenotazione cancellata';

  @override
  String get cancelReservation => 'Annulla prenotazione';

  @override
  String get modifyReservation => 'Modificare la prenotazione';

  @override
  String get specialRequests => 'Richieste speciali';

  @override
  String get specialRequestsHint =>
      'Qualche esigenza alimentare o preferenze per i posti a sedere?';

  @override
  String get duration => 'Durata';

  @override
  String minutesValue(Object value) {
    return '$value min.';
  }

  @override
  String get myReservations => 'Le mie prenotazioni';

  @override
  String get noReservations => 'Nessuna prenotazione';

  @override
  String get noReservationsMessage =>
      'Prenota un tavolo al tuo ristorante preferito.';

  @override
  String get upcomingReservations => 'Prossimo';

  @override
  String get pastReservations => 'Passato';

  @override
  String get activeOffers => 'Offerte attive';

  @override
  String get noOffersAvailable => 'Nessuna offerta disponibile';

  @override
  String validUntil(Object date) {
    return 'Valido fino a quando $date';
  }

  @override
  String minOrderRequired(Object amount, Object currency) {
    return 'Min. ordine $amount $currency';
  }

  @override
  String get useOffer => 'Utilizzo dell\'offerta';

  @override
  String get offerExpired => 'L\'offerta scaduta';

  @override
  String get automaticOffers => 'Offerte auto-applied';

  @override
  String percentageOff(Object value) {
    return '$value% di sconto';
  }

  @override
  String fixedOff(Object amount, Object currency) {
    return '$amount $currency di sconto';
  }

  @override
  String get deliveryZones => 'Zone di consegna';

  @override
  String get deliveryAvailableFeeAtCheckout =>
      'La consegna è disponibile per questo negozio — la tassa di consegna e il tempo sono mostrati al momento del checkout';

  @override
  String get deliversTo => 'Forniture a';

  @override
  String zoneDeliveryFee(Object currency, Object fee) {
    return 'Consegna: $fee $currency';
  }

  @override
  String zoneMinOrder(Object amount, Object currency) {
    return 'Min. ordine: $amount $currency';
  }

  @override
  String estimatedDeliveryTime(Object minutes) {
    return '~$minutes min.';
  }

  @override
  String get chooseOptions => 'Scegli le opzioni';

  @override
  String get requiredOption => 'Obbligo';

  @override
  String get optionalOption => 'Facoltativo';

  @override
  String get selectOne => 'Seleziona uno';

  @override
  String selectUpTo(Object count) {
    return 'Seleziona fino a $count';
  }

  @override
  String additionalCost(Object amount, Object currency) {
    return '+$amount $currency';
  }

  @override
  String get searchMenu => 'Menu di ricerca...';

  @override
  String get noProductsInCategory => 'Nessun articolo in questa categoria';

  @override
  String get popularItems => 'Articoli popolari';

  @override
  String get mostRequested => 'Più richiesto';

  @override
  String get allCategories => 'Tutti';

  @override
  String get outOfStock => 'Esaurito';

  @override
  String get inStock => 'In magazzino';

  @override
  String get writeReview => 'Scrivi una recensione';

  @override
  String get ratingBreakdown => 'Ripartizione della valutazione';

  @override
  String ratingBreakdownIncludesProducts(Object count) {
    return 'Include le recensioni del ristorante e dei prodotti ($count)';
  }

  @override
  String basedOnReviews(Object count) {
    return 'Sulla base di $count recensioni';
  }

  @override
  String get noReviewsYet => 'Nessuna recensione';

  @override
  String get noComment => 'Nessun commento';

  @override
  String get beTheFirst => 'Siate il primo a recensire!';

  @override
  String get yourRating => 'La tua valutazione';

  @override
  String get yourReview => 'La tua recensione';

  @override
  String get submitReview => 'Scrivi recensione';

  @override
  String get reviewAlreadySubmitted => 'Hai gia\' recensito questo ordine.';

  @override
  String get reviewSubmitted => 'Recensione inserita! Grazie.';

  @override
  String get reviewNeedsDeliveredOrder =>
      'Puoi votare questo negozio dopo aver ricevuto il tuo primo ordine da esso.';

  @override
  String get reviewAlreadyRatedStore => 'Hai gia\' valutato questo negozio.';

  @override
  String get serviceReviewNeedsCompletedBooking =>
      'È possibile votare questo servizio dopo la prima prenotazione è completata.';

  @override
  String get selectBranchFirst => 'Si prega di selezionare un ramo prima';

  @override
  String get today => 'Oggi';

  @override
  String get tomorrow => 'Domani';

  @override
  String get fullMenu => 'Menu completo';

  @override
  String get viewFullMenu => 'Visualizza menu completo';

  @override
  String get allOffers => 'Tutte le offerte';

  @override
  String get allReviews => 'Tutti i commenti';

  @override
  String get contactInfo => 'Informazioni di contatto';

  @override
  String get directions => 'Indicazioni';

  @override
  String get shareRestaurant => 'Condividi su Twitter';

  @override
  String get reportRestaurant => 'Relazione';

  @override
  String get merchantDashboard => 'Dashboard';

  @override
  String get overview => 'Panoramica';

  @override
  String get days => 'giorni';

  @override
  String get analytics => 'Analisi';

  @override
  String get quickActions => 'Azioni rapide';

  @override
  String get todayOrders => 'Ordini di oggi';

  @override
  String get viewOrders => 'Visualizza gli ordini';

  @override
  String get manageProducts => 'Gestione dei prodotti';

  @override
  String get createOffer => 'Creare un\'offerta';

  @override
  String get manageOffers => 'Gestire le offerte';

  @override
  String get yourOffers => 'Le tue offerte';

  @override
  String get addOffer => 'Aggiungi l\'offerta';

  @override
  String get editOffer => 'Modifica offerta';

  @override
  String get deleteOffer => 'Eliminare l\'offerta';

  @override
  String get offerTitle => 'Titolo dell\'offerta';

  @override
  String get enterOfferTitle => 'Inserisci il titolo dell\'offerta';

  @override
  String get offerDescription => 'Descrizione (opzionale)';

  @override
  String get enterOfferDescription => 'Inserisci la descrizione dell\'offerta';

  @override
  String get discountType => 'Tipo di sconto';

  @override
  String get percentage => 'Percentuale';

  @override
  String get fixedAmount => 'Importo fisso';

  @override
  String get discountValue => 'Valore di sconto';

  @override
  String get enterDiscountValue => 'Inserisci il valore di sconto';

  @override
  String get minimumOrder => 'Min. ordine';

  @override
  String get enterMinimumOrder => 'Inserisci l\'importo minimo dell\'ordine';

  @override
  String get maximumDiscount => 'Sconto massimo (opzionale)';

  @override
  String get enterMaximumDiscount => 'Inserire lo sconto massimo';

  @override
  String get startDate => 'Data di inizio';

  @override
  String get endDate => 'Data di fine';

  @override
  String get activateOffer => 'Attiva l\'offerta';

  @override
  String get deactivateOffer => 'Disattivare l\'offerta';

  @override
  String get confirmDeleteOffer =>
      'Sei sicuro di voler eliminare questa offerta?';

  @override
  String get offerCreated => 'Offerta creata con successo';

  @override
  String get offerUpdated => 'Offerta aggiornata con successo';

  @override
  String get offerDeleted => 'Offerta eliminata con successo';

  @override
  String get noOffersYet => 'Nessuna offerta ancora';

  @override
  String get noOffersMessage =>
      'Crea la tua prima offerta per attirare i clienti';

  @override
  String get searchOffers => 'Cerca offerte...';

  @override
  String get orders => 'Ordini';

  @override
  String get accepted => 'Accettato';

  @override
  String get customer => 'Cliente';

  @override
  String get accept => 'Accetta';

  @override
  String get reject => 'Rifiuta';

  @override
  String get startPreparing => 'Iniziare a preparare';

  @override
  String get markReady => 'Mark pronto';

  @override
  String get editProduct => 'Modifica del prodotto';

  @override
  String get addProduct => 'Aggiungi il prodotto';

  @override
  String get productPrice => 'Prezzo';

  @override
  String get comparePrice => 'Prezzo vecchio (compare-at)';

  @override
  String get productDescription => 'Designazione';

  @override
  String get productCategory => 'Categoria';

  @override
  String get productStock => 'Quantità di riserva';

  @override
  String get productAvailable => 'Disponibile per i clienti';

  @override
  String get productImageUrl => 'URL immagine (opzionale)';

  @override
  String get saveProduct => 'Salvare il prodotto';

  @override
  String get productSaved => 'Prodotto salvato';

  @override
  String get productSaveFailed => 'Salva fallito, riprovare';

  @override
  String get saveChanges => 'Salvare le modifiche';

  @override
  String get invalidImageUrl => 'URL dell\'immagine non valida';

  @override
  String get addProductImage => 'Aggiungi l\'immagine del prodotto';

  @override
  String get productName => 'Nome del prodotto';

  @override
  String get enterProductName => 'Inserisci il nome del prodotto';

  @override
  String get fieldRequired => 'Questo campo è richiesto';

  @override
  String get description => 'Designazione';

  @override
  String get enterDescription => 'Inserisci la descrizione';

  @override
  String get price => 'Prezzo';

  @override
  String get invalidPrice => 'Inserisci un prezzo valido';

  @override
  String get category => 'Categoria';

  @override
  String get enterCategory => 'Inserisci la categoria';

  @override
  String get imageUrl => 'URL dell\'immagine';

  @override
  String get available => 'Disponibile';

  @override
  String get unavailable => 'Non disponibile';

  @override
  String get productAvailableHint => 'Toggle disponibilità del prodotto';

  @override
  String get featuredProductHint => 'Mostra questo prodotto sulla home page';

  @override
  String get productUpdated => 'Prodotto aggiornato con successo';

  @override
  String get productCreated => 'Prodotto creato con successo';

  @override
  String get noProductsFound => 'Nessun prodotto trovato';

  @override
  String get noResultsFound => 'Nessun risultato trovato';

  @override
  String get deleteProduct => 'Eliminare il prodotto';

  @override
  String get areYouSureYouWantToDelete => 'Sei sicuro di voler eliminare';

  @override
  String get areYouSureYouWantToLogout => 'Sei sicuro di voler uscire?';

  @override
  String get productDeleted => 'Prodotto cancellato';

  @override
  String get reservationDetails => 'Informazioni sulla prenotazione';

  @override
  String partyOf(Object count) {
    return 'Partito di $count';
  }

  @override
  String atTime(Object time) {
    return 'alle $time';
  }

  @override
  String onDate(Object date) {
    return 'su $date';
  }

  @override
  String table(Object number) {
    return 'Tabella $number';
  }

  @override
  String get seatInfo => 'Informazioni sul soggiorno';

  @override
  String get noItems => 'Nessun articolo';

  @override
  String get addItem => 'Aggiungi l\'articolo';

  @override
  String get removeItem => 'Rimuovi';

  @override
  String maxQuantity(Object quantity) {
    return 'Max. $quantity';
  }

  @override
  String minQuantity(Object quantity) {
    return 'Min. $quantity';
  }

  @override
  String get monday => 'Lunedì';

  @override
  String get tuesday => 'Martedì';

  @override
  String get wednesday => 'Mercoledì';

  @override
  String get thursday => 'Giovedì';

  @override
  String get friday => 'Venerdì';

  @override
  String get saturday => 'Sabato';

  @override
  String get sunday => 'Domenica';

  @override
  String get tryDifferentDate =>
      'Prova una data diversa o la dimensione del partito.';

  @override
  String get perGuest => 'per ospite';

  @override
  String get myFavorites => 'I miei preferiti';

  @override
  String get favoriteMerchants => 'Venditori';

  @override
  String get favoriteProviders => 'Fornitori (servizi)';

  @override
  String get favoriteProducts => 'Prodotti';

  @override
  String get noFavorites => 'Nessun favorito ancora';

  @override
  String get noFavoritesMessage =>
      'Tocca l\'icona del cuore su un negozio o un prodotto per salvarlo qui.';

  @override
  String get noFavoriteProvidersMessage =>
      'Toccare il cuore su qualsiasi commerciante per salvarlo qui.';

  @override
  String get noFavoriteMerchantsMessage =>
      'Toccare il cuore su qualsiasi negozio per salvarlo qui.';

  @override
  String get noFavoriteProductsMessage =>
      'Toccare il cuore su qualsiasi prodotto per salvarlo qui.';

  @override
  String get addedToFavorites => 'Aggiunto ai preferiti';

  @override
  String get removedFromFavorites => 'Rimuovi dai preferiti';

  @override
  String get favoritesTab => 'Preferiti';

  @override
  String get noGalleryImages => 'Nessuna galleria immagini ancora disponibili.';

  @override
  String get addOns => 'Extra';

  @override
  String get orderCompletedTitle => 'Ordine posto!';

  @override
  String get orderCompletedMessage =>
      'Il vostro ordine è stato effettuato con successo. Puoi rintracciarlo in tempo reale.';

  @override
  String estimatedArrivalTime(Object minutes) {
    return 'Arrivo previsto: $minutes min';
  }

  @override
  String get glassCardLabel => 'Carta di vetro';

  @override
  String get skeletonLoading => 'Caricamento...';

  @override
  String get menuCategories => 'Categorie';

  @override
  String get popularFirst => 'Popolari Primo';

  @override
  String get priceLowToHigh => 'Prezzo: da basso a alto';

  @override
  String get priceHighToLow => 'Prezzo: da alto a basso';

  @override
  String get filterByCategory => 'Filtra per categoria';

  @override
  String itemAddedToCartSuccess(Object name) {
    return '$name aggiunto al carrello';
  }

  @override
  String get viewFullMenuHint => 'Sfoglia il menu completo';

  @override
  String get restaurantGallery => 'Galleria del ristorante';

  @override
  String get shareThisRestaurant => 'Condividi questo ristorante con gli amici';

  @override
  String get reportIssue => 'Segnala un problema';

  @override
  String get callRestaurant => 'Chiama il ristorante';

  @override
  String get wallet => 'Portafoglio';

  @override
  String get availableBalance => 'Saldo disponibile';

  @override
  String get topUp => 'Ricarica';

  @override
  String get transactions => 'Transazioni';

  @override
  String get recentTransactions => 'Trattamenti recenti';

  @override
  String get noTransactions => 'Nessuna transazione ancora';

  @override
  String get topUpToGetStarted => 'In alto il portafoglio per iniziare';

  @override
  String get walletNoActivity => 'Il portafoglio non ha ancora attività.';

  @override
  String get selectAmount => 'Selezionare Importo';

  @override
  String get bankTransfer => 'Bonifico bancario';

  @override
  String get confirmTopUp => 'Conferma Top Up';

  @override
  String get loginToViewWallet => 'Accedi per visualizzare il tuo portafoglio';

  @override
  String get loginToViewFavorites => 'Accedi per vedere i tuoi preferiti';

  @override
  String get loginToViewReservations => 'Accedi per vedere le tue prenotazioni';

  @override
  String get loginToViewServiceBookings =>
      'Accedi per vedere le tue prenotazioni dei servizi';

  @override
  String get loginToViewOrders => 'Accedi per vedere i tuoi ordini';

  @override
  String get loginToViewAddresses =>
      'Accedi per vedere i tuoi indirizzi salvati';

  @override
  String get driverDashboard => 'Dashboard';

  @override
  String get deliveryAccess => 'Il tuo accesso';

  @override
  String get deliveryAccessSubtitle => 'Profilo operativo di consegna';

  @override
  String get accessManagedInAdmin =>
      'L\'amministrazione del ruolo e del permesso è gestita Delwaqty Admin.';

  @override
  String get ownerFullControl =>
      'Proprietario - pieno controllo operativo di consegna.';

  @override
  String get accessRole => 'Ruolo attuale';

  @override
  String get accessStatus => 'Stato';

  @override
  String get accessUnavailable =>
      'I dettagli di accesso non sono disponibili in questo momento.';

  @override
  String get online => 'Online';

  @override
  String get offline => 'Offline';

  @override
  String get totalDeliveries => 'Totale delle consegne';

  @override
  String get earnings => 'Guadagni';

  @override
  String get vehicleInfo => 'Informazioni sul veicolo';

  @override
  String get availableDeliveries => 'Forniture disponibili';

  @override
  String get todayRevenue => 'Le entrate di oggi';

  @override
  String get pendingOrders => 'Ordini in sospeso';

  @override
  String get inProgress => 'In corso';

  @override
  String fieldRequiredWithName(Object field) {
    return '$field è richiesto';
  }

  @override
  String get emailRequired => 'E-mail è richiesta';

  @override
  String get emailInvalid => 'Inserisci un indirizzo email valido';

  @override
  String get phoneRequired => 'Il numero di telefono è richiesto';

  @override
  String get phoneInvalid => 'Inserisci un numero di telefono valido';

  @override
  String get passwordRequired => 'La password è richiesta';

  @override
  String get passwordTooShort => 'La password deve essere almeno 8 caratteri';

  @override
  String fieldMustBeAtLeast(Object field, Object min) {
    return '$field deve essere almeno $min caratteri';
  }

  @override
  String fieldMustBeAtMost(Object field, Object max) {
    return '$field deve essere al massimo $max caratteri';
  }

  @override
  String get passwordsDoNotMatch => 'Le password non corrispondono';

  @override
  String get security => 'Sicurezza';

  @override
  String get privacy => 'Privacy';

  @override
  String get changePassword => 'Cambia password';

  @override
  String get loginActivity => 'Attività di accesso';

  @override
  String get dataPrivacy => 'Dati e privacy';

  @override
  String get locationSharing => 'Condivisione della posizione';

  @override
  String get notificationPreferences => 'Preferenze di notifica';

  @override
  String get sharePhoneWithCaptain => 'Condividi il mio numero con il corriere';

  @override
  String get sharePhoneWithCaptainSubtitle =>
      'Per impostazione predefinita. Accendilo per mostrare il tuo numero al corriere e al negozio mentre un ordine sta arrivando.';

  @override
  String get phoneShareTitle => 'Condividi il tuo numero con il corriere?';

  @override
  String get phoneShareBody =>
      'Il corriere può chiamarti se non riesce a trovare l\'indirizzo. Lo condividiamo solo per questo ordine.';

  @override
  String get phoneShareAction => 'Condividi il mio numero';

  @override
  String get phoneShareNotNow => 'Non ora.';

  @override
  String get phoneShareDone =>
      'Il tuo numero e\' condiviso con il corriere per questo ordine.';

  @override
  String get captainSharePhoneSetting =>
      'Condividi il mio numero con il cliente';

  @override
  String get captainSharePhoneSettingSubtitle =>
      'Per impostazione predefinita. Accendilo per mostrare il tuo numero al cliente durante la consegna.';

  @override
  String get captainPhoneShareTitle =>
      'Condividi il tuo numero con il cliente?';

  @override
  String get captainPhoneShareBody =>
      'Possono chiamarti se non riescono a trovare il pickup. Lo condividiamo solo per questo ordine.';

  @override
  String get captainPhoneShareDone =>
      'Il tuo numero è condiviso con il cliente per questo ordine.';

  @override
  String get currentLocation => 'Location attuale';

  @override
  String get whereTo => 'Dove?';

  @override
  String get work => 'Lavoro';

  @override
  String get economy => 'Economia';

  @override
  String get comfort => 'Comfort';

  @override
  String get premium => 'Premium';

  @override
  String get rateDriverPrompt => 'Com\'e\' andato il tuo autista?';

  @override
  String get addFeedback => 'Aggiungi il tuo feedback...';

  @override
  String get submitRating => 'Invia la tua valutazione';

  @override
  String get pickup => 'Ritiro';

  @override
  String get dropoff => 'Goccia';

  @override
  String get distance => 'Distanza';

  @override
  String get time => 'Tempo';

  @override
  String get type => 'Tipologia';

  @override
  String get close => 'Chiudi';

  @override
  String get driverArriving => 'Il conducente sta arrivando';

  @override
  String get arrived => 'Arrivati';

  @override
  String get driverEnRoute => 'Il conducente è in rotta';

  @override
  String get cancelReasonWrongAddress => 'Indirizzo sbagliato inserito';

  @override
  String get cancelReasonChangedMind => 'Cambiato la mia mente';

  @override
  String get cancelReasonDriverDelay =>
      'Il conducente sta prendendo troppo tempo';

  @override
  String get cancelReasonOther => 'Altri motivi';

  @override
  String get cheapest => 'Più economico';

  @override
  String get medium => 'Autovettura di medie dimensioni';

  @override
  String get luxury => 'Auto di lusso';

  @override
  String get enterDestination => 'Inserisci l\'indirizzo di destinazione';

  @override
  String get savedPlace => 'Posto salvato';

  @override
  String get setDestination => 'Impostare la destinazione';

  @override
  String get destination => 'Destinazione';

  @override
  String get matched => 'Driver abbinato';

  @override
  String get pleaseLogIn => 'Si prega di accedere';

  @override
  String errorWithMessage(Object message) {
    return 'Errore: $message';
  }

  @override
  String get becomeADriver => 'Diventa un driver';

  @override
  String get joinFleetSubtitle =>
      'Unisciti alla nostra flotta e inizia a guadagnare';

  @override
  String get registerNow => 'Registrati ora';

  @override
  String get notSet => 'Non impostato';

  @override
  String get clear => 'Cancellazione';

  @override
  String get dateOfBirth => 'Data di nascita';

  @override
  String get dateOfBirthPrivacy =>
      'La tua data di nascita e\' privata. Viene utilizzato solo per concedere premi di compleanno e non viene mai mostrato ad altri utenti.';

  @override
  String get verificationRejectedTitle => 'Verifiche respinte';

  @override
  String get verificationRejectedMessage =>
      'I documenti di registrazione sono stati respinti. Si prega di contattare il supporto per l\'aiuto o provare la registrazione di nuovo.';

  @override
  String verificationRejectionReason(Object reason) {
    return 'Motivo: $reason';
  }

  @override
  String get verificationRejectReasonTitle => 'Motivo di rifiuto';

  @override
  String get verificationRejectReasonHint =>
      'Obbligatorio. Questo verrà mostrato al membro.';

  @override
  String get reapplyVerification => 'Re-app';

  @override
  String get reapplyVerificationConfirmation =>
      'Riapplicare con nuovi documenti?';

  @override
  String get reapplyVerificationSuccess =>
      'Verifiche rielaborate per la revisione';

  @override
  String get verificationReapplyFailed =>
      'Non sono riuscito a resubire la verifica. Per favore riprovate.';

  @override
  String get noDeliveriesAvailable => 'Nessuna consegna disponibile';

  @override
  String get enterValidAmount => 'Inserire un importo valido superiore a zero';

  @override
  String get topUpSuccessful => 'Top-up di successo';

  @override
  String topUpFailed(Object error) {
    return 'Top-up fallito: $error';
  }

  @override
  String get applePay => 'Apple Pay';

  @override
  String get noTrackingData => 'Nessun dato di tracciamento';

  @override
  String get trackingUpdatesHint =>
      'Gli aggiornamenti di monitoraggio verranno visualizzati qui.';

  @override
  String get user => 'Utente';

  @override
  String get justNow => 'Solo ora.';

  @override
  String get currencySymbol => 'EGP';

  @override
  String amountWithCurrency(Object amount, Object currency) {
    return '$amount $currency';
  }

  @override
  String get goOnline => 'Vai online';

  @override
  String get goOffline => 'Vai offline';

  @override
  String get youAreOnline => 'Sei online';

  @override
  String get youAreOffline => 'Sei offline';

  @override
  String get arrivedAtPickup => 'Arrivati a pickup';

  @override
  String get waitingForPassenger => 'In attesa del cliente';

  @override
  String get enterPickupOtp => 'Inserisci il codice di pick-up';

  @override
  String get otpVerification => 'Codice di verifica';

  @override
  String get invalidOtp => 'Codice non valido';

  @override
  String get todayEarnings => 'Oggi';

  @override
  String get weeklyEarnings => 'Rassegna';

  @override
  String get monthlyEarnings => 'Questo mese';

  @override
  String get withdraw => 'Preleva';

  @override
  String get withdrawRequest => 'Richiesta di prelievo';

  @override
  String get bonuses => 'Bonus';

  @override
  String get driverDocuments => 'Documenti';

  @override
  String get drivingLicense => 'Licenza di guida';

  @override
  String get vehicleRegistration => 'Registrazione del veicolo';

  @override
  String get identityDocument => 'Documento di identità';

  @override
  String get uploadDocument => 'Documento di caricamento';

  @override
  String get verificationPending => 'In attesa';

  @override
  String get rejected => 'Rifiutato';

  @override
  String get deliveryHub => 'Mozzo di consegna';

  @override
  String get vehicleManagement => 'Gestione dei veicoli';

  @override
  String get addVehicle => 'Aggiungi veicolo';

  @override
  String get vehicleModel => 'Modello del veicolo';

  @override
  String get vehiclePlateLabel => 'Numero del piatto';

  @override
  String get vehicleColorLabel => 'Colore';

  @override
  String get searchingForDriver =>
      'Alla ricerca di un autista nelle vicinanze...';

  @override
  String get driverOnTheWay => 'Il conducente sta arrivando.';

  @override
  String get driverArrived => 'Il tuo autista è arrivato';

  @override
  String get distanceLabel => 'Distanza';

  @override
  String get minutesShort => 'min.';

  @override
  String get kmShort => 'km';

  @override
  String get savedPlaces => 'Luoghi salvati';

  @override
  String get addHome => 'Aggiungi a casa';

  @override
  String get addWork => 'Aggiungi lavoro';

  @override
  String get homeAddress => 'Casa';

  @override
  String get workAddress => 'Lavoro';

  @override
  String get favoritePlaces => 'Luoghi preferiti';

  @override
  String get searchDestination => 'Dove?';

  @override
  String get confirmPickup => 'Confermare il Pickup';

  @override
  String get promoCode => 'Codice Promozionale';

  @override
  String get applyPromo => 'Applicare';

  @override
  String get promoApplied => 'Promo applicata';

  @override
  String get promoInvalid => 'Codice promozionale non valido';

  @override
  String get copyCode => 'Codice copia';

  @override
  String get codeCopied => 'Codice copiato!';

  @override
  String get dataExported => 'I tuoi dati sono stati copiati sul tabellone';

  @override
  String get cash => 'Contanti';

  @override
  String get card => 'Carta di carta';

  @override
  String get rateYourDriver => 'Valuta il tuo autista';

  @override
  String get complaint => 'Spiegare';

  @override
  String get fileComplaint => 'Compilare un reclamo';

  @override
  String get support => 'Assistenza';

  @override
  String get favoriteDrivers => 'Driver preferiti';

  @override
  String daysAgo(Object count) {
    return '$count g fa';
  }

  @override
  String hoursAgo(Object count) {
    return '$count h fa';
  }

  @override
  String minutesAgo(Object count) {
    return '$count min fa';
  }

  @override
  String get weekdayMon => 'Lun';

  @override
  String get weekdayTue => 'Mar';

  @override
  String get weekdayWed => 'Mer';

  @override
  String get weekdayThu => 'Gioiello';

  @override
  String get weekdayFri => 'Frigo.';

  @override
  String get weekdaySat => 'Rasoio';

  @override
  String get weekdaySun => 'Sole';

  @override
  String get comingSoon => 'Arrivo presto';

  @override
  String get builtWithLove => 'Costruito con amore da Delwaqty squadra';

  @override
  String get dataCreditsTitle => 'Crediti dati';

  @override
  String get dataCreditsBody =>
      'Boundaries e nomi dei luoghi: OCHA COD-AB Egitto (CC BY-IGO)\nNomi di luogo: GeoNames (CC BY 4.0) e OpenStreetMap contributors (ODbL)';

  @override
  String get pageNotFound => 'Pagina non trovata';

  @override
  String get driverFound => 'L\'autista ha trovato!';

  @override
  String get noDriversFound =>
      'Nessun driver disponibile nelle vicinanze. Vi prego di riprovare a breve.';

  @override
  String get pickupCode => 'Codice di prelievo';

  @override
  String get shareCodeWithDriver =>
      'Condividi questo codice con il tuo driver a pickup';

  @override
  String get luggage => 'Bagaglio';

  @override
  String get choosePayment => 'Metodo di pagamento';

  @override
  String get promoRemoved => 'Promo rimosso';

  @override
  String get confirmDestination => 'Confermare la destinazione';

  @override
  String get waitingForAcceptance => 'Contattare i piloti vicini...';

  @override
  String driversNearby(Object count) {
    return '$count piloti nelle vicinanze';
  }

  @override
  String get yourDriver => 'Il tuo autista';

  @override
  String get vehicleDetails => 'Dettagli del veicolo';

  @override
  String arrivesInMinutes(Object minutes) {
    return 'Arriva tra $minutes min';
  }

  @override
  String get loadingMap => 'Caricamento della mappa...';

  @override
  String seatsAndBags(Object bags, Object seats) {
    return '$seats sedili, $bags sacchetti';
  }

  @override
  String seatsOnly(Object seats) {
    return '$seats sedili';
  }

  @override
  String get documents => 'Documenti';

  @override
  String get performance => 'Prestazioni';

  @override
  String get ratings => 'Valutazioni';

  @override
  String get navigate => 'Navigare';

  @override
  String get arrive => 'Arrivo';

  @override
  String get incomingRequest => 'Richiesta di viaggio in arrivo';

  @override
  String get estimatedEarnings => 'Retribuzioni stimate';

  @override
  String get acceptanceRate => 'Tasso di accettazione';

  @override
  String get pendingWithdrawals => 'Ritiri di attesa';

  @override
  String get withdrawFunds => 'Ritiro fondi';

  @override
  String get requestWithdrawal => 'Richiesta di revoca';

  @override
  String get withdrawalRequested => 'Ritiro richiesto';

  @override
  String get earningsCredited => 'Guadagni accreditati';

  @override
  String get waitingForRides => 'In attesa delle richieste di consegna';

  @override
  String get goOnlineToReceive => 'Vai online per ricevere richieste di guida';

  @override
  String get arrivingAtPickup => 'Vai al pick-up';

  @override
  String get enterOtpToStart =>
      'Inserisci il codice del cliente per avviare la consegna';

  @override
  String get confirmArrival => 'Sono arrivato';

  @override
  String get away => 'di distanza';

  @override
  String get plateNumber => 'Numero del piatto';

  @override
  String get vehicleMake => 'Fai come vuoi';

  @override
  String get phoneNumber => 'Numero di telefono';

  @override
  String get seats => 'Sedili';

  @override
  String get withdrawalMethod => 'Metodo di prelievo';

  @override
  String get minimumFareNotMet => 'Importo minimo di consegna non soddisfatto';

  @override
  String get amountExceedsBalance => 'L\'importo supera il saldo';

  @override
  String get enterAmount => 'Inserire la quantità';

  @override
  String get earningsHistory => 'Curiosità della storia';

  @override
  String get trip => 'Viaggio';

  @override
  String get bonus => 'Bonus';

  @override
  String get withdrawalType => 'Prelievo';

  @override
  String get adjustment => 'Regolazione';

  @override
  String get driverBusy => 'Hai già un viaggio attivo';

  @override
  String get done => 'Fatto';

  @override
  String get recentSearches => 'Recenti';

  @override
  String get favorites => 'Preferiti';

  @override
  String get airport => 'Aeroporto di Lisbona';

  @override
  String get hospital => 'Ospedale ospedaliero';

  @override
  String get shopping => 'Shopping';

  @override
  String get more => 'Altro';

  @override
  String get searchResults => 'Risultati';

  @override
  String get searchOnMap => 'Imposta sulla mappa';

  @override
  String get chooseOnMap => 'Scegli sulla mappa';

  @override
  String get saveThisPlace => 'Salva questo posto';

  @override
  String get clearAll => 'Cancella tutto';

  @override
  String get networkError => 'Errore di rete. Controlla la connessione.';

  @override
  String get replySent => 'Rispondi inviato';

  @override
  String get updatedSuccessfully => 'Aggiornato con successo';

  @override
  String get tryAgain => 'Prova di nuovo';

  @override
  String get addFavorite => 'Aggiungi il tuo preferito';

  @override
  String get removeFavorite => 'Rimuovi';

  @override
  String get placeSaved => 'Luogo salvato';

  @override
  String get locationServicesOff => 'I servizi di localizzazione sono spenti';

  @override
  String get rateLimitReached =>
      'Troppe richieste, si prega di aspettare un momento';

  @override
  String get confirmLocation => 'Confermare la posizione';

  @override
  String get setOnMap => 'Imposta sulla mappa';

  @override
  String get searchPlaceholderCity => 'Cerca un luogo o un indirizzo';

  @override
  String get onboardingCompleted => 'Completato l\'imbarco';

  @override
  String get onboardingTitle => 'Registrazione di consegna';

  @override
  String get personalInfo => 'Informazioni personali';

  @override
  String get nationalId => 'Numero d\'identità nazionale';

  @override
  String get profilePhoto => 'Foto di profilo';

  @override
  String get uploadPhoto => 'Carica foto';

  @override
  String get uploadDrivingLicense => 'Licenza di guida di carico';

  @override
  String get uploadVehicleRegistration => 'Registrazione del veicolo di carico';

  @override
  String get insurance => 'Assicurazione';

  @override
  String get uploadInsurance => 'Documento di assicurazione di carico';

  @override
  String get vehicleCategory => 'Categoria del veicolo';

  @override
  String get vehicleTukTuk => 'Tuk Tuk';

  @override
  String get vehicleTricycle => 'Triciclo';

  @override
  String get vehicleMotorcycle => 'Moto';

  @override
  String get vehicleScooter => 'Scooter';

  @override
  String get vehicleElectricScooter => 'Scooter elettrico';

  @override
  String get vehicleMiniScooter => 'Mini scooter';

  @override
  String get vehicleBicycle => 'Bicicletta';

  @override
  String get vehicleCar => 'Carrozzeria';

  @override
  String get vehicleVan => 'Furgone';

  @override
  String get vehiclePickup => 'Ritiro';

  @override
  String get vehicleLightTransport => 'Trasporto leggero';

  @override
  String get vehicleYear => 'Anno del veicolo';

  @override
  String get vehicleColor => 'Colore del veicolo';

  @override
  String get next => 'Avanti';

  @override
  String get previous => 'Precedente';

  @override
  String get submitRegistration => 'Inserisci la registrazione';

  @override
  String get registrationSubmitted => 'Registrazione presentata con successo';

  @override
  String get registrationPendingApproval =>
      'La tua registrazione è in attesa di approvazione dell\'amministratore';

  @override
  String get editVehicle => 'Modifica del veicolo';

  @override
  String get vehicleActive => 'Attivo';

  @override
  String get vehicleInactive => 'Inattivo';

  @override
  String get vehicleVerified => 'Verificato';

  @override
  String get vehicleNotVerified => 'Non verificato';

  @override
  String get noVehicles => 'Nessun veicolo registrato ancora';

  @override
  String get documentManagement => 'Gestione dei documenti';

  @override
  String get vehiclePhoto => 'Foto del veicolo';

  @override
  String get documentPending => 'Recensione di prestito';

  @override
  String get documentVerified => 'Verificato';

  @override
  String get documentRejected => 'Rifiutato';

  @override
  String get noDocuments => 'Nessun documento caricato ancora';

  @override
  String get replaceDocument => 'Sostituisci documento';

  @override
  String get expiresOn => 'Scade il';

  @override
  String get rejectionReason => 'Motivo di iniezione';

  @override
  String get walletBreakdown => 'Ripartizione del portafoglio';

  @override
  String get bonusBalance => 'Bonus';

  @override
  String get incentiveBalance => 'Incentivi';

  @override
  String get totalWithdrawn => 'Totale Ritirato';

  @override
  String get cancellationRate => 'Tariffa di cancellazione';

  @override
  String stepOf(Object current, Object total) {
    return 'Passo $current di $total';
  }

  @override
  String get tapToUpload => 'Toccare per caricare';

  @override
  String get uploadComingSoon =>
      'La funzionalità di caricamento sarà disponibile a breve';

  @override
  String get tawsila => 'Corsa';

  @override
  String get tawsilaDesc => 'Prenota il tuo viaggio in qualsiasi momento';

  @override
  String get directDelivery => 'Consegna diretta';

  @override
  String get whereToDeliver => 'Dove consegnare?';

  @override
  String get pickupFrom => 'Da dove vieni?';

  @override
  String get describeYourOrder => 'Descrivi il tuo ordine';

  @override
  String get requestDelivery => 'Richiesta di consegna';

  @override
  String get superAdmin => 'SuperAdmin';

  @override
  String get deliverTo => 'Consegnare a';

  @override
  String get setMyLocation => 'Impostare la mia posizione';

  @override
  String get placeDescription =>
      'Descrivi la posizione o il punto di riferimento';

  @override
  String get placeDescriptionHint =>
      'Esempio: Accanto al supermercato, edificio 5, appartamento 3';

  @override
  String get customerPhone => 'Numero di telefono';

  @override
  String get customerPhoneHint => 'Il tuo numero di telefono per il conducente';

  @override
  String get saveNumber => 'Salvare il numero';

  @override
  String get numberSaved => 'Numero di telefono salvato';

  @override
  String get shoppingList => 'Elenco degli acquisti';

  @override
  String get itemName => 'Nome dell\'oggetto';

  @override
  String get itemPrice => 'Prezzo stimato';

  @override
  String get itemQuantity => 'Quantità';

  @override
  String get approvePurchase => 'Approvo acquisto';

  @override
  String get rejectPurchase => 'Rifiuta';

  @override
  String get totalCost => 'Costo totale';

  @override
  String get serviceFee => 'Costo del servizio';

  @override
  String get grandTotal => 'Totale complessivo';

  @override
  String get invoice => 'Fatturato';

  @override
  String get invoiceDetails => 'Dettagli di fatturazione';

  @override
  String get previousOrders => 'I miei ordini precedenti';

  @override
  String get noPreviousOrders => 'Nessun precedente ordine ancora';

  @override
  String get priceListReceived => 'Listino prezzi ricevuto';

  @override
  String get priceListDescription => 'Si prega di rivedere i costi e approvare';

  @override
  String get orderItems => 'Articoli d\'ordine';

  @override
  String get priceBreakdown => 'Ripartizione dei prezzi';

  @override
  String get deliveryCostLabel => 'Consegna';

  @override
  String get serviceFeeLabel => 'Servizio';

  @override
  String get errorLoadingData => 'Dati di caricamento degli errori';

  @override
  String get family => 'Famiglia';

  @override
  String get friend => 'Amico';

  @override
  String get colleague => 'Collega';

  @override
  String get other => 'Altri';

  @override
  String get call => 'Chiama';

  @override
  String get pushNotification => 'Spingere';

  @override
  String get both => 'Entrambi';

  @override
  String get deleteContact => 'Eliminare il contatto';

  @override
  String deleteContactConfirmation(Object name) {
    return 'Cancella $name dai tuoi contatti fidati?';
  }

  @override
  String get editContact => 'Modifica del contatto';

  @override
  String get name => 'Nome';

  @override
  String get emailOptional => 'Email (opzionale)';

  @override
  String get relationship => 'Relazioni';

  @override
  String get notificationMethod => 'Metodo di notifica';

  @override
  String get notificationsDisabled => 'Disabili';

  @override
  String get editLabel => 'Modifica';

  @override
  String get saveLabel => 'Salva';

  @override
  String get deleteLabel => 'Cancella';

  @override
  String get unitKg => 'Kg';

  @override
  String get unitPiece => 'Pezzo';

  @override
  String get unitNone => 'Nessuno';

  @override
  String get pieceUnitBox => 'Scatola';

  @override
  String get pieceUnitCarton => 'Cartone';

  @override
  String get pieceUnitLiter => 'Lettere';

  @override
  String get selectUnit => 'Unità';

  @override
  String get weightNone => 'Nessuna frazione';

  @override
  String get weightQuarter => 'Trimestrale kg';

  @override
  String get weightHalf => 'Mezzo kg';

  @override
  String get weightThird => 'Terzi kg';

  @override
  String get weightThreeQuarters => 'Tre quarti kg';

  @override
  String get weightEighth => 'Ottavo kg';

  @override
  String get weightFifth => '5 kg';

  @override
  String get weightBundle => 'Fascio';

  @override
  String get gettingLocation => 'Per ottenere la posizione...';

  @override
  String get locationError => 'Non è possibile ottenere la tua posizione';

  @override
  String get accuracyInsufficient =>
      'La precisione attuale è insufficiente (1 m richiesto). Spostarsi vicino a una finestra o andare in una zona aperta e riprovare.';

  @override
  String get improvingAccuracy =>
      'Migliorare l\'accuratezza della posizione...';

  @override
  String get retryLocation => 'Recuperare';

  @override
  String get retryNow => 'Recupera ora';

  @override
  String get trackingNotFound =>
      'Consegna non trovata. Potrebbe essere stato cancellato o nascosto.';

  @override
  String get trackingLoadTimeout =>
      'Carica ancora la consegna. Controlla la tua connessione e riprova.';

  @override
  String get yesterday => 'Ieri';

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
      'Delwaqty è la vostra piattaforma di servizi e consegna all-in-one. Vi connettiamo con i migliori ristoranti e negozi della vostra zona per un servizio veloce e affidabile.';

  @override
  String get supportEmailAddress => 'support@delwaqty.com';

  @override
  String get driverManagement => 'Gestione della consegna';

  @override
  String get active => 'Attivo';

  @override
  String get accountDeactivated => 'Disattivato';

  @override
  String get searchDrivers => 'Cerca per nome o per telefono...';

  @override
  String get noAdminDriversFound => 'Nessun driver trovato';

  @override
  String get noDriversMatch =>
      'Nessun driver corrisponde ai tuoi criteri di ricerca.';

  @override
  String get suspended => 'Sospeso';

  @override
  String get tripsLabel => 'gite';

  @override
  String get plateLabel => 'Piatto:';

  @override
  String get searching => 'Ricerca';

  @override
  String get completed => 'Completo';

  @override
  String get seated => 'Seduta';

  @override
  String get assigned => 'Assegnata';

  @override
  String get deliveryManagement => 'Gestione della consegna';

  @override
  String get food => 'Cibo';

  @override
  String get parcel => 'Pacco';

  @override
  String get package => 'Pacchetto';

  @override
  String get noDeliveriesFound => 'Nessuna consegna trovata';

  @override
  String get noDeliveriesCreated => 'Non sono ancora state create consegne.';

  @override
  String get noDeliveriesSelectedType =>
      'Nessuna consegna con il tipo di servizio selezionato.';

  @override
  String get deliveryNumber => 'Consegna!';

  @override
  String get from => 'Da';

  @override
  String get to => 'A';

  @override
  String get updateStatus => 'Stato di aggiornamento';

  @override
  String get markPickedUp => 'Mark Picked up';

  @override
  String get revenueOverview => 'Panoramica delle entrate';

  @override
  String get revenueChart => 'Grafico delle entrate';

  @override
  String get orderTrends => 'Tendenze d\'ordine';

  @override
  String get zeroOrdersToday => '0 ordini oggi';

  @override
  String get peakHours => 'Ore di punta';

  @override
  String get topMerchants => 'Venditori top';

  @override
  String get noDataYet => 'Nessun dato ancora';

  @override
  String get merchantPerformancePlaceholder =>
      'Qui verranno visualizzati i dati relativi alle prestazioni.';

  @override
  String get driverPerformance => 'Prestazioni di consegna';

  @override
  String get driverPerformancePlaceholder =>
      'Le metriche delle prestazioni di consegna verranno visualizzate qui.';

  @override
  String get typeSupermarket => 'Supermercato';

  @override
  String get typeFruits => 'Frutta e verdura';

  @override
  String get typeMeat => 'Carni e pollame';

  @override
  String get typeSeafood => 'Frutti di mare';

  @override
  String get typeSweets => 'Dolci';

  @override
  String get typeClothing => 'Abbigliamento';

  @override
  String get typeShoes => 'Scarpe sportive';

  @override
  String get typeMobile => 'Mobile';

  @override
  String get typeAppliances => 'Appliativi';

  @override
  String get typeCafe => 'Caffè';

  @override
  String get typePetShop => 'Negozio di articoli per animali';

  @override
  String get typeFitness => 'Fitness';

  @override
  String get typeGas => 'Gas gasolio';

  @override
  String get typeCarwash => 'Lavaggio auto';

  @override
  String get typePerfumes => 'Profumi';

  @override
  String get typeAdvertising => 'Pubblicità e promozione';

  @override
  String get typeSpices => 'Spezie';

  @override
  String get typeDairy => 'Latticini';

  @override
  String get typeAccessories => 'Accessori da donna';

  @override
  String get typeButcher => 'Macellaio';

  @override
  String get typeVegetables => 'Ortaggi e frutta';

  @override
  String get tosLastUpdated => 'Ultimo aggiornamento: 1 gennaio 2025';

  @override
  String get tosSection1Title => '1. Accettazione dei termini';

  @override
  String get tosSection1Body =>
      'Accedendo o utilizzando il Delwaqty applicazione e servizi, l\'utente accetta di essere vincolato dai presenti Termini di servizio. Se non accetti questi termini, non utilizzare i nostri servizi. Ci riserviamo il diritto di modificare questi termini in qualsiasi momento, e l\'uso continuato del servizio costituisce l\'accettazione di eventuali modifiche.';

  @override
  String get tosSection2Title => '2. Descrizione del servizio';

  @override
  String get tosSection2Body =>
      'Delwaqty fornisce una piattaforma on-demand che collega gli utenti con ristoranti locali, negozi e fornitori di consegne per servizi di consegna, consegna ordini e consegna. Agiamo come intermediario tra clienti e fornitori di servizi e non forniamo direttamente servizi di consegna noi stessi.';

  @override
  String get tosSection3Title => '3. Account utente';

  @override
  String get tosSection3Body =>
      'È necessario creare un account da utilizzare Delwaqty servizi. Sei responsabile del mantenimento della riservatezza delle credenziali del tuo account e di tutte le attività che si verificano sotto il tuo account. L\'utente accetta di fornire informazioni accurate e complete durante la registrazione e di mantenere aggiornati le informazioni del proprio account. Devi avere almeno 18 anni per creare un account.';

  @override
  String get tosSection4Title => '4. Ordini e pagamenti';

  @override
  String get tosSection4Body =>
      'Quando si effettua un ordine attraverso Delwaqty, l\'utente accetta di pagare l\'importo totale indicato al momento del checkout, compreso il prezzo dell\'articolo, la tassa di consegna, la tassa di servizio e le eventuali imposte applicabili. I pagamenti sono effettuati in contanti al corriere di consegna al momento della consegna. I prezzi possono variare in base alla posizione, alla domanda e alle offerte promozionali. I rimborsi sono soggetti alla nostra politica di rimborso.';

  @override
  String get tosSection5Title => '5. Consegna e servizi';

  @override
  String get tosSection5Body =>
      'Le richieste di consegna e di servizio sono fornite da conducenti e commercianti indipendenti. Delwaqty facilita il collegamento ma non è responsabile per la qualità, la sicurezza o la legalità dei servizi forniti. I tempi di consegna e di arrivo stimati sono approssimativi e non garantiti. Gli utenti devono fornire posizioni di pick-up e drop-off accurate.';

  @override
  String get tosSection6Title => '6. Privacy';

  @override
  String get tosSection6Body =>
      'Il tuo utilizzo Delwaqty è anche regolato dalla nostra Informativa sulla privacy. Utilizzando i nostri servizi, l\'utente acconsente alla raccolta e all\'utilizzo dei suoi dati personali come descritto nell\'Informativa sulla privacy. Raccogliamo i dati necessari per fornire e migliorare i nostri servizi, compresi i dati di localizzazione per i servizi di consegna.';

  @override
  String get tosSection7Title => '7. Limitazioni di responsabilità';

  @override
  String get tosSection7Body =>
      'Nella misura massima consentita dalla legge, Delwaqty non sarà responsabile per eventuali danni indiretti, incidentali, speciali o consequenziali derivanti da o in relazione all\'utilizzo dei nostri servizi. La nostra responsabilità totale non deve superare l\'importo pagato per il servizio specifico che dà luogo al reclamo. Non siamo responsabili per ritardi, cancellazioni o problemi di qualità causati da fornitori di terze parti.';

  @override
  String get ppLastUpdated => 'Ultimo aggiornamento: 1 gennaio 2025';

  @override
  String get ppSection1Title => '1. Informazioni Raccogliamo';

  @override
  String get ppSection1Body =>
      'Raccogliamo informazioni che fornisci direttamente, incluso il tuo nome, indirizzo email, numero di telefono, informazioni di pagamento e indirizzi di consegna. Raccogliamo anche informazioni di dispositivo come il tipo di dispositivo, il sistema operativo e gli identificatori di dispositivo univoci. Quando utilizzi i nostri servizi, raccogliamo automaticamente i dati della posizione e le informazioni sull\'utilizzo, come la cronologia degli ordini e le preferenze.';

  @override
  String get ppSection2Title => '2. Come utilizziamo le tue informazioni';

  @override
  String get ppSection2Body =>
      'Utilizziamo le tue informazioni per fornire, mantenere e migliorare i nostri servizi, elaborare transazioni, inviare aggiornamenti e notifiche di ordini, personalizzare la tua esperienza, rilevare e prevenire frodi e comunicare con te su promozioni e aggiornamenti. Possiamo anche utilizzare dati aggregati e anonimi per l\'analisi e il miglioramento dei servizi.';

  @override
  String get ppSection3Title => '3. Dati di localizzazione';

  @override
  String get ppSection3Body =>
      'Delwaqty raccoglie e utilizza i tuoi dati di localizzazione per fornire servizi di consegna. Accediamo la vostra posizione in primo piano quando si richiede un servizio e può raccogliere la posizione approssimativa in background per l\'ottimizzazione dei servizi. È possibile controllare l\'accesso alla posizione attraverso le impostazioni del dispositivo, ma disabilitare la posizione può limitare la funzionalità dei nostri servizi.';

  @override
  String get ppSection4Title => '4. Condivisione dati';

  @override
  String get ppSection4Body =>
      'Condividiamo le tue informazioni con i conducenti e i commercianti solo se necessario per soddisfare i tuoi ordini (ad esempio, il tuo nome e indirizzo di consegna per la consegna). Possiamo condividere i dati con processori di pagamento, fornitori di servizi cloud e servizi di analisi. Non vendiamo i vostri dati personali a terzi per i loro scopi di marketing.';

  @override
  String get ppSection5Title => '5. Sicurezza dei dati';

  @override
  String get ppSection5Body =>
      'Attuiamo misure di sicurezza standard del settore per proteggere le tue informazioni personali, inclusa la crittografia in transito e a riposo, server sicuri e controlli di sicurezza regolari. Mentre ci sforziamo di proteggere i vostri dati, nessun metodo di trasmissione elettronica o di archiviazione è sicuro al 100%, e non possiamo garantire la sicurezza assoluta.';

  @override
  String get ppSection6Title => '6. I tuoi diritti';

  @override
  String get ppSection6Body =>
      'Hai il diritto di accedere, correggere o cancellare i tuoi dati personali in qualsiasi momento attraverso le impostazioni dell\'app. Puoi anche richiedere una copia dei tuoi dati, disattivare le comunicazioni di marketing e controllare le tue preferenze sulla privacy. Per esercitare questi diritti, contattaci support@delwaqty.com.';

  @override
  String get ppSection7Title => '7. Privacy dei bambini';

  @override
  String get ppSection7Body =>
      'Delwaqty i servizi non sono destinati a persone di età inferiore ai 18 anni. Non raccogliamo consapevolmente informazioni personali da bambini. Se diventiamo consapevoli che un bambino ci ha fornito informazioni personali, prenderemo misure per eliminare tali informazioni tempestivamente.';

  @override
  String get ppSection8Title => '8. Modifiche alla politica';

  @override
  String get ppSection8Body =>
      'Possiamo aggiornare la presente Informativa sulla privacy di volta in volta per riflettere i cambiamenti nelle nostre pratiche o requisiti legali. Vi informeremo di eventuali modifiche materiali inviando la politica aggiornata nell\'app e via e-mail o push notifica. L\'uso continuato del servizio dopo le modifiche costituisce l\'accettazione della politica aggiornata.';

  @override
  String get helpSection => 'Domande frequenti';

  @override
  String get faqQuestion1 => 'Come effettuare un ordine?';

  @override
  String get faqAnswer1 =>
      'Basta sfogliare ristoranti o negozi vicino a te, aggiungere articoli al carrello, confermare l’indirizzo di consegna e toccare «Effettua ordine». Paghi in contanti al corriere alla consegna.';

  @override
  String get faqQuestion2 => 'Come monitorare il mio ordine?';

  @override
  String get faqAnswer2 =>
      'Una volta confermato l\'ordine, è possibile rintracciarlo in tempo reale dalla scheda Ordini. Vedrete la posizione del conducente, l\'orario di arrivo stimato, e gli aggiornamenti di stato in ogni fase della consegna.';

  @override
  String get faqQuestion3 => 'Come diventare un fornitore di consegna?';

  @override
  String get faqAnswer3 =>
      'Toccare l\'opzione Delivery Provider nell\'app e completare il modulo di registrazione. Dovrai fornire il tuo ID, le informazioni del veicolo e la patente di guida. Dopo la verifica, è possibile iniziare ad accettare le richieste di consegna.';

  @override
  String get faqQuestion4 => 'Come aggiungere soldi al portafoglio?';

  @override
  String get faqAnswer4 =>
      'Vai alla sezione Portafoglio dal menu della barra laterale e tocca Top Up. Scegli il tuo metodo di pagamento preferito e inserisci l\'importo. Il vostro saldo verrà aggiornato immediatamente dopo il pagamento di successo.';

  @override
  String get faqQuestion5 => 'Come contattare il supporto?';

  @override
  String get faqAnswer5 =>
      'È possibile raggiungere il nostro team di supporto via e-mail support@delwaqty.com o attraverso la sezione Contattaci nell\'app. Il nostro team è disponibile 24 ore su 24, 7 giorni su 7 per assisterti in qualsiasi problema o domanda.';

  @override
  String get faqQuestion6 => 'Come segnalare un problema?';

  @override
  String get faqAnswer6 =>
      'Vai alla cronologia degli ordini, seleziona l\'ordine pertinente e tocca Problema di report. Scegli la categoria di problema, aggiungi una descrizione, e il nostro team esaminerà e risponderà il più velocemente possibile.';

  @override
  String get unknown => 'Sconosciuto';

  @override
  String get sms => 'SMS';

  @override
  String get dispatching => 'Erogazione';

  @override
  String get delivering => 'Consegnare';

  @override
  String get kmUnit => 'km';

  @override
  String get kgUnit => 'kg';

  @override
  String get mockOrderConfirmed => 'Ordine Confermato';

  @override
  String get mockOrderConfirmedBody =>
      'Il vostro ordine da Al Baik è stato confermato ed è in fase di preparazione.';

  @override
  String get mockDeliveryOnWay => 'Consegna sul Cammino';

  @override
  String get mockDeliveryOnWayBody =>
      'Il tuo ordine da Panda Grocery sta arrivando. ETA: 15 min.';

  @override
  String get mockNewOffer => 'Nuova offerta disponibile';

  @override
  String get mockNewOfferBody =>
      'Ottieni il 20% di sconto sul tuo prossimo ordine da ristoranti selezionati!';

  @override
  String get mockServiceReminder => 'Rimettitore di servizio';

  @override
  String get mockServiceReminderBody =>
      'Il vostro appuntamento di manutenzione AC è domani alle ore 10.';

  @override
  String get mockWelcomeTitle => 'Benvenuti a Delwaqty';

  @override
  String get mockWelcomeBody =>
      'Esplora ristoranti, negozi e servizi tutti in un\'unica app.';

  @override
  String get driver => 'Corriere';

  @override
  String get merchant => 'Venditore';

  @override
  String get merchantStaff => 'Personale del commerciante';

  @override
  String get owner => 'Proprietario';

  @override
  String get rolePortals => 'Portali di ruolo';

  @override
  String get adminPanel => 'Pannello di amministrazione';

  @override
  String get restaurant => 'Ristorante';

  @override
  String get market => 'Mercato';

  @override
  String get onboarding => 'A bordo';

  @override
  String get splash => 'Schermata iniziale';

  @override
  String get auth => 'Autenticazione';

  @override
  String get roleOwner => 'Proprietario';

  @override
  String get roleAdmin => 'Admin';

  @override
  String get typeRestaurant => 'Ristorante';

  @override
  String get typeGrocery => 'Alimentari';

  @override
  String get typeFlowers => 'Fiori';

  @override
  String get typeBakery => 'Panificio';

  @override
  String get typeElectronics => 'Elettronica';

  @override
  String get typeFurniture => 'Mobili per mobili';

  @override
  String get typeMarket => 'Mercato';

  @override
  String get typeFashion => 'Moda';

  @override
  String get typeHome => 'Casa';

  @override
  String get typeOther => 'Altri';

  @override
  String get passwordUpdated => 'Password aggiornata con successo';

  @override
  String get changePasswordDescription =>
      'Aggiorna la password del tuo account';

  @override
  String get newPassword => 'Nuova password';

  @override
  String get updatePassword => 'Aggiorna la password';

  @override
  String get enableTwoFactor => 'Abilitare l\'autenticazione a due fattori';

  @override
  String get twoFactorDescription =>
      'Aggiungi un ulteriore livello di sicurezza al tuo account';

  @override
  String get twoFactorEnabled => 'autenticazione a due fattori abilitata';

  @override
  String get twoFactorDisabled =>
      'Disabilitativo di autenticazione a due fattori';

  @override
  String get backupCodes => 'Codici di backup';

  @override
  String get backupCodesInfo =>
      'Generare i codici di backup per il recupero dell’account';

  @override
  String get authenticatorApp => 'Assemblaggio dell\'applicazione';

  @override
  String get authenticatorSetup => 'Impostare un\'app autenticatore';

  @override
  String get currentTime => 'Ora.';

  @override
  String get currentSession => 'Corrente';

  @override
  String get exportMyData => 'Esportare i miei dati';

  @override
  String get exportDataDescription =>
      'Scarica una copia dei tuoi dati personali';

  @override
  String get exportRequestSubmitted => 'Richiesta di esportazione dei dati';

  @override
  String get deleteAccount => 'Cancella account';

  @override
  String get deleteAccountDescription =>
      'Eliminare permanentemente il tuo account e i tuoi dati';

  @override
  String get deleteAccountConfirm =>
      'Questa azione non può essere annullata. Tutti i tuoi dati verranno cancellati in modo permanente.';

  @override
  String get accountDeleted => 'Soppressione permanente';

  @override
  String get dataSharing => 'Condivisione dati';

  @override
  String get dataSharingDescription =>
      'Controllare come i tuoi dati sono condivisi';

  @override
  String get dataSharingInfo =>
      'I tuoi dati sono condivisi solo con i commercianti secondo le necessità';

  @override
  String get shareWithDriver => 'Condividi con il driver';

  @override
  String get shareWithDriverDescription =>
      'Permettere ai conducenti di vedere la tua posizione durante i viaggi';

  @override
  String get shareWithMerchant => 'Condividi con Merchant';

  @override
  String get shareWithMerchantDescription =>
      'Consenti ai commercianti di vedere la vostra posizione per la consegna';

  @override
  String get backgroundLocation => 'Backgrounds Location';

  @override
  String get backgroundLocationDescription =>
      'Consentire l\'accesso della posizione quando l\'app è in background';

  @override
  String get backgroundLocationEnabled =>
      'Posizione di sfondo abilitata per un servizio migliore';

  @override
  String get locationPrivacyNote =>
      'I dati della tua posizione sono crittografati e utilizzati solo per fornire servizi di consegna e corsa.';

  @override
  String get deliveryUpdates => 'Aggiornamenti di consegna';

  @override
  String get deliveryUpdatesDescription =>
      'Ricevi notifiche sulle modifiche dello stato di consegna';

  @override
  String get chatMessages => 'Messaggi di chat';

  @override
  String get chatMessagesDescription =>
      'Ricevi notifica quando ricevi un messaggio';

  @override
  String get promotions => 'Promozioni';

  @override
  String get promotionsDescription => 'Ricevi offerte promozionali e sconti';

  @override
  String get securityAlerts => 'Avvisi di sicurezza';

  @override
  String get securityAlertsDescription =>
      'Ricevi notifiche sull\'attività sospetta';

  @override
  String get somethingWentWrong =>
      'Qualcosa e\' andato storto. Per favore riprovate.';

  @override
  String get locationPermissionRequired =>
      'Il permesso di localizzazione è richiesto';

  @override
  String get securityCenter => 'Centro di sicurezza';

  @override
  String get trustedDevices => 'Dispositivi fidati';

  @override
  String get mainSection => 'Principale';

  @override
  String get servicesSection => 'Servizi';

  @override
  String get servicesDirectorySubtitle =>
      'Servizi che ti semplificano la giornata';

  @override
  String get servicesDirectorySearchHint => 'Cerca un servizio...';

  @override
  String get servicesOpenNow => 'Aperto ora';

  @override
  String get servicesClosedNow => 'Chiuso';

  @override
  String get servicesDirections => 'Indicazioni';

  @override
  String get servicesCall => 'Chiama';

  @override
  String servicesCallWithNumber(String number) {
    return 'Chiama · $number';
  }

  @override
  String get servicesPharmacyPhoneNote =>
      'Prezzi e ordini si gestiscono con la farmacia per telefono';

  @override
  String get servicesMapNote =>
      'La mappa c\'è solo sulla scheda della farmacia. Tutto il resto è un pin e un indirizzo, più leggero su un telefono lento.';

  @override
  String get allServices => 'Tutti i servizi';

  @override
  String get providerServices => 'Servizi forniti';

  @override
  String get providerServicesHint =>
      'Seleziona uno o più — i tuoi servizi saranno mostrati ai clienti';

  @override
  String get bookingServices => 'Servizi di prenotazione';

  @override
  String get supportSection => 'Supporto';

  @override
  String get complaints => 'Reclami';

  @override
  String get complaintsManagement => 'Gestione dei reclami';

  @override
  String get noComplaints => 'Nessun reclamo ancora';

  @override
  String get noComplaintsDescription =>
      'I reclami compariranno qui una volta presentati.';

  @override
  String get submitComplaint => 'Inserire un reclamo';

  @override
  String get myComplaints => 'I miei reclami';

  @override
  String get suggestions => 'Suggerimenti';

  @override
  String get suggestionsProfileSubtitle =>
      'Condividi le tue idee per migliorare la piattaforma';

  @override
  String get newSuggestion => 'Nuovo suggerimento';

  @override
  String get mySuggestions => 'I miei suggerimenti';

  @override
  String get noSuggestions => 'Nessun suggerimento ancora';

  @override
  String get noSuggestionsDescription =>
      'I tuoi suggerimenti appariranno qui una volta inviati.';

  @override
  String get suggestionSubject => 'Oggetto';

  @override
  String get suggestionDescription => 'Scrivi il tuo suggerimento';

  @override
  String get suggestionCategory => 'Categoria';

  @override
  String get suggestionCategoryGeneral => 'Generale';

  @override
  String get suggestionCategoryApp => 'L\'app';

  @override
  String get suggestionCategoryFeature => 'Nuova funzionalità';

  @override
  String get suggestionCategoryPayment => 'Pagamento';

  @override
  String get suggestionCategoryOther => 'Altri';

  @override
  String get suggestionSubmit => 'Invia';

  @override
  String get suggestionSent => 'Il tuo suggerimento ci ha raggiunto, grazie';

  @override
  String get suggestionStatusPending => 'Nuovo';

  @override
  String get suggestionStatusReviewing => 'In rassegna';

  @override
  String get suggestionStatusAccepted => 'Accettato';

  @override
  String get suggestionStatusRejected => 'Rifiutato';

  @override
  String get suggestionStatusImplemented => 'Attuazione';

  @override
  String get suggestionResolutionNote => 'Nota di risoluzione';

  @override
  String get suggestionFromApp => 'Dall\'app';

  @override
  String get suggestionAppCustomer => 'Cliente';

  @override
  String get suggestionAppDriver => 'Corriere.';

  @override
  String get suggestionAppProvider => 'Venditore';

  @override
  String get suggestionAppAdmin => 'Admin';

  @override
  String get suggestionLinkedUrl => 'Emissione o attività linkata (https link)';

  @override
  String get suggestionOpenLink => 'Apri il link';

  @override
  String get suggestionLinkInvalid =>
      'Inserisci un link https valido o lascialo vuoto';

  @override
  String get suggestionLinkTooLong =>
      'Il collegamento deve essere di 500 caratteri o meno';

  @override
  String get suggestionSaveUnconfirmed =>
      'Non ho potuto confermare il salvataggio, potrebbe essere passato. Controlla la lista e riprova.';

  @override
  String get adminSuggestionsTitle => 'Suggerimenti dell\'utente';

  @override
  String get complaintType => 'Tipo di reclamo';

  @override
  String get complaintSubmitted => 'La denuncia presentata con successo';

  @override
  String get subject => 'Oggetto';

  @override
  String get priority => 'Priorità';

  @override
  String get addAdminNote => 'Aggiungi la nota di amministrazione';

  @override
  String get addNote => 'Aggiungi nota';

  @override
  String get escalationQueueTitle => 'Coda di escalation';

  @override
  String get escalationPending => 'Nessuna escalation in sospeso';

  @override
  String get noEscalationsDescription =>
      'Le escalation appariranno qui una volta sollevate.';

  @override
  String get tamperAlertsTitle => 'Alerts antimanomissione';

  @override
  String get clientPricedSection =>
      'Linee a prezzo di cassa (ultimi 30 giorni)';

  @override
  String get noTamperSignals =>
      'Nessun segnale di manomissione negli ultimi 30 giorni';

  @override
  String clientPricedRatioLabel(Object lines, Object pct, Object total) {
    return '$lines di $total righe prezzate dal cassiere ($pct%)';
  }

  @override
  String get bookingQuotePending => 'Prezzo citato al completamento';

  @override
  String get finalPriceLabel => 'Prezzo finale';

  @override
  String get finalPriceRequired =>
      'Inserisci il prezzo finale per completare questa prenotazione';

  @override
  String get bookingErrInvalidTransition =>
      'Questo cambiamento di stato non è consentito per questa prenotazione';

  @override
  String get bookingErrInvalidPrice =>
      'Inserire un prezzo valido superiore a zero';

  @override
  String get bookingErrNotYours => 'Questa prenotazione non è assegnata a te';

  @override
  String get bookingErrTerminal => 'Questa prenotazione è già chiusa';

  @override
  String get myBookings => 'Le mie prenotazioni';

  @override
  String get noBookingsYet => 'Nessuna prenotazione';

  @override
  String get escalationEscalate => 'Escala';

  @override
  String get escalationReason => 'Motivazione dell\'escalation';

  @override
  String get escalationReasonHint =>
      'Obbligatorio. Spiegare perché questo reclamo deve essere aumentato.';

  @override
  String get escalationRequired => 'Una ragione è necessaria per escalare';

  @override
  String get escalationFailed => 'Escalation fallito';

  @override
  String get escalationEscalatedSuccess => 'Lamentela escaldata';

  @override
  String get escalationAssignedTo => 'Assegnato a';

  @override
  String get escalationUnassigned => 'Non firmata';

  @override
  String get escalationScoped => 'Regionale';

  @override
  String get escalationGlobal => 'Globale';

  @override
  String get escalationOwnerQueue => 'La coda del proprietario';

  @override
  String get sanctions => 'Sanzioni';

  @override
  String get sanctionsManagement => 'Gestione delle sanzioni';

  @override
  String get generalPenalties => 'Penali generali';

  @override
  String get generalPenaltiesSubtitle =>
      'Penalità applicate su tutta la piattaforma. Solo l\'account proprietario può cambiarli.';

  @override
  String get cancelSuspensionPenalty => 'penalità di cancellazione ripetuta';

  @override
  String get cancelSuspensionPenaltyDescription =>
      'Sostiene l\'account cliente dopo la terza cancellazione nello stesso mese (indennità: 2).';

  @override
  String get refusalSuspensionPenalty =>
      'penalità di rifiuto di consegna ripetuta';

  @override
  String get refusalSuspensionPenaltyDescription =>
      'Sostiene l\'account cliente dopo il terzo rifiuto di consegna nello stesso mese (indennità: 2 avvisi).';

  @override
  String get editPenalty => 'Modifica della penalità';

  @override
  String get suspensionDaysLabel => 'Durata della sospensione (giorni)';

  @override
  String get penaltyChangeReasonHint => 'Motivo di cambiamento (opzionale)';

  @override
  String get penaltyUpdated => 'Penale aggiornato';

  @override
  String get ownerOnlyPenalties =>
      'L\'elenco generale delle sanzioni è disponibile solo per l\'account del proprietario.';

  @override
  String get invalidSuspensionDays =>
      'La durata deve essere compresa tra 1 e 365 giorni';

  @override
  String get noSanctions => 'Non ci sono ancora sanzioni';

  @override
  String get noSanctionsDescription =>
      'Le sanzioni appariranno qui una volta emesse.';

  @override
  String get activeOnly => 'Solo attivo';

  @override
  String get fineAmount => 'Importo massimo';

  @override
  String get inactive => 'Inattivo';

  @override
  String get notes => 'Osservazioni';

  @override
  String get noActiveDrivers => 'Nessun driver attivo';

  @override
  String get noActiveDriversDescription =>
      'Nessun driver con gli aggiornamenti recenti della posizione.';

  @override
  String get mapView => 'Visualizza mappa';

  @override
  String get mapApiKeyRequired => 'Chiave API mappa richiesta';

  @override
  String get activeDriversList => 'Driver attivi';

  @override
  String get supportChat => 'Chat di supporto';

  @override
  String get noChatRooms => 'Nessuna chat room';

  @override
  String get noChatRoomsDescription => 'Nessun supporto chat room disponibile.';

  @override
  String get chatRoom => 'Camera Chat';

  @override
  String get participants => 'partecipanti';

  @override
  String get noMessages => 'Nessun messaggio ancora';

  @override
  String get typeMessage => 'Digitare un messaggio...';

  @override
  String get closeChat => 'Chiudi Chat';

  @override
  String get closeChatConfirm =>
      'Sei sicuro di voler chiudere questa chiacchierata? La storia della conversazione verrà cancellata dopo 7 giorni.';

  @override
  String get closeChatConfirmTitle => 'Chiudi la chat';

  @override
  String get chatClosed => 'Questa chat è stata chiusa dal team di supporto.';

  @override
  String get chatClosedLabel => 'Chiuso';

  @override
  String get sendingMedia => 'Mandare i media...';

  @override
  String get sendImage => 'Invia immagine';

  @override
  String get sendVideo => 'Inviare video';

  @override
  String get sendVoiceMessage => 'Invia messaggio vocale';

  @override
  String get voiceRecording => 'Registrazione... rilascio per inviare';

  @override
  String get attachment => 'Allegamento';

  @override
  String get voiceMessage => 'Messaggio vocale';

  @override
  String welcomeCustomerMessage(Object name) {
    return 'Benvenuti a Delwaqty supporto! Io sono $name dal team di supporto e ti aiuterò a risolvere il tuo problema.';
  }

  @override
  String get welcomeSection => 'Dipartimento di supporto';

  @override
  String get tapToPlay => 'Toccare per giocare';

  @override
  String get tapToRecord => 'Tenere premuto per record';

  @override
  String get releaseToCancel => 'Rilasciare per annullare';

  @override
  String get voiceCallRequest => 'Richiesta chiamata vocale';

  @override
  String get callAccepted => 'Chiamata accettata';

  @override
  String get callDeclined => 'Chiamata declinata';

  @override
  String get acceptCall => 'Accettare';

  @override
  String get declineCall => 'Declinazione';

  @override
  String get endCall => 'Fine della chiamata';

  @override
  String get callingLabel => 'Chiamare...';

  @override
  String get callInProgress => 'Appello in corso';

  @override
  String get callDeclinedLabel => 'Chiamata declinata';

  @override
  String get callEndedLabel => 'Chiamata terminata';

  @override
  String get deleteChat => 'Cancellare la chat';

  @override
  String get deleteChatRefused =>
      'Questa conversazione non può essere eliminata: le chat degli ordini restano 30 giorni dopo la chiusura e l\'eliminazione è riservata al titolare o a un admin nel proprio ambito. Usa la chiusura.';

  @override
  String get deleteChatConfirmTitle => 'Eliminare la chat?';

  @override
  String get deleteChatConfirm =>
      'Questa chat e tutti i suoi messaggi verranno eliminati in modo permanente.';

  @override
  String get someoneIsTyping => 'Sto scrivendo...';

  @override
  String get chatSystemOwner => 'Proprietario del sistema';

  @override
  String get chatToday => 'Oggi';

  @override
  String get chatYesterday => 'Ieri';

  @override
  String get chatSearchInChat => 'Cerca in chat';

  @override
  String get chatMuteNotifications => 'Avvisi di messaggi muti';

  @override
  String get chatUnmuteNotifications => 'Avviso di messaggio indeterminato';

  @override
  String get chatSwipeToCancel => 'Swipe a sinistra per annullare';

  @override
  String get chatSwipeToCancelRtl => 'Swipe diritto di cancellazione';

  @override
  String get chatNoSearchResults =>
      'Nessun messaggio corrisponde alla tua ricerca';

  @override
  String get chatMuted => 'Silenziata';

  @override
  String get chatMuteScope =>
      'Silenzia messaggi avvisi all\'interno dell\'app solo';

  @override
  String get emoji => 'Emoji';

  @override
  String get openImage => 'Immagine aperta';

  @override
  String get downloadImage => 'Scarica';

  @override
  String get imageDownloaded => 'Salvataggio a';

  @override
  String get tapToStop => 'Toccare per fermare';

  @override
  String get customerLabel => 'Cliente';

  @override
  String get chatPermissions => 'Permessi di chat';

  @override
  String get chatPermissionsAdminSubtitle =>
      'Voce e media per tutti gli utenti';

  @override
  String get chatGlobalPermissions =>
      'Funzioni di chat globali (per tutti gli utenti)';

  @override
  String get chatGlobalPermissionsHint =>
      'Quando una funzione è spenta, il suo pulsante scompare da ogni chat di supporto.';

  @override
  String get chatVoiceEnabled => 'Messaggi vocali';

  @override
  String get chatVoiceEnabledHint =>
      'Consentire l\'invio di registrazioni vocali in chat.';

  @override
  String get chatMediaEnabled => 'Foto e video';

  @override
  String get chatMediaEnabledHint =>
      'Consentire l\'invio di immagini e video in chat.';

  @override
  String get chatSaved => 'Salvataggio';

  @override
  String get complaintNo => 'Lamenta no.';

  @override
  String get startChat => 'Avviare la chat';

  @override
  String get newChat => 'Nuova Chat';

  @override
  String get selectRecipient => 'Seleziona un membro con cui chattare';

  @override
  String get noMembersFound => 'Nessun membro trovato';

  @override
  String get chatOriginCustomer => 'Dal cliente';

  @override
  String get chatOriginDriver => 'Dalla consegna';

  @override
  String get chatOriginAdmin => 'Dal management';

  @override
  String get chatOriginProvider => 'Merchant (servizi)';

  @override
  String get originTag => 'Aperta da';

  @override
  String get noSupportRooms => 'Nessuna chat di supporto';

  @override
  String get startSupportChatDescription =>
      'Inizia una conversazione con il team di supporto.';

  @override
  String get editProfile => 'Modifica profilo';

  @override
  String get username => 'Nome utente';

  @override
  String get usernameInvalid =>
      'Nome utente deve essere 3-30 lettere, cifre o underscores, non solo cifre';

  @override
  String get usernameTaken => 'Questo nome utente è preso. Provane un altro.';

  @override
  String get changePhoto => 'Cambiare la foto';

  @override
  String get chooseFromGallery => 'Scegli dalla Galleria';

  @override
  String get takePhoto => 'Prendere la foto';

  @override
  String get pushNotificationsTitle => 'Spingere le notifiche';

  @override
  String get connectedDevices => 'Dispositivi collegati';

  @override
  String get notificationTitle => 'Titolo della notifica';

  @override
  String get notificationBody => 'Messaggio di notifica';

  @override
  String get targetTopic => 'Obiettivo';

  @override
  String get sendPushGuide =>
      'Componi il tuo messaggio, poi invialo dalla console Firebase o con il comando copiato.';

  @override
  String get copyCommand => 'Copiare il comando FCM';

  @override
  String get copiedToClipboard => 'Comando copiato a clipboard';

  @override
  String get sendNotification => 'Inviare la notifica';

  @override
  String get audience => 'Udienza di destinazione';

  @override
  String get audienceAll => 'Tutti gli utenti';

  @override
  String get audienceCustomer => 'Clienti';

  @override
  String get audienceDriver => 'Corrieri';

  @override
  String get audienceMerchant => 'Venditori';

  @override
  String get audienceAdmin => 'Admin';

  @override
  String get notificationType => 'Tipo di notifica';

  @override
  String get typeInfo => 'Info';

  @override
  String get typeWarning => 'Avvertenza';

  @override
  String get typeSuccess => 'Successo';

  @override
  String get typeReminder => 'Promemoria';

  @override
  String get deepLink => 'Deep Link (opzionale)';

  @override
  String sentToDevices(int count) {
    return 'Inviato a $count dispositivi';
  }

  @override
  String get sendFailed => 'Non inviare la notifica';

  @override
  String get loadDevicesFailed => 'Non caricare dispositivi collegati';

  @override
  String get broadcastNote =>
      'Notifica istantanea in-app consegnata in tempo reale ai dispositivi collegati tramite Supabase Realtime';

  @override
  String get devicesOnline => 'Online';

  @override
  String get devicesOffline => 'Offline';

  @override
  String get devicesReceived => 'Dispositivi ricevuti';

  @override
  String get deleteAllNotifications => 'Cancella tutto';

  @override
  String get deleteAllNotificationsConfirm => 'Eliminare tutte le notifiche?';

  @override
  String get deleteNotification => 'Eliminare la notifica';

  @override
  String get chat => 'Chat';

  @override
  String get messagesTooltip => 'Messaggi';

  @override
  String get opTitle => 'Pagamenti';

  @override
  String get opOrderTotal => 'Ordine totale';

  @override
  String get opDeposit => 'Deposito richiesto';

  @override
  String get opDepositNone => 'Nessun deposito richiesto';

  @override
  String get opPaid => 'Pagato';

  @override
  String get opPendingConfirm => 'Attendere la conferma';

  @override
  String get opRemaining => 'Rimanere';

  @override
  String get opPayDeposit => 'Deposito di pagamento';

  @override
  String get opPayRemaining => 'Paga restante';

  @override
  String get opAmountSent => 'Importo inviato';

  @override
  String get opSendTo => 'Inviare i soldi a';

  @override
  String get opNoMerchantAccount =>
      'Il commerciante non ha ancora aggiunto i dettagli di pagamento. Messaggio loro da Supporto o la chat di ordine.';

  @override
  String get opSubmit => 'L\'ho mandato io';

  @override
  String get opSubmitted => 'Inviato. Il mercante lo confermerà.';

  @override
  String get opStatusPending => 'In attesa del mercante';

  @override
  String get opStatusConfirmed => 'Confermato';

  @override
  String get opStatusRejected => 'Rifiutato';

  @override
  String get opSetDeposit => 'Richiedi un deposito';

  @override
  String get opPercent => 'Percentuale';

  @override
  String get opFixedAmount => 'Importo fisso';

  @override
  String get opDepositSaved => 'Deposito salvato';

  @override
  String get opConfirmReceived => 'Conferma ricevuta';

  @override
  String get opReject => 'Rifiuta';

  @override
  String get opRejectReason => 'Motivo (opzionale)';

  @override
  String get opViewProof => 'Visualizza la prova';

  @override
  String get opMyAccounts => 'Dove i clienti ti pagano';

  @override
  String get opAddAccount => 'Aggiungi i dettagli del pagamento';

  @override
  String get opNoAccounts =>
      'Non ci sono ancora i dati di pagamento. Aggiungi il tuo numero InstaPay o Vodafone Cash in modo che i clienti sappiano dove inviare il deposito.';

  @override
  String get opPaymentsButton => 'Pagamenti';

  @override
  String get opAccountSaved => 'Salvataggio';

  @override
  String get opNoPayments => 'Nessun pagamento';

  @override
  String get topupNoReceiver =>
      'I dettagli di pagamento per questo metodo non sono stati ancora aggiunti. Si prega di scegliere un altro metodo o riprovare più tardi.';

  @override
  String get topupSendToTitle => 'Inviare i soldi a';

  @override
  String get shareMerchant => 'Condividi';

  @override
  String get deliveryFeeLabel => 'Tassa di consegna';

  @override
  String get minimumOrderLabel => 'Ordine minimo';

  @override
  String get estimatedDelivery => 'Consegna stimata';

  @override
  String get knowMore => 'Scopri di più';

  @override
  String get callNow => 'Chiama ora';

  @override
  String get getDirections => 'Ottieni indicazioni';

  @override
  String get similarMerchants => 'Prodotti simili';

  @override
  String get noSimilarMerchants => 'Nessun mercante simile trovato';

  @override
  String get businessInfo => 'Informazioni aziendali';

  @override
  String get reviewPlaceholder => 'Condividi la tua esperienza...';

  @override
  String searchInMerchant(Object name) {
    return 'Ricerca in: $name...';
  }

  @override
  String showingNProducts(Object count) {
    return 'Mostrare $count Articolo';
  }

  @override
  String get noResultsInMerchant => 'Nessun risultato trovato';

  @override
  String discountPercent(Object percent) {
    return '$percent% di sconto';
  }

  @override
  String get platformCredit => 'Regalo Delwaqty';

  @override
  String platformCreditAutoApplied(Object amount) {
    return 'Hai un regalo Delwaqty di $amount EGP. Viene detratto automaticamente da questo ordine.';
  }

  @override
  String get mostOrdered => 'Più ordinato';

  @override
  String get addedToCart => 'Aggiunto al carrello';

  @override
  String get options => 'Opzioni';

  @override
  String get calories => 'Calorie';

  @override
  String get ingredients => 'Gli ingredienti';

  @override
  String get preparationTime => 'Tempo di preparazione';

  @override
  String get warnings => 'Avvertenze';

  @override
  String get weight => 'Peso';

  @override
  String get expiryDate => 'Data di scadenza';

  @override
  String get storageInstructions => 'Istruzioni di stoccaggio';

  @override
  String get allergens => 'Allergeni';

  @override
  String get serviceDuration => 'Durata del servizio';

  @override
  String get whatsIncluded => 'Che cosa è incluso';

  @override
  String get biometricReason =>
      'Autentichezza con le tue impronte per continuare';

  @override
  String get biometricFailed =>
      'L\'autenticazione biometrica è fallita. Per favore riprovate.';

  @override
  String get biometricNotAvailable =>
      'L\'autenticazione biometrica non è disponibile su questo dispositivo';

  @override
  String get biometricLogin => 'Accedi con Fingerprint';

  @override
  String get biometricLoginDescription =>
      'Usa la tua impronta digitale per accedere rapidamente';

  @override
  String get fingerprintLogin => 'Accedi con Fingerprint';

  @override
  String get fingerprintLoginDescription =>
      'Usa la tua impronta digitale per accedere rapidamente';

  @override
  String get enableFingerprint => 'Abilita il login delle impronte digitali';

  @override
  String get fingerprintEnabled => 'Fingerprint login abilitato';

  @override
  String get fingerprintDisabled => 'Fingerprint login disabilitato';

  @override
  String get enterPasswordForFingerprint =>
      'Inserisci una volta la password per abilitare il login impronte digitali';

  @override
  String get enterEmailForFingerprint =>
      'Inserire la tua email prima di utilizzare il login impronte digitali';

  @override
  String get noBiometricAccountSaved =>
      'Nessun account salvato ha abilitato l\'accesso alle impronte digitali. Accedi e abilitalo in Impostazioni.';

  @override
  String get biometricNotEnrolled =>
      'Nessuna impronta digitale è iscritta su questo dispositivo. Aggiungi una Impostazioni del dispositivo per utilizzare il login delle impronte digitali.';

  @override
  String get enableBiometricPromptTitle =>
      'Abilitare il login delle impronte digitali?';

  @override
  String get enableBiometricPromptMessage =>
      'Ti piacerebbe abilitare il login delle impronte per la prossima volta?';

  @override
  String get enableBiometricConfirm => 'Abilitare';

  @override
  String get enableBiometricLater => 'Non ora.';

  @override
  String get biometricEnableFailed =>
      'Non poteva abilitare l\'accesso alle impronte digitali. Per favore riprovate.';

  @override
  String get biometricStaleCredentials =>
      'Il login biometrico è fallito. Il login salvato è stato ripristinato per la sicurezza. Si prega di accedere con la tua email e la password.';

  @override
  String get saveAccount => 'Salva account';

  @override
  String get savedAccounts => 'Account salvati';

  @override
  String get savedAccountsHint =>
      'Toccare un account salvato per accedere rapidamente';

  @override
  String get removeAccount => 'Rimuovere l\'account';

  @override
  String removeSavedAccountConfirm(Object email) {
    return 'Rimuovi $email? Il login di impronte digitali per questo account sarà disabilitato.';
  }

  @override
  String get accountSaved => 'Account salvato';

  @override
  String get accountRemoved => 'Account rimosso';

  @override
  String get selectAccountType => 'Scegli il tipo di account';

  @override
  String get accountTypeDescription => 'Selezionare come utilizzare Delwaqty';

  @override
  String get userTypeCustomer => 'Cliente';

  @override
  String get userTypeCustomerDesc => 'Ordina il tuo cibo ora';

  @override
  String get userTypeMerchant => 'Venditore';

  @override
  String get userTypeMerchantDesc => 'Vendi i tuoi prodotti con Delwaqty';

  @override
  String get userTypeDriver => 'Driver di consegna';

  @override
  String get userTypeDriverDesc => 'Fornire ordini e guadagnare con Delwaqty';

  @override
  String get userTypeProvider => 'Venditore';

  @override
  String get userTypeProviderDesc => 'Offri i tuoi servizi professionalmente';

  @override
  String get uploadIdCard => 'Scarica ID nazionale';

  @override
  String get uploadIdCardHint => 'Una foto chiara del tuo ID nazionale';

  @override
  String get uploadTradeLicense => 'Licenza di commercio di carico';

  @override
  String get uploadTradeLicenseHint =>
      'Una foto chiara della tua licenza commerciale';

  @override
  String get uploadDrivingLicenseHint =>
      'Una foto chiara della tua patente di guida';

  @override
  String get uploadProfilePhoto => 'Caricare foto personali';

  @override
  String get uploadProfilePhotoHint => 'Una recente foto personale';

  @override
  String get camera => 'Macchina fotografica';

  @override
  String get documentsRequired =>
      'ID e foto personali sono necessari per questo tipo di account';

  @override
  String get verificationPendingTitle => 'Account in verifica';

  @override
  String get verificationPendingMessage =>
      'Il tuo account è in revisione dall\'amministrazione, si prega di attendere.';

  @override
  String get verificationApproved => 'Approvato';

  @override
  String get verificationRejected => 'Rifiutato';

  @override
  String get adminVerifications => 'Verifiche';

  @override
  String get verificationRequests => 'Richieste di verifica';

  @override
  String get approve => 'Approvo';

  @override
  String get noVerificationRequests =>
      'Nessuna richiesta di verifica in sospeso';

  @override
  String get viewDocument => 'Visualizza documento';

  @override
  String get confirmApproveVerification =>
      'Approva questa richiesta di verifica?';

  @override
  String get confirmRejectVerification =>
      'Rifiutare questa richiesta di verifica?';

  @override
  String get approvalSuccessful => 'Account approvato';

  @override
  String get rejectionSuccessful => 'Account respinto';

  @override
  String get verificationDecisionFailed =>
      'Qualcosa e\' andato storto. Per favore riprovate.';

  @override
  String get idCard => 'ID nazionale';

  @override
  String get emailConfirmationTitle => 'Controlla la tua email';

  @override
  String get emailVerifiedTitle => 'La tua email è confermata';

  @override
  String get emailVerifiedBody =>
      'Grazie! La tua email è stata confermata con successo e il tuo account è ora attivato. Ora puoi firmare e goderti tutto Delwaqty servizi.';

  @override
  String get emailVerifiedOk => 'Continua';

  @override
  String get emailNotConfirmed =>
      'La tua email non è ancora confermata. Controlla la tua casella di posta e tocca il link di attivazione che abbiamo inviato. Ne hai ancora bisogno?';

  @override
  String get resendActivationEmail => 'Inviare e-mail di attivazione';

  @override
  String get documentsSectionTitle => 'Completa la tua verifica';

  @override
  String get documentsSectionMessage =>
      'Carica i tuoi documenti per inviare il tuo account per la revisione.';

  @override
  String get submitDocuments => 'Inviare documenti';

  @override
  String get documentsUploaded => 'Documenti caricati con successo';

  @override
  String get documentsUploadFailed =>
      'Non ha caricato i documenti. Per favore riprovate.';

  @override
  String get selectRegion => 'Seleziona la tua regione';

  @override
  String get regionSearchHint => 'Cerca governatorati, centri, villaggi';

  @override
  String get regions => 'Regioni';

  @override
  String get regionSaved => 'Regione salvata';

  @override
  String get regionSelectionFailed => 'Non poteva salvare la regione';

  @override
  String get regionUnavailable =>
      'Quella zona non e\' piu\' disponibile. Scegline un altro.';

  @override
  String get selectPlace => 'Seleziona questo posto';

  @override
  String get allOfEgypt => 'Tutto l\'Egitto';

  @override
  String get storefrontLocationRequired =>
      'Impostare prima la posizione del negozio sulla mappa, quindi salvare.';

  @override
  String get storefrontNoLocationBody =>
      'I clienti vicini non possono trovare il tuo negozio. Impostare il suo posto sulla mappa dalla pagina Storefront.';

  @override
  String get storefrontNoLocationTitle => 'Il tuo negozio non ha ancora luogo';

  @override
  String get subRegionsEmpty => 'Non ci sono sotto-regioni in questo luogo';

  @override
  String get regionDistrict => 'Distretto';

  @override
  String get regionCity => 'Città';

  @override
  String get regionNewCity => 'Nuova città';

  @override
  String get regionArea => 'Settore';

  @override
  String get notificationToday => 'Oggi';

  @override
  String get notificationYesterday => 'Ieri';

  @override
  String get notificationOlder => 'Vecchio';

  @override
  String get notificationPriorityHigh => 'Alto.';

  @override
  String get loadMore => 'Caricamento di più';

  @override
  String get campaignTitle => 'Campagna';

  @override
  String get campaignNotFound => 'Campagna non trovata';

  @override
  String get campaignStatus => 'Stato';

  @override
  String get campaignType => 'Tipologia';

  @override
  String get campaignDates => 'Date';

  @override
  String get campaignDescription => 'Designazione';

  @override
  String get adminCommandCenter => 'Centro di comando';

  @override
  String get adminMembers => 'Membri';

  @override
  String get adminUsersPage => 'Utenti';

  @override
  String get adminMerchants => 'Venditori';

  @override
  String get adminDrivers => 'Corrieri';

  @override
  String get permOrdersView => 'Visualizza gli ordini';

  @override
  String get permOrdersManage => 'Gestione degli ordini';

  @override
  String get adminOrdersPage => 'Ordini';

  @override
  String get adminDeliveries => 'Consegne';

  @override
  String get adminEscalations => 'Escalation';

  @override
  String get adminFinancialCenter => 'Centro finanziario';

  @override
  String get adminTransactionLedger => 'Transazione Ledger';

  @override
  String get adminWalletIntelligence => 'L\'Intelligence del Portafoglio';

  @override
  String get adminServicePerformance => 'Prestazioni di servizio';

  @override
  String get adminServices => 'Servizi';

  @override
  String get adminServiceCompletion => 'Completamento dei servizi';

  @override
  String get adminSLA => 'Aderenza SLA';

  @override
  String get adminServicePerformancePending =>
      'Dati delle prestazioni del servizio in sospeso';

  @override
  String get adminSLAPlaceholder => 'Dati SLA in sospeso';

  @override
  String get adminServiceCompletionPending =>
      'Dati di completamento del servizio in sospeso';

  @override
  String get adminAnalytics => 'Analisi';

  @override
  String get adminPushNotifications => 'Spingere le notifiche';

  @override
  String get adminDeliveryIntelligence => 'Intelligenza di consegna';

  @override
  String get adminMerchantIntelligence => 'Intelligence di Merchant';

  @override
  String get adminProviderIntelligence => 'Intelligence di Merchant';

  @override
  String get adminSettingsPage => 'Impostazioni delle impostazioni';

  @override
  String get adminSettingsMenu => 'Impostazioni menu';

  @override
  String get adminPlatformConfig => 'Impostazioni della piattaforma';

  @override
  String get adminMore => 'Azioni';

  @override
  String get adminQuickActions => 'Azioni rapide';

  @override
  String get adminOperationsSection => 'Operazioni';

  @override
  String get adminSupportSection => 'Supporto';

  @override
  String get adminFinancialSection => 'Finanziario';

  @override
  String get adminMarketingSection => 'Marketing';

  @override
  String get adminAdvancedSection => 'Avanzato';

  @override
  String get adminCollapse => 'Menù di amministratore di ricaduta';

  @override
  String get adminExpand => 'Menù di amministratore di Espandere';

  @override
  String get adminLeadershipSection => 'Leadership';

  @override
  String get adminMembersSection => 'Membri';

  @override
  String get adminPlatformSection => 'Piattaforma';

  @override
  String get adminAdministrationSection => 'Amministrazione';

  @override
  String get adminSettingsGroupSection => 'Impostazioni dell\'amministratore';

  @override
  String get adminShellMenu => 'Menu di amministrazione';

  @override
  String get adminCommissions => 'Commissioni';

  @override
  String get adminCommissionManagement => 'Commissioni';

  @override
  String get adminCommissionManagementDesc =>
      'Configurare le regole della commissione attiva per ogni tipo di account, tipo di servizio e categoria di servizio';

  @override
  String get adminApprovals => 'Approvazioni';

  @override
  String get adminApprovalsCenter => 'Centro di omologazione';

  @override
  String get adminApprovalsCenterDesc =>
      'Decidi in attesa di richieste di approvazione di amministrazione, cancellazione dei membri, sanzione, campagna e configurazione';

  @override
  String get adminPersonalSettings => 'Impostazioni personali';

  @override
  String get adminPersonalSettingsDesc =>
      'Preferenze memorizzate su questo dispositivo';

  @override
  String get adminGlobalSettings => 'Impostazioni della piattaforma globale';

  @override
  String get adminGlobalSettingsDesc =>
      'Configurazione su piattaforma che influisce su ogni amministratore';

  @override
  String get adminLanguage => 'Lingua di amministrazione';

  @override
  String get adminLanguageDesc =>
      'Indipendentemente dalla lingua dell\'app. Arabo per impostazione predefinita';

  @override
  String get commissionAccountGroup => 'Tipi di account';

  @override
  String get commissionServiceTypeGroup => 'Tipi di servizio';

  @override
  String get commissionServiceTypeCourier => 'Corriere';

  @override
  String get commissionServiceTypeDocumentDelivery => 'Consegna dei documenti';

  @override
  String get commissionServiceTypeFlowerDelivery => 'Consegna dei fiori';

  @override
  String get commissionServiceTypeFoodDelivery => 'Consegna del cibo';

  @override
  String get commissionServiceTypeGroceryDelivery => 'Consegna a domicilio';

  @override
  String get commissionServiceTypeMarketplaceDelivery =>
      'Consegna del posto di mercato';

  @override
  String get commissionServiceTypePackageDelivery => 'Consegna del pacchetto';

  @override
  String get commissionServiceTypeRetailDelivery => 'Consegna al dettaglio';

  @override
  String get commissionServiceTypeRide => 'Corsa';

  @override
  String get commissionServiceCategoryGroup => 'Categorie di servizio';

  @override
  String get commissionChange => 'Tasso di cambio';

  @override
  String get commissionNewRate => 'Tasso nuovo (%)';

  @override
  String get commissionRateHint => 'Tasso tra 0 e 50';

  @override
  String get commissionSave => 'Tasso di risparmio';

  @override
  String get commissionRateUpdated => 'Tasso della Commissione aggiornato';

  @override
  String get commissionRateFailed =>
      'Non è riuscito ad aggiornare il tasso di commissione';

  @override
  String get commissionEffectiveFrom => 'Efficace da';

  @override
  String commissionScheduled(String rate, String date) {
    return 'Programmato: $rate% dal $date';
  }

  @override
  String get commissionNoExpiry => 'Nessuna scadenza';

  @override
  String get commissionActive => 'Attivo';

  @override
  String get commissionHistory => 'Storia';

  @override
  String get commissionAccountCustomer => 'Clienti';

  @override
  String get commissionAccountAdmin => 'Personale di piattaforma';

  @override
  String get commissionAccountDriver => 'Corrieri';

  @override
  String get commissionAccountProvider => 'Venditori';

  @override
  String get commissionAccountMerchant => 'Venditori';

  @override
  String get commissionCategoryRestaurant => 'Ristoranti';

  @override
  String get commissionCategoryGrocery => 'Grocerie';

  @override
  String get commissionCategoryMarketplace => 'Mercato';

  @override
  String get commissionCategoryPlumbing => 'Idraulica';

  @override
  String get commissionCategoryElectrical => 'Elettricità';

  @override
  String get commissionCategoryCleaning => 'Pulizia';

  @override
  String get approvalRequest => 'Richiesta di approvazione';

  @override
  String get approvalRequests => 'Richieste di approvazione';

  @override
  String get approvalDecide => 'Decidi';

  @override
  String get approveRequest => 'Approvo';

  @override
  String get rejectRequest => 'Rifiuta';

  @override
  String get rejectionReasonHint => 'La reiezione richiede un motivo';

  @override
  String get approvalApproved => 'Approvato';

  @override
  String get approvalRejected => 'Rifiutato';

  @override
  String get approvalPending => 'In attesa';

  @override
  String get approvalRequestApproved => 'Richiesta approvata';

  @override
  String get approvalRequestRejected => 'Richiesta respinta';

  @override
  String get approvalConfirmApprove => 'Approva questa richiesta?';

  @override
  String get approvalConfirmReject => 'Rifiutate questa richiesta?';

  @override
  String get approvalDecisionFailed => 'Non ha deciso la richiesta';

  @override
  String get requestedBy => 'Richiesta da';

  @override
  String get requester => 'Richiesta';

  @override
  String get reason => 'Motivazione';

  @override
  String get noPendingApprovals =>
      'Nessuna richiesta di approvazione in sospeso';

  @override
  String get reqTypeAdminCreate => 'Creare un amministratore';

  @override
  String get reqTypeAdminRole => 'Cambiamento di ruolo dell\'amministratore';

  @override
  String get reqTypeAdminRegion => 'Cambiamento della regione di Admin';

  @override
  String get reqTypeAdminSupervisor => 'Cambio di supervisione';

  @override
  String get reqTypeAdminDeactivate => 'Disattivare admin';

  @override
  String get reqTypeCampaign => 'Approvazione della campagna';

  @override
  String get reqTypeMemberBan => 'Divieto di soggiorno';

  @override
  String get reqTypeMemberDelete => 'Cancellazione dei membri';

  @override
  String get reqTypeOfferApprove => 'Omologazione offerta';

  @override
  String get reqTypeOfferPublish => 'L\'offerta pubblica';

  @override
  String get reqTypeRewardConfig => 'Modifica configurazione premi';

  @override
  String get periodToday => 'Oggi';

  @override
  String get periodWeek => 'Questa settimana';

  @override
  String get periodMonth => 'Questo mese';

  @override
  String get periodQuarter => 'Questo trimestre';

  @override
  String get periodAll => 'Tutti';

  @override
  String get dashGroupPlatform => 'Piattaforma';

  @override
  String get dashGroupOperations => 'Operazioni';

  @override
  String get dashGroupFinancial => 'Finanziario';

  @override
  String get dashGroupRisk => 'Rischio';

  @override
  String get kpiTotalUsers => 'Totale utenti';

  @override
  String get kpiActiveMerchants => 'Venditori attivi';

  @override
  String get kpiOnlineDrivers => 'Autisti online';

  @override
  String get kpiPendingVerification => 'Verifiche di pagamento';

  @override
  String get kpiTotalOrders => 'Totale ordini';

  @override
  String get kpiOpenComplaints => 'Lamentele aperte';

  @override
  String get kpiActiveSanctions => 'Sanzioni attive';

  @override
  String get kpiTotalGmv => 'Totale GMV';

  @override
  String get kpiPlatformCommission => 'Commissioni della piattaforma';

  @override
  String get kpiWalletLiability => 'Responsabilità del portafoglio';

  @override
  String get kpiPaymentFailures => 'Fallimenti di pagamento';

  @override
  String get kpiPendingWithdrawals => 'Ritiri di attesa';

  @override
  String get kpiCancelledOrders => 'Ordini annullati';

  @override
  String get kpiPendingOrders => 'Ordini di pagamento';

  @override
  String get revenueGmv => 'Totale GMV';

  @override
  String get revenuePlatformCommission => 'Commissioni della piattaforma';

  @override
  String get revenueDeliveryGmv => 'Forniture GMV';

  @override
  String get operationalAlertsTitle => 'Avvisi operativi';

  @override
  String get noOperationalAlerts => 'Nessun avviso';

  @override
  String get platformHealthy => 'La piattaforma funziona normalmente';

  @override
  String get allGovernorates => 'Tutti i governatorati';

  @override
  String get weeksAgo => 'sett. fa';

  @override
  String get recentActivityTitle => 'Attività recenti';

  @override
  String get memberNotFound => 'Iscritto non trovato';

  @override
  String get memberNotFoundMessage =>
      'Questo membro non esiste o non ha accesso.';

  @override
  String get unnamed => 'Senza nome';

  @override
  String get onlineBadge => 'online';

  @override
  String lastSeenLabel(Object time) {
    return 'Ultimo accesso: $time';
  }

  @override
  String get identitySection => 'Identità';

  @override
  String get userTypeLabel => 'Tipo utente';

  @override
  String get avatarUrl => 'URL Avatar';

  @override
  String get tradeLicense => 'Licenza commerciale';

  @override
  String get verificationSection => 'Verifica';

  @override
  String get failedToLoad => 'Non caricata';

  @override
  String get noVerificationAttempts => 'Nessun tentativo di verifica';

  @override
  String get attempts => 'Tentativi';

  @override
  String get reviewedBy => 'Commento rilasciato da';

  @override
  String get approveVerification => 'Verifica approssimata';

  @override
  String get rejectVerification => 'Rifiutare la verifica';

  @override
  String get approvalNote => 'Nota di approvazione opzionale';

  @override
  String get rejectionReasonRequired => 'Motivo di iniezione *';

  @override
  String get locationSection => 'Posizione';

  @override
  String get governorate => 'Governatorato';

  @override
  String get coordinates => 'Coordinate';

  @override
  String get lastLocationUpdate => 'Ultimo aggiornamento della posizione';

  @override
  String get activityTimelineSection => 'Cronologia delle attività';

  @override
  String get failedToLoadTimeline => 'Non caricate la linea temporale';

  @override
  String get noEventsYet => 'Nessun evento ancora';

  @override
  String get totalSpending => 'Spese totali';

  @override
  String get deliveriesSection => 'Liberazioni';

  @override
  String get merchantOrdersSection => 'Ordini venditorili';

  @override
  String get jobsSection => 'Lavori';

  @override
  String get ordersRequestsSection => 'Ordini e richieste';

  @override
  String get responseRate => 'Tasso di risposta';

  @override
  String get completionRate => 'Tasso di completamento';

  @override
  String get serviceArea => 'Area di servizio';

  @override
  String get walletFinancialsSection => 'Portafoglio e finanze';

  @override
  String get failedToLoadFinancials => 'Non è riuscito a caricare i finanziari';

  @override
  String get noFinancialData => 'Nessun dato finanziario';

  @override
  String get balance => 'Saldo';

  @override
  String get availableStat => 'Disponibile';

  @override
  String get totalEarned => 'Totale accumulato';

  @override
  String get withdrawnStat => 'Prelevato';

  @override
  String get commissionsStat => 'Commissioni';

  @override
  String get refunds => 'Rimborsi';

  @override
  String get earningsCommissionsSection => 'Guadagni e Commissioni';

  @override
  String get noEarningsData => 'Nessun dato di guadagno';

  @override
  String get driverNetEarningsRecent =>
      'Retribuzioni nette (escursioni incentrate)';

  @override
  String get driverTripNetEarnings => 'Retribuzioni di viaggio (net)';

  @override
  String get driverEarningsAdjustments => 'Aggiustazioni (correzioni)';

  @override
  String get driverTotalEarnings => 'Totale degli utili';

  @override
  String get grossEarnings => 'Guarnizioni lorde';

  @override
  String get commissionRate => 'Tasso della Commissione';

  @override
  String get netEarnings => 'Guadagni netti';

  @override
  String get paid => 'Pagato';

  @override
  String get complaintsSection => 'Reclami';

  @override
  String get noComplaintsFound => 'Nessun reclamo trovato';

  @override
  String get resolvedStat => 'Risolto';

  @override
  String get escalated => 'Escalation';

  @override
  String get urgent => 'Urgente';

  @override
  String get latestComplaints => 'Ultimi reclami';

  @override
  String get noSupportConversations => 'Nessuna conversazione di supporto';

  @override
  String get conversations => 'Conversazioni';

  @override
  String get emergencyStat => 'Emergenza';

  @override
  String get sanctionsSection => 'Sanzioni';

  @override
  String get activeSanctions => 'Sanzioni attive';

  @override
  String get issueSanction => 'Sanzione di emissione';

  @override
  String get sanctionType => 'Tipologia';

  @override
  String get warning => 'Avvertenza';

  @override
  String get fine => 'Bene.';

  @override
  String get suspension => 'Sospensione';

  @override
  String get temporaryBan => 'Banaggio temporaneo';

  @override
  String get permanentBan => 'Banto permanente';

  @override
  String get enterSanctionReason => 'Inserire la ragione per la sanzione';

  @override
  String get issue => 'Fascicolo';

  @override
  String get sanctionIssued => 'Sanzione emessa';

  @override
  String issuedBy(Object issuer) {
    return 'di $issuer';
  }

  @override
  String get revoke => 'Revoca';

  @override
  String get revokeSanction => 'Sanzione di avorio';

  @override
  String revokeQuestion(Object type) {
    return 'Revocare $type?';
  }

  @override
  String get enterRevocationReason => 'Inserisci motivo di revoca';

  @override
  String get sanctionRevoked => 'Sanzione revocata';

  @override
  String get documentsSection => 'Documenti';

  @override
  String get documentSubmitted => 'presentato';

  @override
  String get adminActionsSection => 'Azioni di amministratore';

  @override
  String get verificationDecision => 'Decisione di verifica';

  @override
  String get restrictAccount => 'Limita account';

  @override
  String get suspendAccount => 'Sospendere account';

  @override
  String get restoreAccount => 'Ripristino dell\'account';

  @override
  String actionAccountTitle(Object action) {
    return '$action Account';
  }

  @override
  String actionConfirmMessage(Object action) {
    return 'Sei sicuro di voler $action questo account?';
  }

  @override
  String get enterReason => 'Inserisci il motivo';

  @override
  String get restorationUnsupported =>
      'Il ripristino non è supportato tramite l\'API; contattare il proprietario per ripristinare l\'account';

  @override
  String accountActionCompleted(Object action) {
    return 'Account $action completato';
  }

  @override
  String failedWithError(Object error) {
    return 'Non sono riuscito: $error';
  }

  @override
  String get submitDeletionRequest => 'Invia richiesta di cancellazione';

  @override
  String get deletionRequestSubmitted =>
      'Richiesta di cancellazione presentata per approvazione';

  @override
  String get deleteAccountMessage =>
      'Questo disattiva definitivamente il membro e anonimizza i propri dati personali. Una richiesta di approvazione è presentata per la revisione.';

  @override
  String memberEmailLabel(Object email) {
    return 'E-mail degli utenti: $email';
  }

  @override
  String get allUsersSafe =>
      'Tutti gli utenti della piattaforma sono al sicuro';

  @override
  String get noCriticalAlerts => 'Nessuna segnalazione critica';

  @override
  String get noCriticalIssues =>
      'Nessun problema critico richiede un intervento';

  @override
  String get timeNow => 'Ora.';

  @override
  String sinceMinutes(Object count) {
    return 'Da $count min';
  }

  @override
  String sinceHours(Object count) {
    return 'Da $count h';
  }

  @override
  String sinceDays(Object count) {
    return 'Da $count g';
  }

  @override
  String get driversSection => 'Corrieri';

  @override
  String get totalDrivers => 'Totale driver';

  @override
  String get verifiedStat => 'Verificato';

  @override
  String get deliveryPerformance => 'Prestazioni di consegna';

  @override
  String get driverEarnings => 'Retribuzioni del conducente';

  @override
  String get withdrawalsSection => 'Ritiri';

  @override
  String pendingWithdrawalsCount(Object count) {
    return '$count ritiri in sospeso';
  }

  @override
  String paidWithdrawalsCount(Object count) {
    return '$count prelievi versati';
  }

  @override
  String get revenueSummary => 'Riepilogo delle entrate';

  @override
  String get commissionRules => 'Regole della Commissione';

  @override
  String get returnsLabel => 'Resi';

  @override
  String get commissionRate3 => 'Commissione del 3%';

  @override
  String get realizedStat => 'Realizzazione';

  @override
  String activeRulesCount(Object count) {
    return 'Regole attive ($count)';
  }

  @override
  String get serviceBookingType => 'Servizio';

  @override
  String get amount => 'Importo';

  @override
  String get commissionLabel => 'Commissione';

  @override
  String get netLabel => 'Rete di rete';

  @override
  String get totalLiability => 'Totale responsabilità';

  @override
  String get merchantsByType => 'Venditori per tipo';

  @override
  String get providersByCategory => 'Venditori per categoria';

  @override
  String get bookingsByCategory => 'Prenotazioni per categoria';

  @override
  String get typeLabel => 'Tipologia';

  @override
  String get statusLabel => 'Stato';

  @override
  String get completedDeliveries => 'Consegna completata';

  @override
  String get pendingDeliveries => 'Spese di prestito';

  @override
  String get cancelledDeliveries => 'Spedizioni cancellate';

  @override
  String get deliveryGmv => 'Forniture GMV';

  @override
  String get pendingWithdrawalsAmount => 'Importo dei prelievi in attesa';

  @override
  String get paidWithdrawalsAmount => 'Importo dei prelievi versati';

  @override
  String get status => 'Stato';

  @override
  String get region => 'Regione';

  @override
  String get history => 'Storia';

  @override
  String get lastSeen => 'Ultimo accesso';

  @override
  String get reasonRequired => 'Motivo *';

  @override
  String get restrict => 'Restrizione';

  @override
  String get restore => 'Ripristino';

  @override
  String get submitted => 'Inviato';

  @override
  String get activeStat => 'Attivo';

  @override
  String expiresIn(Object expiry) {
    return 'scade $expiry';
  }

  @override
  String get onlineStat => 'Online';

  @override
  String get pendingStat => 'In attesa';

  @override
  String get unverified => 'Non verificato';

  @override
  String get newest => 'Nuovo';

  @override
  String get oldest => 'Il più vecchio';

  @override
  String get applyFilters => 'Applicare filtri';

  @override
  String get failedToLoadMembers => 'Non è riuscito a caricare i membri';

  @override
  String get tryAdjustingSearch => 'Prova a regolare la ricerca o i filtri.';

  @override
  String get memberProfile => 'Profilo utente';

  @override
  String get sanctionTypeLabel => 'Tipo di sanzione';

  @override
  String get durationDays => 'Durata (giorni)';

  @override
  String get contact => 'Contatto';

  @override
  String roleValueLabel(Object role) {
    return 'Ruolo: $role';
  }

  @override
  String get noActiveSanctions => 'Nessuna sanzione attiva';

  @override
  String get timeline => 'Cronologia';

  @override
  String get memberOperationsCenter => 'Centro Operazioni membri';

  @override
  String get selectMemberHint =>
      'Selezionare un membro per visualizzare i dettagli';

  @override
  String get allRoles => 'Tutti i ruoli';

  @override
  String get nameLabel => 'Nome';

  @override
  String get retryLabel => 'Recuperare';

  @override
  String failedToIssueSanction(Object error) {
    return 'Non ha emesso la sanzione: $error';
  }

  @override
  String failedToRevoke(Object error) {
    return 'Non revocato: $error';
  }

  @override
  String get amountDollars => 'Importo (\$)';

  @override
  String get homeServiceCategoryPlumbing => 'Idraulica';

  @override
  String get homeServiceCategoryElectrical => 'Elettricità';

  @override
  String get homeServiceCategoryCarpentry => 'Carpenteria';

  @override
  String get homeServiceCategoryACMaintenance => 'Manutenzione AC';

  @override
  String get homeServiceCategoryPainting => 'Pittura';

  @override
  String get homeServiceCategoryCleaning => 'Pulizia';

  @override
  String get homeServiceCategoryPestControl => 'Controllo dei parassiti';

  @override
  String get homeServiceCategoryApplianceRepair =>
      'Riparazione dell\'appliance';

  @override
  String get homeServiceCategoryOther => 'Altri servizi';

  @override
  String get bookingSentSuccessfully => 'Prenotazione inviata con successo';

  @override
  String get bookingErrorTryAgain => 'Errore, riprovare';

  @override
  String get chooseServiceProvider => 'Scegli il commerciante';

  @override
  String get errorTitle => 'Errore';

  @override
  String get failedToLoadProviders => 'Non ha caricato i commercianti';

  @override
  String get noProvidersAvailable => 'Nessun commerciante disponibile';

  @override
  String get noAvailableProviders => 'Nessun commerciante disponibile trovato';

  @override
  String get dateAndTimeOfBooking => 'Data e ora della prenotazione';

  @override
  String get problemDescription => 'Descrizione del problema';

  @override
  String get explainProblemDetail => 'Spiegare il problema in dettaglio...';

  @override
  String get additionalNotesOptional => 'Note aggiuntive (opzionale)';

  @override
  String get confirmBooking => 'Conferma della prenotazione';

  @override
  String get deleteAccountDirectMessage =>
      'Come il proprietario, questo account verrà cancellato in modo permanente.';

  @override
  String get deleteNow => 'Cancella ora';

  @override
  String get memberDeletedSuccessfully => 'Account cancellato con successo';

  @override
  String ownerPermanentDeleteConfirm(Object name) {
    return 'Membro $name sarà definitivamente rimosso dalla piattaforma e non può tornare. Questo non può essere annullato.';
  }

  @override
  String get profileUpdated => 'Profilo aggiornato';

  @override
  String get verificationDecisionSuccessful => 'Decisione di verifica salvata';

  @override
  String get adminProfile => 'Profilo di amministratore';

  @override
  String get adminEarnings => 'I miei guadagni';

  @override
  String get adminEarningsDesc =>
      'Entrate guadagnate dalla vostra regione gestita';

  @override
  String get adminRole => 'Ruolo';

  @override
  String get adminPosition => 'Posizione';

  @override
  String get adminAssignedRegion => 'Regione assegnata';

  @override
  String get totalEarnings => 'Guadagni totali';

  @override
  String get platformRevenueShare => 'Condividi sui ricavi della piattaforma';

  @override
  String get regionPerformance => 'Prestazioni regionali';

  @override
  String get assignSubAdmin => 'Assegna sub-admin';

  @override
  String get revokePermission => 'Revoca permesso';

  @override
  String get grantPermission => 'Permesso di concessione';

  @override
  String get permissionNeedsAdminRoleFirst =>
      'Scegli prima un ruolo di amministratore (passo 1). Le autorizzazioni non sono concesse automaticamente a un membro non amministratore.';

  @override
  String get permissionGrantNeedsAdminRoleHint =>
      'Concedere un nuovo permesso ha bisogno di un ruolo di amministratore prima (passo 1). Le autorizzazioni già concesse possono ancora essere revocate.';

  @override
  String get permissionDelegation => 'Delegazione delle autorizzazioni';

  @override
  String get deletionApprovalPending => 'Delezione Approval Pending';

  @override
  String get approveDeletion => 'Cancellazione approssimata';

  @override
  String get rejectDeletion => 'Rifiutare la delezione';

  @override
  String get deletionApproved => 'Approvata la cancellazione';

  @override
  String get deletionRejected => 'Cancellazione respinta';

  @override
  String get pendingDeletions => 'Delezioni in sospeso';

  @override
  String get ownerFullAccess => 'Accesso completo (proprio)';

  @override
  String get governorateAdmin => 'Amministratore governativo';

  @override
  String get centerAdmin => 'Amministratore di centro';

  @override
  String get villageAdmin => 'Amministrazioni di villaggio';

  @override
  String get countryAdmin => 'Amministrazioni nazionali';

  @override
  String get regionGovernorate => 'Governatorato';

  @override
  String get regionCenter => 'Centro';

  @override
  String get regionVillage => 'Villaggio';

  @override
  String get regionEzba => 'Ezba';

  @override
  String get regionNagaa => 'Nagaa';

  @override
  String get regionCountry => 'Paese';

  @override
  String get assignRegion => 'Assegnazione Regione';

  @override
  String get selectGovernorate => 'Seleziona Governatorato';

  @override
  String get selectCenter => 'Seleziona il centro';

  @override
  String get selectVillage => 'Seleziona Vills';

  @override
  String get noAdmins => 'Nessun amministratore trovato';

  @override
  String get noPendingDeletions => 'Nessuna cancellazione in sospeso';

  @override
  String get allCaughtUp => 'Tutti in trappola!';

  @override
  String get deviceUnlockTitle => 'Sblocca l\'app';

  @override
  String get deviceUnlockSubtitle =>
      'Accedi con la tua impronta digitale, dispositivo PIN o viso';

  @override
  String get deviceUnlockAction => 'Sbloccaggio';

  @override
  String get deviceUnlockAnotherAccount => 'Utilizzare un altro account';

  @override
  String get deviceUnlockFailed => 'Sbloccare fallito, riprovare';

  @override
  String get deviceUnlockLockedOut =>
      'Troppi tentativi di dispositivo, utilizzare la password';

  @override
  String get deviceUnlockNotEnrolled =>
      'Nessuna credenziale biometrica o del dispositivo iscritta';

  @override
  String get deviceUnlockStale =>
      'Le credenziali salvate non sono valide, accedi con la password';

  @override
  String get deviceUnlockSignOutFailed =>
      'Non poteva firmare su questo telefono. Riprova, o chiudi e riaprisci l\'app.';

  @override
  String get adminMgmtList => 'Gestione degli amministratori';

  @override
  String get adminMgmtRefresh => 'Aggiorna';

  @override
  String get adminMgmtCreate => 'Creare Admin';

  @override
  String get adminMgmtSearch => 'Ricerca di amministratori...';

  @override
  String get adminMgmtFilterRole => 'Ruolo';

  @override
  String get adminMgmtFilterStatus => 'Stato';

  @override
  String get adminMgmtFilterRegion => 'Regione';

  @override
  String get adminMgmtAll => 'Tutti';

  @override
  String get adminMgmtRoleOwner => 'Proprietario';

  @override
  String get adminMgmtRoleAdmin => 'Admin';

  @override
  String get adminMgmtRoleCountryAdmin => 'Paese di amministrazione';

  @override
  String get adminMgmtRoleGovernorateAdmin => 'Governatorato amministratore';

  @override
  String get adminMgmtRoleCenterAdmin => 'Centro di amministrazione';

  @override
  String get adminMgmtRoleVillageAdmin => 'Adattatore di villaggio';

  @override
  String get adminMgmtVerificationGrantOwnerOnly =>
      'Questo amministratore detiene la borsa di verifica. Solo il proprietario può demolirli o disattivarli.';

  @override
  String get adminMgmtPermSearch => 'Permessi di ricerca...';

  @override
  String get adminOwnerCheckFailed =>
      'Non è possibile verificare se sei il proprietario. I permessi di proprietà-solo non sono offerti fino a quando il controllo del proprietario non ha successo; altre azioni vengono controllate quando li provi.';

  @override
  String get adminPromoteRegionRequired =>
      'Scegliere una regione prima — un amministratore senza una regione è unscoped.';

  @override
  String get adminPromotePermsLoadFailed =>
      'Non poteva caricare le autorizzazioni attuali. Riprova prima di salvare.';

  @override
  String get adminForbiddenTitle => 'Non consentito';

  @override
  String get adminForbiddenBody =>
      'Non hai il permesso di aprire questa sezione.';

  @override
  String get adminMgmtListCapHint =>
      'Mostrando i primi 200 amministratori. Usa la ricerca per trovare altri.';

  @override
  String get adminWalletConfirmTitle => 'Confermare il trasferimento';

  @override
  String get adminWalletLookupFirst =>
      'Controlla prima il titolare dell’account, poi conferma.';

  @override
  String adminWalletConfirmBody(String amount, String holder, String balance) {
    return 'Applicare $amount al portafoglio di $holder? Il nuovo equilibrio sarà $balance.';
  }

  @override
  String get adminWalletInsufficientBalance =>
      'Questo debito è più grande del saldo corrente, quindi sarebbe respinto.';

  @override
  String get adminWalletLookupForbidden =>
      'Solo il proprietario può cercare portafogli.';

  @override
  String get adminWalletAccountNotFound =>
      'Nessun account è stato trovato per questo documento.';

  @override
  String get memberRestoreSuccess => 'Account ripristinato';

  @override
  String get memberRestoreFailed => 'Non è possibile ripristinare l\'account';

  @override
  String get adminMgmtStatusActive => 'Attivo';

  @override
  String get adminMgmtStatusInactive => 'Inattivo';

  @override
  String get adminMgmtSortCreated => 'Nuovo';

  @override
  String get adminMgmtSortName => 'Nome';

  @override
  String get adminMgmtSortRole => 'Ruolo';

  @override
  String get adminMgmtRegion => 'Regione';

  @override
  String get adminMgmtUnknown => 'Sconosciuto';

  @override
  String get adminMgmtPage => 'Pagina';

  @override
  String get adminMgmtNoAdmins => 'Nessun amministratore trovato';

  @override
  String get adminMgmtFailed => 'Operazione fallita';

  @override
  String get adminMgmtCreateTitle => 'Creare account di amministrazione';

  @override
  String get adminMgmtFullName => 'Nome completo';

  @override
  String get adminMgmtEmail => 'Email';

  @override
  String get adminMgmtFullNameRequired => 'Il nome completo è richiesto';

  @override
  String get adminMgmtEmailInvalid => 'Inserisci un\'email valida';

  @override
  String get adminMgmtPassword => 'Password';

  @override
  String get adminMgmtPasswordHint => 'Almeno 8 caratteri';

  @override
  String get adminMgmtSelectSupervisor => 'Seleziona il supervisore';

  @override
  String get adminMgmtSelectRegion => 'Seleziona la regione';

  @override
  String get adminMgmtNone => 'Nessuno';

  @override
  String get adminMgmtCancel => 'Annulla';

  @override
  String get adminMgmtCreateSuccess => 'Account amministratore creato';

  @override
  String get adminMgmtProfile => 'Profilo di amministratore';

  @override
  String get adminMgmtIdentity => 'Identità';

  @override
  String get adminMgmtAccountStatus => 'Stato dell\'account';

  @override
  String get adminMgmtLastActivity => 'Ultima attività';

  @override
  String get adminMgmtNotTracked => 'Non rintracciato';

  @override
  String get adminMgmtHierarchy => 'Gerarchia';

  @override
  String get adminMgmtSupervisor => 'Consigliere';

  @override
  String get adminMgmtChangeSupervisor => 'Supervisione';

  @override
  String get adminMgmtRegionScope => 'Regione Ambito';

  @override
  String get adminMgmtScopeSelf => 'Solo se stessi';

  @override
  String get adminMgmtScopeDescendants => 'Auto + discendenti';

  @override
  String get adminMgmtAssignRegion => 'Regione delle assegnazioni';

  @override
  String get adminMgmtPermissions => 'Permissioni';

  @override
  String get adminMgmtEffective => 'Autorizzazioni efficaci';

  @override
  String get adminMgmtGranted => 'Approvazione da parte del Consiglio';

  @override
  String get adminMgmtGrant => 'Concedi';

  @override
  String get adminMgmtRevoke => 'Revoca';

  @override
  String get adminMgmtAudit => 'Storia dell\'audit';

  @override
  String get adminMgmtNoAudit => 'Nessuna cronologia degli audit';

  @override
  String get adminMgmtDeactivate => 'Disattivare';

  @override
  String get adminMgmtReactivate => 'Riattivare';

  @override
  String get adminMgmtConfirm => 'Conferma';

  @override
  String get adminMgmtReason => 'Motivazione';

  @override
  String get adminMgmtReasonHint => 'Fornire un motivo per questa azione';

  @override
  String get adminMgmtId => 'ID';

  @override
  String get adminMgmtStatus => 'Stato';

  @override
  String get adminMgmtScope => 'Ambito';

  @override
  String get adminMgmtNotFound => 'Admin non trovato';

  @override
  String get adminMgmtAssignRole => 'Assegnazione del ruolo';

  @override
  String get adminMgmtSelectRole => 'Selezionare il ruolo';

  @override
  String get adminMgmtRoleUpdated => 'Role aggiornato';

  @override
  String get adminMgmtGrantedUpdated => 'Permissioni aggiornate';

  @override
  String get adminMgmtNoGrants => 'Nessuna concessione esplicita di revoca';

  @override
  String get adminMgmtRole => 'Ruolo';

  @override
  String get adminMgmtRoleLabel => 'Ruolo';

  @override
  String get adminMgmtCreatedAt => 'Creato a';

  @override
  String get adminMgmtActions => 'Azioni';

  @override
  String get adminMgmtDeactivated => 'Admin disattivato';

  @override
  String get adminMgmtReactivated => 'Admin riattivato';

  @override
  String get adminMgmtSupervisorUpdated => 'Aggiornamento del supervisore';

  @override
  String get adminMgmtRegionUpdated => 'Regione aggiornata';

  @override
  String get bookingSubmitted => 'Prenotazione presentata con successo';

  @override
  String get bookingErrorRetry =>
      'Si è verificato un errore. Per favore riprovate.';

  @override
  String get reservations => 'Prenotazioni';

  @override
  String get reset => 'Ripristino';

  @override
  String get signOut => 'Firma';

  @override
  String get image => 'Immagine';

  @override
  String get nameAr => 'Nome (AR)';

  @override
  String get nameEn => 'Nome (EN)';

  @override
  String get sortOrder => 'Ordine ordinario';

  @override
  String get actions => 'Azioni';

  @override
  String get complete => 'Completo';

  @override
  String get upload => 'Caricamento';

  @override
  String get uploading => 'Caricamento...';

  @override
  String get descendants => 'Descendanti';

  @override
  String get self => 'Sé stesso';

  @override
  String get userApproved => 'L\'utente ha approvato con successo';

  @override
  String get userRejected => 'L\'utente ha respinto';

  @override
  String get adminAssigned => 'Admin assegnato';

  @override
  String get auditResourceServiceCategory => 'Categoria di servizio';

  @override
  String get auditCommissionRateUpdated => 'Tasso della Commissione aggiornato';

  @override
  String get walletTxCredit => 'Credito';

  @override
  String get walletTxDebit => 'Debito';

  @override
  String get roleUpdated => 'Role aggiornato';

  @override
  String get addCategory => 'Aggiungi la categoria';

  @override
  String get deleteCategory => 'Cancella la categoria';

  @override
  String deleteCategoryConfirm(Object name) {
    return 'Eliminare \"$name\"? Questo non può essere annullato.';
  }

  @override
  String get adminCategories => 'Categorie';

  @override
  String get adminCategoriesSubtitle =>
      'Gestire categorie di negozio, immagini e ordine di visualizzazione';

  @override
  String get adminCategoriesEmpty => 'Nessuna categoria ancora';

  @override
  String get adminCategoriesEmptyHint =>
      'Aggiungi la tua prima categoria per iniziare';

  @override
  String get adminHomeServiceCategories => 'Home categorie di servizi';

  @override
  String get adminHomeServiceCategoriesEmpty =>
      'Nessun home service categorie ancora';

  @override
  String get adminVerificationsSubtitle =>
      'Verificare e approvare o rifiutare le registrazioni del commerciante e del conducente';

  @override
  String get adminVerificationsEmpty => 'Nessuna richiesta in sospeso';

  @override
  String adminPendingCount(Object count) {
    return '$count in sospeso';
  }

  @override
  String get editCategory => 'Modifica della categoria';

  @override
  String get uploadImage => 'Carica immagine';

  @override
  String get removeImage => 'Rimuovi l\'immagine';

  @override
  String get cancelReservationConfirm =>
      'Sei sicuro di voler cancellare questa prenotazione?';

  @override
  String get add => 'Aggiungi';

  @override
  String get documentUploaded => 'Documento caricato con successo';

  @override
  String get sequence => 'Ordinanza';

  @override
  String errorOccurred(Object error) {
    return 'Errore: $error';
  }

  @override
  String get todayRides => 'Forniture di oggi';

  @override
  String get noActiveTrip => 'Nessuna consegna attiva';

  @override
  String get completedTrips => 'Forniture complete';

  @override
  String get kpiActiveDeliveries => 'Forniture attive';

  @override
  String get driverDuringTrip => 'Durante la consegna';

  @override
  String get beforeTrip => 'Prima della consegna';

  @override
  String get afterTrip => 'Dopo la consegna';

  @override
  String get duringTrip => 'Durante la consegna';

  @override
  String get beforeTripInstructions =>
      'Conferma l\'indirizzo di pick-up. Controlla gli articoli dell\'ordine.';

  @override
  String get afterTripInstructions =>
      'Conferma il completamento della consegna. Raccogliere feedback.';

  @override
  String get duringTripInstructions =>
      'Segui il percorso. Tenere aggiornato il cliente.';

  @override
  String get notifyOnRide => 'Notifica sulla consegna';

  @override
  String get notifyOnRideDescription =>
      'Avvertire i contatti fidati quando si avvia una consegna';

  @override
  String get autoShareTrip => 'Consegna automatica-share';

  @override
  String get autoShareTripDescription =>
      'Condividere automaticamente la consegna dal vivo con contatti di fiducia';

  @override
  String get availability => 'Disponibilità';

  @override
  String get customersCanPlaceOrders => 'I clienti possono effettuare ordini';

  @override
  String get temporarilyUnavailable => 'Temporaneamente non disponibile';

  @override
  String get storeOpenForBusiness => 'Il negozio è aperto per gli affari';

  @override
  String get availabilityHint =>
      'Spegnere per applicare una chiusura temporanea. Il backend rimane la fonte della verità.';

  @override
  String get weeklySchedule => 'Orari settimanali';

  @override
  String get noScheduleSet => 'Nessun set di programmi';

  @override
  String get configureWorkingHours =>
      'Configurare le ore di lavoro dalle impostazioni del commerciante.';

  @override
  String get pendingReview => 'Rassegna dei prestiti';

  @override
  String get notSubmitted => 'Non ancora presentato';

  @override
  String get reapply => 'Re-app';

  @override
  String get choose => 'Scegli';

  @override
  String get notUploaded => 'Non caricato';

  @override
  String get documentsSubmittedForReview =>
      'Documenti presentati per la revisione';

  @override
  String uploadedForReview(Object label) {
    return '$label caricati per la recensione';
  }

  @override
  String get replace => 'Sostituire';

  @override
  String get license => 'Licenza professionale';

  @override
  String get certification => 'Certificazione';

  @override
  String get docPreview => 'Anteprima del documento';

  @override
  String docRemoved(Object label) {
    return '$label rimosso';
  }

  @override
  String get financialCenter => 'Centro finanziario';

  @override
  String get walletBalance => 'Saldo portafoglio';

  @override
  String get commission => 'Commissione';

  @override
  String get noTransactionsYet => 'Non ci sono ancora transazioni.';

  @override
  String get pleaseLogInFinances =>
      'Si prega di accedere per visualizzare le finanze.';

  @override
  String get topUpAccount => 'Top up Account';

  @override
  String get accountId => 'ID account';

  @override
  String get accountType => 'Tipo di account';

  @override
  String get provider => 'Venditore';

  @override
  String get providerAdminLabel => 'Merchant (servizi)';

  @override
  String get note => 'Nota';

  @override
  String get directTopupSuccess => 'Account finanziato con successo';

  @override
  String directTopupFailed(Object reason) {
    return 'Top-up fallito: $reason';
  }

  @override
  String get accountIdRequired => 'ID account è richiesto';

  @override
  String get requestTopUp => 'Richiesta top-up';

  @override
  String get noTopUpRequests => 'Non ci sono ancora richieste top up.';

  @override
  String topUpRequestCreated(Object code) {
    return 'Richiesta top-up: $code';
  }

  @override
  String get submitRequest => 'Invia richiesta';

  @override
  String get pendingTopups => 'Top-up in attesa';

  @override
  String get graceLabel => 'Grace.';

  @override
  String graceUsed(Object limit, Object remaining, Object used) {
    return 'Usato $used / Limite $limit ($remaining rimanenti)';
  }

  @override
  String get topUpHistory => 'Storia top-up';

  @override
  String get transferReference => 'Trasferimento di riferimento (facoltativo)';

  @override
  String get messageOptional => 'Messaggio (opzionale)';

  @override
  String get paymentBankTransfer => 'Bonifico bancario';

  @override
  String get paymentInstapay => 'InstaPay';

  @override
  String get paymentVodafoneCash => 'Vodafone Cash';

  @override
  String get paymentWallet => 'Portafoglio';

  @override
  String get walletPaymentFailed =>
      'Bilancia portafogli insufficiente, prima in alto';

  @override
  String get paymentCash => 'Contanti';

  @override
  String get proofOfPayment => 'Prova di pagamento';

  @override
  String get tapToAddProof => 'Toccare per fissare la prova di trasferimento';

  @override
  String get changeProof => 'Prova di cambiamento';

  @override
  String get verification => 'Verifica';

  @override
  String get identity => 'Identità';

  @override
  String get exitAppTitle => 'App di uscita';

  @override
  String get exitAppConfirm => 'Sei sicuro di voler uscire dall\'app?';

  @override
  String get exitApp => 'Uscire';

  @override
  String get stayInApp => 'Soggiorna sulla piattaforma';

  @override
  String get serviceOther => 'Altri';

  @override
  String get noRequestsYet => 'Nessuna richiesta';

  @override
  String get adminStartReview => 'Avviare la recensione';

  @override
  String get statusPending => 'In attesa';

  @override
  String get statusReviewing => 'Recensione';

  @override
  String get statusApproved => 'Approvato';

  @override
  String get statusRejected => 'Rifiutato';

  @override
  String get statusCompleted => 'Completo';

  @override
  String get statusCancelled => 'Annullato';

  @override
  String get pickupAddress => 'Indirizzo di prelievo';

  @override
  String get dropoffAddress => 'Indirizzo di goccia';

  @override
  String get myRequests => 'Le mie richieste';

  @override
  String get noProvidersFound => 'Nessun mercante trovato';

  @override
  String get noProvidersNearby =>
      'Nessun mercante vicino a te. Prova un raggio più grande o controlla più tardi';

  @override
  String get searchRadius => 'raggio di ricerca';

  @override
  String get perHour => '/ ora';

  @override
  String get scheduledTime => 'Tempo programmato (opzionale)';

  @override
  String get openInMaps => 'Aperto nelle mappe';

  @override
  String get chooseDateTime => 'Scegli la data e l\'ora';

  @override
  String get editScheduleTime => 'Modifica';

  @override
  String get placeAndMap => 'Luogo e mappa';

  @override
  String get openInMapsHint =>
      'Visualizza la posizione dell\'auto del conducente sulla mappa';

  @override
  String get fillRequiredFields =>
      'Si prega di compilare tutti i campi richiesti';

  @override
  String get enterPickupHint => 'ad es. 15 Talaat Harb St, Centro città';

  @override
  String get enterDropoffHint => 'ad es. Nuovo Cairo, Quinto Settlement';

  @override
  String get enterPhoneHint => 'ad es. 01012345678';

  @override
  String get enterNoteHint => 'Nota facoltativa per il conducente';

  @override
  String get seatsLabel => 'sedili';

  @override
  String get rateProvider => 'Vota il tuo mercante';

  @override
  String get rateService => 'Valutare questo servizio';

  @override
  String get rateUs => 'Votazioni';

  @override
  String get moderationSection => 'Moderazione dei contenuti';

  @override
  String get adminReviewsModeration => 'Recensioni Moderazione';

  @override
  String get merchantReviews => 'Recensioni Merchant';

  @override
  String get serviceReviews => 'Recensioni dei servizi';

  @override
  String get deleteReviewAction => 'Cancellare la recensione';

  @override
  String get confirmDeleteReview =>
      'Eliminare questa recensione e il suo commento in modo permanente?';

  @override
  String get deleteMerchant => 'Elimina Merchant';

  @override
  String get confirmDeleteMerchant =>
      'Cancellare il mercante rimuove definitivamente tutti i suoi prodotti e recensioni. Continuare?';

  @override
  String get demoShop => 'Negozio demo';

  @override
  String get markDemoShop => 'Mark come negozio demo';

  @override
  String get unmarkDemoShop => 'Rimuovi segno demo';

  @override
  String get purgeDemoShop => 'Rimuovere demo negozio completamente';

  @override
  String get purgeDemoShopConfirm =>
      'Questo elimina definitivamente il negozio e tutto sotto di esso: prodotti, ordini, corse, recensioni, vincite e righe di registro. Questo non può essere annullato. Digitare il nome del negozio qui sotto per confermare.';

  @override
  String get purgeDemoShopTypeName => 'Digitare il nome del negozio';

  @override
  String get demoShopPurged => 'Demo negozio rimosso completamente';

  @override
  String get demoShopPurgeFailed => 'Non poteva rimuovere il negozio demo';

  @override
  String get demoShopMarked => 'Marcato come negozio demo';

  @override
  String get demoShopUnmarked => 'Il segno demo è stato rimosso';

  @override
  String get deleted => 'Eliminato con successo';

  @override
  String get deleteFailed => 'Elimina fallita, riprova';

  @override
  String get deleteSoftFailed =>
      'Cannot hard-delete (riferito da ordini passati); l\'oggetto era nascosto invece';

  @override
  String get checkForUpdate => 'Controllare l\'aggiornamento';

  @override
  String get checkingForUpdate => 'Controllare l\'aggiornamento...';

  @override
  String get youAreUpToDate => 'Sei sull\'ultima versione';

  @override
  String get updateAvailableNow => 'Una nuova versione è disponibile';

  @override
  String get serviceCategoryDoctor => 'Medico prenotazione';

  @override
  String get serviceCategoryNurse => 'Infermieristica';

  @override
  String get serviceCategoryTeacher => 'Tutoraggio';

  @override
  String get serviceCategoryBarber => 'barbiere';

  @override
  String get serviceCategoryPlumbing => 'Idraulica';

  @override
  String get serviceCategoryElectrical => 'Elettricità';

  @override
  String get serviceCategoryCarpentry => 'Carpenteria';

  @override
  String get serviceCategoryPainting => 'Pittura';

  @override
  String get serviceCategoryCleaning => 'Pulizia';

  @override
  String get serviceCategoryAcMaintenance => 'Manutenzione AC';

  @override
  String get serviceCategoryPipeChange => 'Cambiamento del tubo';

  @override
  String get serviceCategoryPlastering => 'Intonacatura';

  @override
  String get serviceCategoryCarpetCleaning => 'Tappeto di pulizia';

  @override
  String get serviceCategoryDishRepair => 'Riparazione dei rifiuti';

  @override
  String get serviceCategoryPestControl => 'Controllo dei parassiti';

  @override
  String get serviceCategoryApplianceRepair => 'Riparazione dell\'appliance';

  @override
  String get selectAll => 'Seleziona tutto';

  @override
  String selectedCount(int count) {
    return '$count selezionato';
  }

  @override
  String get adminManagementMode => 'Modalità di gestione';

  @override
  String get inventory => 'Inventario';

  @override
  String get noInventoryItems => 'Nessun inventario';

  @override
  String get noInventoryItemsDescription =>
      'Aggiungi prodotti e imposta il loro stock per iniziare l\'inventario di tracciamento.';

  @override
  String get products => 'Prodotti';

  @override
  String get lowStock => 'Basso stock';

  @override
  String get stockQuantity => 'Quantità di riserva';

  @override
  String get lowStockThreshold => 'Avviso di riserva basso a';

  @override
  String get availableLabel => 'disponibile';

  @override
  String get noMerchantAccount => 'Nessun account commerciante';

  @override
  String get noMerchantAccountDescription =>
      'Questo account non è ancora collegato a un negozio di venditori.';

  @override
  String get refresh => 'Aggiorna';

  @override
  String get storefront => 'Fronte commerciale';

  @override
  String get storeIdentity => 'Identità del negozio';

  @override
  String get storeName => 'Nome del negozio';

  @override
  String get logoUrl => 'URL del logo';

  @override
  String get deliveryPolicy => 'Politica di consegna';

  @override
  String get storefrontAdminManaged =>
      'Le spese di consegna, l\'ordine minimo, il tempo di consegna e la categoria di negozio sono impostate dall\'amministratore.';

  @override
  String get deliveryTimeMinutes => 'Tempi di consegna (minuti)';

  @override
  String get openAlerts => 'Aprire';

  @override
  String get markResolved => 'Risolvere';

  @override
  String get dismiss => 'Chiudi';

  @override
  String get auditLog => 'Diario di controllo';

  @override
  String get noAuditEntries => 'Nessuna registrazione dell\'audit';

  @override
  String get noAuditEntriesDescription =>
      'Le azioni amministrative appariranno qui.';

  @override
  String get searchAudit => 'Azioni di ricerca o risorse';

  @override
  String get assignToMe => 'Assegnami a me';

  @override
  String get complaintAssignedToYou => 'La denuncia è ora assegnata a voi.';

  @override
  String get bookings => 'prenotazioni';

  @override
  String get slaCompliance => 'SLA';

  @override
  String get deliveryRides => 'Ride';

  @override
  String get deliveryDetails => 'Dettagli di consegna';

  @override
  String get otpPrompt => 'Inserisci il codice di conferma';

  @override
  String get arriveAtPickup => 'Arrivati a pickup';

  @override
  String get startDelivery => 'Inizio della consegna';

  @override
  String get completeDelivery => 'Consegna completa';

  @override
  String get orderNotFound => 'Ordine non trovato';

  @override
  String get items => 'Articoli';

  @override
  String get fare => 'Tariffe tariffarie';

  @override
  String expectedMinutes(Object minutes) {
    return '$minutes min.';
  }

  @override
  String expectedKm(Object km) {
    return '$km km';
  }

  @override
  String get selectServiceProvider => 'Scegli un mercante';

  @override
  String get noProvidersDescription =>
      'Non sono stati trovati venditori per questa categoria.';

  @override
  String get bookingDateTime => 'Data e ora di prenotazione';

  @override
  String get problemDescriptionHint => 'Descrivi il problema in dettaglio...';

  @override
  String get additionalNotes => 'Note aggiuntive (opzionale)';

  @override
  String get submitSettlement => 'Invia liquidazione';

  @override
  String get instapay => 'InstaPay';

  @override
  String get settlementSubmitted => 'Liquidazione inviata';

  @override
  String get settlements => 'Liquidazioni';

  @override
  String get addPlatformReceivingAccount =>
      'Aggiungere l’account di ricezione della piattaforma';

  @override
  String get receivingAccountAdded => 'Account di ricezione aggiunto';

  @override
  String get addReceivingWallet => 'Aggiungi conto di ricezione';

  @override
  String get receivingWalletAdded => 'Portafoglio ricevente aggiunto';

  @override
  String get receivingAccounts => 'Account di ricezione';

  @override
  String get globalFinancialAudit => 'Audit finanziario globale';

  @override
  String get byRegion => 'Per regione';

  @override
  String get recentCollections => 'Collezioni recenti';

  @override
  String get recentSettlements => 'Liquidazioni recenti';

  @override
  String get graceLimitUpdated => 'Limite di grazia aggiornato';

  @override
  String get graceManagement => 'Gestione della grazia';

  @override
  String get fetch => 'Scambio';

  @override
  String get updateGraceLimit => 'Aggiornamento del limite di grazia';

  @override
  String get regionalCollections => 'Collezioni regionali';

  @override
  String get settlementApproved => 'Liquidazione approvata';

  @override
  String get settlementRejected => 'Liquidazione respinta';

  @override
  String get confirmApprove => 'Approvo';

  @override
  String get confirmReject => 'Rifiuta';

  @override
  String get areYouSure => 'Sei sicuro?';

  @override
  String get topupApproved => 'Approvata Top-up';

  @override
  String get topupRejected => 'Top-up respinto';

  @override
  String get rejectReason => 'Motivo di iniezione';

  @override
  String get reviewedByAdmin => 'Recensione scritta da admin';

  @override
  String topupConfirmBody(Object amount, Object symbol) {
    return 'Approva il top-up di $amount $symbol? Sarà accreditato immediatamente al portafoglio membro.';
  }

  @override
  String get approveConfirmBody =>
      'Approvare questa liquidazione? L\'importo verrà rilasciato.';

  @override
  String get rejectConfirmBody =>
      'Rifiutare questo accordo? Questo non può essere annullato da questo schermo.';

  @override
  String get approveDeletionTitle => 'Cancellazione dell\'account?';

  @override
  String get approveDeletionBody =>
      'Questo elimina definitivamente l\'account membro e i suoi dati. Non può essere annullata.';

  @override
  String get rejectDeletionTitle =>
      'Rifiutate questa richiesta di cancellazione?';

  @override
  String get permanentActionWarning => 'Questa azione è permanente';

  @override
  String suspendDriverBody(Object name) {
    return 'Sospendere $name? Essi smetteranno di ricevere le offerte di consegna fino a riattivare.';
  }

  @override
  String get operationFailed => 'Operazione fallita';

  @override
  String get nameInArabic => 'Nome in arabo';

  @override
  String get categoryName => 'Nome della categoria';

  @override
  String get increase => 'Aumento';

  @override
  String get decrease => 'Diminuzione';

  @override
  String get showPassword => 'Mostra la password';

  @override
  String get moveUp => 'Muovetevi';

  @override
  String get openDetails => 'Apri i dettagli';

  @override
  String get errorTimeout =>
      'La richiesta ci ha messo troppo. Per favore riprovate.';

  @override
  String get errorUnauthenticated =>
      'La tua sessione è scaduta. Per favore, firma di nuovo.';

  @override
  String get errorForbidden => 'Non hai il permesso di farlo.';

  @override
  String get unsupportedImageType =>
      'Questo tipo di file non è supportato. Scegli una foto';

  @override
  String get imageTooLarge =>
      'La foto è troppo grande. Deve essere di 5 MB o meno';

  @override
  String get errorNotFound => 'Quell\'articolo non è più disponibile.';

  @override
  String get errorConflict =>
      'Qualcosa e\' cambiato mentre lavoravi. Rifiutatevi e riprovate.';

  @override
  String get errorServerIssue =>
      'Si è verificato un errore del server. Vi prego di riprovare a breve.';

  @override
  String get adminDashboardOverview => 'Panoramica di Dashboard';

  @override
  String get adminDashboardOverviewSubtitle =>
      'Contatori di piattaforma live a colpo d\'occhio';

  @override
  String get adminLoadingLiveStats => 'Caricamento in corso...';

  @override
  String get adminTotalUsers => 'Totale utenti';

  @override
  String get adminTotalMerchants => 'Totale mercenari';

  @override
  String get adminTotalOrders => 'Ordini totali';

  @override
  String get adminActiveDrivers => 'Driver attivi';

  @override
  String get adminServiceBookings => 'Prenotazioni di servizio';

  @override
  String get noSettlementsYet => 'Nessuna liquidazione finora.';

  @override
  String get submitSettlementHint =>
      'Invia una liquidazione per spostare i fondi raccolti.';

  @override
  String get lookupAccount => 'Account di ricerca';

  @override
  String get noGraceAccount => 'Nessun account';

  @override
  String get graceAccountHint =>
      'Inserisci un account valido UUID per gestire il suo limite di grazia.';

  @override
  String get currentGrace => 'Grazia attuale';

  @override
  String get platformReceivingAccounts =>
      'Account di ricezione della piattaforma';

  @override
  String get methodType => 'Tipo di metodo';

  @override
  String get displayNameLabel => 'Nome dell\'esposizione';

  @override
  String get accountNameLabel => 'Nome dell’account';

  @override
  String get accountNumberLabel => 'Numero di account';

  @override
  String get walletNumberLabel => 'Portafoglio numero';

  @override
  String get instructionsLabel => 'Istruzioni';

  @override
  String get regionIdLabel => 'ID della regione (UUID)';

  @override
  String get addLabel => 'Aggiungi';

  @override
  String get rejectTopUpTitle => 'Rifiuta ricarica';

  @override
  String get rejectTopUpReasonHint => 'Motivo (richiesto)';

  @override
  String get adminLabel => 'Amministrazioni';

  @override
  String get noTopUpRequestsScope =>
      'Non ci sono richieste top-up in questo campo.';

  @override
  String get settlementsGraceLimit => 'Nuovo limite di grazia';

  @override
  String get settlementsGraceLimitHint => '0, 1, 2, 3, 4, 5, 6, 10 ...';

  @override
  String get adminOwnerGlobalAudit => 'Audit globale del proprietario';

  @override
  String get chatPermissionsShort => 'Accesso alla chat';

  @override
  String get registerWithPhoneFast =>
      'Registrazione rapida con telefono e WhatsApp';

  @override
  String get verifyViaWhatsApp => 'Verifica tramite WhatsApp';

  @override
  String get phoneChangeUnavailable =>
      'Il tuo numero di telefono è collegato alla verifica di WhatsApp e non può essere modificato qui.';

  @override
  String get phoneNotVerifiedHint =>
      'Salvato come numero di contatto (non utilizzato per accedere)';

  @override
  String get phoneAlreadyRegistered =>
      'Questo numero di telefono è già registrato. Accedi o reimposta la password.';

  @override
  String get phoneIdentityMismatch =>
      'Il numero verificato non corrisponde a questa registrazione. Controlla il tuo numero e verificalo di nuovo.';

  @override
  String get phoneSignupRequired =>
      'Utilizzare il numero di telefono e la verifica WhatsApp, o continuare con Google.';

  @override
  String get whatsappOtpTitle => 'Verifica account WhatsApp';

  @override
  String get whatsappOtpSubtitle =>
      'Apri WhatsApp e invia il messaggio di verifica dal numero che hai inserito. Lo confermeremo automaticamente.';

  @override
  String get sendCodeViaWhatsApp => 'Invia la verifica tramite WhatsApp';

  @override
  String get openWhatsAppToVerify => 'Aprire WhatsApp per attivare';

  @override
  String whatsappCodeSentBanner(String code) {
    return 'Codice del messaggio di verifica: $code';
  }

  @override
  String get enterOtpCode => 'Inserisci il codice di verifica a 6 cifre';

  @override
  String get verifyAndActivateAccount => 'Verifica & Attiva Account';

  @override
  String get resendWhatsAppCode => 'Rimandare il codice';

  @override
  String get whatsappYourCodeLabel => 'Il tuo codice di verifica';

  @override
  String get copyOtpCode => 'Codice copia';

  @override
  String get otpCodeCopied => 'Codice copiato';

  @override
  String get whatsappWaitingAuto =>
      'Aspettando la conferma di WhatsApp. Questa schermata si aggiorna automaticamente una volta che il messaggio arriva.';

  @override
  String otpExpiresIn(String time) {
    return 'Codice scade in $time';
  }

  @override
  String get otpExpiredTitle => 'Codice scaduto';

  @override
  String get otpExpiredBody =>
      'I codici durano 10 minuti. Prendine una fresca. Ci vogliono secondi.';

  @override
  String get requestNewOtpCode => 'Ottieni un nuovo codice';

  @override
  String otpNotConfirmedYet(String phone) {
    return 'Non e\' ancora confermato. Assicurati di inviare il messaggio dal tuo WhatsApp ($phone), poi dare alcuni secondi.';
  }

  @override
  String get wrongPhoneNumberHint =>
      'Numero sbagliato? Chiudi questo e torna a modificarlo.';

  @override
  String resendOtpAvailableIn(String time) {
    return 'Rimandare disponibile in $time';
  }

  @override
  String get retryRequest => 'Prova di nuovo';

  @override
  String get iSentItCheckNow => 'L\'ho mandato io.';

  @override
  String get phoneOrEmailOrUsername => 'Numero di telefono o nome utente';

  @override
  String get phoneOptionalEmailHint =>
      'E-mail (opzionale - auto-generato dal telefono se lasciato vuoto)';

  @override
  String get whatsappVerifiedSuccess =>
      'Numero di telefono verificato tramite WhatsApp con successo!';

  @override
  String get invalidOtpCode => 'Codice di verifica non valido o scaduto.';

  @override
  String get pickLocationOnMap => 'Scegli la posizione esatta sulla mappa';

  @override
  String get pickLocationOnMapCompact => 'Scegli la posizione';

  @override
  String get exactLocationRequired =>
      'Scegli la tua posizione esatta sulla mappa in modo che il corriere possa trovarti.';

  @override
  String get pickOnMap => 'Scegli sulla mappa';

  @override
  String get smartGpsHighPrecision => 'GPS intelligente ultra-preciso';

  @override
  String get acquiringHighAccuracyGps =>
      'Bloccaggio sul segnale satellitare ad alta precisione...';

  @override
  String get acquiringLocationCompact => 'Cerco la posizione…';

  @override
  String gpsLockedWithinMeters(String meters) {
    return 'GPS ad alta precisione bloccato (±${meters}m)';
  }

  @override
  String gpsAccuracyCompact(String meters) {
    return 'Precisione ±$meters m';
  }

  @override
  String get dragMapToRefineLocation =>
      'Spostare la mappa per posizionare il perno a portata di mano';

  @override
  String get dragMapToRefineLocationCompact => 'Trascina per scegliere';

  @override
  String get confirmSelectedLocation => 'Confermare la posizione esatta';

  @override
  String get selectedAddressLabel => 'Posizione selezionata';

  @override
  String get useSmartGpsLocation => 'Rileva la mia posizione Precisamente';

  @override
  String get requireProviderDocumentsTitle =>
      'Richiedete i documenti del negozio Merchant';

  @override
  String get requireProviderDocumentsSubtitle =>
      'Quando disabili, ristoranti e commercianti possono registrarsi e operare immediatamente senza caricare carte di negozio.';

  @override
  String get ownerExclusiveControlBadge => 'Autorità esclusiva';

  @override
  String get providerDocumentsDisabledNotice =>
      'Modalità di avvio rapido attiva: il caricamento dei documenti è attualmente sospeso dal proprietario della piattaforma.';

  @override
  String get providerDocumentsOptionalBadge =>
      'Facoltativo durante la fase iniziale di lancio';

  @override
  String get navigateToPickup => 'Navigare al Pickup';

  @override
  String get navigateToCustomer => 'Navigare al cliente';

  @override
  String get callCustomer => 'Chiama il cliente';

  @override
  String get whatsappCustomer => 'Clienti di WhatsApp';

  @override
  String get callMerchant => 'Negozio di chiamate';

  @override
  String get whatsappMerchant => 'Negozio WhatsApp';

  @override
  String get liveDeliveryMapTitle =>
      'Itinerario in tempo reale e mappa del cliente';

  @override
  String get pickupPointLabel => 'Punto di ritiro (negozio)';

  @override
  String get dropoffPointLabel => 'Punto di goccia (Customer)';

  @override
  String get orderItemsSummary => 'Articoli d\'ordine';

  @override
  String get deliveryNotesLabel => 'Note di consegna';

  @override
  String estimatedMinutesValue(int minutes) {
    return '$minutes min.';
  }

  @override
  String get confirmCancelDeliveryTitle => 'Annullare la consegna attiva?';

  @override
  String get confirmCancelDeliveryBody =>
      'Sei sicuro di voler annullare l\'assegnazione della consegna?';

  @override
  String get reportIncidentTitle => 'Segnala un problema';

  @override
  String get reportIncidentBody =>
      'L\'ordine è già con l\'autista, quindi non può essere semplicemente annullato. Segnala il problema e il supporto entrerà.';

  @override
  String get incidentKindBreakdown => 'Ripartizione del veicolo';

  @override
  String get incidentKindAccident => 'Incidente';

  @override
  String get incidentKindGoodsDamaged => 'Le merci danneggiate';

  @override
  String get incidentKindCustomerUnreachable => 'Cliente irraggiungibile';

  @override
  String get incidentKindOther => 'Qualcun altro';

  @override
  String get incidentNoteHint => 'Cos\'e\' successo? (opzionale)';

  @override
  String get incidentReported =>
      'Rapporto inviato. Il supporto lo prenderà da qui.';

  @override
  String get sendReport => 'Invia rapporto';

  @override
  String get radarSearchingForOrders =>
      'Scansione delle zone vicine per gli ordini in arrivo...';

  @override
  String get onlineReadyForOrders => 'Sei online e pronto per gli ordini';

  @override
  String get offlineTapToGoOnline =>
      'Lei è Offline — Toggle per ricevere ordini';

  @override
  String get pickStoreLocationOnMap => 'Set Store Posizione sulla mappa';

  @override
  String get useCurrentStoreGps => 'Utilizzare il GPS corrente per il negozio';

  @override
  String get storeCoordinatesSaved =>
      'Memorizzare le coordinate della mappa aggiornate';

  @override
  String get copyHoursToAllDays => 'Applicare a tutti i giorni';

  @override
  String get uploadProductPhoto => 'Scarica la foto del prodotto';

  @override
  String get productImagesTitle => 'Foto del prodotto';

  @override
  String productImagesCount(String count, String max) {
    return '$count di $max';
  }

  @override
  String get productImagesHint =>
      'Premere a lungo e trascinare per riordinare. La prima foto è quella principale.';

  @override
  String get productImagesLoadFailed =>
      'Non potevamo caricare le foto di questo prodotto. Riprovare prima di modificarli.';

  @override
  String get productImagesAdd => 'Aggiungi foto';

  @override
  String get productImagesMainBadge => 'Principale';

  @override
  String get productImagesRemove => 'Rimuovi la foto';

  @override
  String productImagesLimit(String max) {
    return 'È possibile aggiungere fino a $max foto per prodotto.';
  }

  @override
  String get productImagesFormats =>
      'JPG, PNG o WebP, fino a 5 MB ciascuno. Le foto vengono ridimensionate automaticamente in modo da caricare velocemente sui telefoni più vecchi.';

  @override
  String productGalleryPhotoLabel(String n, String total) {
    return 'Fotografie $n di $total';
  }

  @override
  String get toggleProductAvailability => 'Toggle Disponibilità';

  @override
  String get startOrderDelivery => 'Fuori per la consegna';

  @override
  String get orderCustomerPhone => 'Telefono del cliente';

  @override
  String get orderDeliveryAddress => 'Indirizzo di consegna';

  @override
  String get orderSpecialNotes => 'Istruzioni speciali';

  @override
  String get autoProvisionedStoreReady =>
      'Il tuo profilo negozio è attivo e pronto';

  @override
  String get dispatchDeliveryDriver => 'Driver per il dispositivo di consegna';

  @override
  String get driverDispatchedSuccess =>
      'Consegna del conducente di spedizione richiesto!';

  @override
  String get storeOpenStatus => 'Il negozio è aperto e riceve ordini';

  @override
  String get storeClosedStatus => 'Il negozio è attualmente chiuso';

  @override
  String get uploadStoreLogo => 'Logo del negozio di carica';

  @override
  String get uploadStoreCover => 'Foto di copertura di carico';

  @override
  String get storeCategoryLabel => 'Negozio / Categoria di servizio';

  @override
  String get serviceBookingsTitle => 'Prenotazioni di servizio';

  @override
  String get tableReservationsTitle => 'Prenotazioni di tabella';

  @override
  String get markSeated => 'Marchio Seduto';

  @override
  String get markCompleted => 'Mark Completato';

  @override
  String guestsCount(int count) {
    return '$count ospiti';
  }

  @override
  String get primaryBranchBadge => 'Primario';

  @override
  String get branchDeleted => 'Branch cancellato';

  @override
  String get merchantReplyLabel => 'Rispondete';

  @override
  String get writeReplyHint => 'Scrivi la tua risposta al cliente...';

  @override
  String get receivingAccountTitle =>
      'Account di Ricezione della Piattaforma (Trasferimento A)';

  @override
  String get copyAccountNumber => 'Copia account / Portafoglio numero';

  @override
  String get viewDocumentTooltip => 'Documento di anteprima';

  @override
  String get switchWorkspace => 'Servizio di commutazione / spazio di lavoro';

  @override
  String get activeWorkspaceLabel => 'Linea di business attiva';

  @override
  String get requestAdditionalService =>
      'Aggiungi un\'altra attività / servizio';

  @override
  String get additionalServiceHint =>
      'Applicare per operare una linea di servizio aggiuntiva sotto un unico account (richiede l\'approvazione di Admin).';

  @override
  String get serviceDisplayName => 'Business / Nome di servizio';

  @override
  String get serviceRequestSubmitted =>
      'Richiesta inviata! Aspettando l\'approvazione dell\'Admin.';

  @override
  String get ownerAllModesUnlocked =>
      'Accesso proprietario: Tutti i verticali di servizio sbloccati';

  @override
  String get multiServiceRequestsTitle =>
      'Richieste di espansione multi-servizio';

  @override
  String get noMultiServiceRequests =>
      'Nessuna richiesta multi-servizio in sospeso';

  @override
  String minutesAgoShort(int minutes) {
    return '$minutes min';
  }

  @override
  String hoursAgoShort(int hours) {
    return '${hours}h';
  }

  @override
  String daysAgoShort(int days) {
    return '$days g';
  }

  @override
  String get openMenuTooltip => 'Menu';

  @override
  String get notificationsTooltip => 'Notifica';

  @override
  String get tapToAnswer => 'Toccare per rispondere';

  @override
  String get pushChannelName => 'Delwaqty Notifica';

  @override
  String get pushChannelDescription =>
      'Ordini, cavalcate, messaggi e aggiornamenti importanti';

  @override
  String get notifNewSupportMessageTitle => 'Nuovo messaggio di supporto';

  @override
  String get notifNewSupportMessageBody =>
      'Hai una nuova risposta nella chat di supporto';

  @override
  String get notifNewCustomerMessageTitle => 'Nuovo messaggio cliente';

  @override
  String get notifNewCustomerMessageBody =>
      'Un cliente ha risposto nella chat di supporto';

  @override
  String get notifSupportEscalatedTitle => 'Supporto chat escalation';

  @override
  String get notifSupportEscalatedBody =>
      'La tua chat è stata intensificata al livello di supporto successivo.';

  @override
  String get notifEmergencySupportTitle => 'Richiesta supporto EMERGENCY';

  @override
  String get notifEmergencySupportBody => 'Assistenza immediata richiesta.';

  @override
  String get notifNewComplaintTitle => 'Nuovo reclamo';

  @override
  String get notifNewComplaintBody =>
      'Una nuova denuncia richiede una revisione';

  @override
  String get notifComplaintUpdateTitle => 'Spiegare l\'aggiornamento';

  @override
  String get notifComplaintUpdateBody =>
      'Il tuo stato di reclamo è stato aggiornato';

  @override
  String get notifVerificationApprovedTitle => 'Account verificato';

  @override
  String get notifVerificationApprovedBody =>
      'La verifica del tuo account è stata approvata.';

  @override
  String get notifVerificationRejectedTitle => 'Aggiornamento della verifica';

  @override
  String get notifVerificationRejectedBody =>
      'La tua verifica ha bisogno di attenzione. Si prega di controllare i dettagli.';

  @override
  String get notifTopupApprovedTitle => 'Top-up Approvato';

  @override
  String get notifTopupApprovedBody =>
      'La vostra richiesta top-up portafoglio è stata approvata e accreditata.';

  @override
  String get notifWalletCreditedTitle => 'Portafoglio Credito';

  @override
  String get notifWalletCreditedBody =>
      'Il tuo portafoglio è stato aggiornato dall\'amministrazione.';

  @override
  String get notifServiceApprovedTitle => 'Linea di servizio approvata';

  @override
  String get notifServiceApprovedBody =>
      'La vostra linea di servizio aggiuntiva è stata approvata.';

  @override
  String get notifServiceRejectedTitle =>
      'Aggiornamento della linea di servizio';

  @override
  String get notifServiceRejectedBody =>
      'La vostra richiesta di linea di servizio supplementare è stata esaminata.';

  @override
  String get clearCartTitle => 'Carro trasparente?';

  @override
  String get clearCartConfirm =>
      'Sei sicuro di voler rimuovere tutti gli elementi dal tuo carrello?';

  @override
  String confirmTopUpMessage(String amount, String currency) {
    return 'In alto il portafoglio con $amount $currency?';
  }

  @override
  String confirmWithdrawAmount(String amount, String currency) {
    return 'Ritiro $amount $currency?';
  }

  @override
  String get confirmBookingMessage => 'Conferma di prenotare questo servizio?';

  @override
  String get addressRequired => 'Inserisci un indirizzo di consegna';

  @override
  String get orderCancelled => 'Ordinanza annullata';

  @override
  String get rateDriver => 'Tasso di guida';

  @override
  String get deliveryDriver => 'Driver di consegna';

  @override
  String get serviceProvider => 'Venditore';

  @override
  String get lowPriority => 'Basso';

  @override
  String get mediumPriority => 'Mezzo';

  @override
  String get highPriority => 'Alto.';

  @override
  String get promotion => 'Promozione';

  @override
  String get draft => 'Progetto';

  @override
  String get searchHintRestaurants => 'Cerca ristoranti o pasti...';

  @override
  String get searchHintMarket => 'Ricerca di generi alimentari o prodotti...';

  @override
  String get searchHintServices => 'Servizi di ricerca o riparazioni...';

  @override
  String get searchHintDelivery => 'Cerca cibo o consegna veloce...';

  @override
  String get orderNowFast => 'Pickup istantaneo e consegna ovunque';

  @override
  String get adminBannersTitle => 'Bandiere e annunci';

  @override
  String get createBanner => 'Creare banner pubblicitari';

  @override
  String get targetScope => 'Udienza di destinazione';

  @override
  String get allEgypt => 'Tutto l\'Egitto';

  @override
  String get specificGovernorate => 'Governatorato specifico';

  @override
  String get bannerTitleAr => 'Titolo (Arabia)';

  @override
  String get bannerTitleEn => 'Titolo (Italiano)';

  @override
  String get bannerSubtitleAr => 'Sottotitolo (arabico)';

  @override
  String get bannerSubtitleEn => 'Subtitle (Inglese)';

  @override
  String get selectBannerImage => 'Selezionare l\'immagine di banner';

  @override
  String get submitForApproval => 'Inviare per approvazione';

  @override
  String get publishNow => 'Pubblica ora';

  @override
  String get pauseBanner => 'Pausa';

  @override
  String get resumeBanner => 'Ripresa';

  @override
  String get bannerSubmitted =>
      'Banner presentato per l\'approvazione di admin';

  @override
  String get bannerPublished => 'Banner pubblicato con successo';

  @override
  String get scheduleBanner => 'Programma (opzionale)';

  @override
  String get editBanner => 'Modifica banner';

  @override
  String get deleteBanner => 'Cancella banner';

  @override
  String get bannerUpdated => 'Banner aggiornato con successo';

  @override
  String get bannerDeleted => 'Banner cancellato con successo';

  @override
  String get manageRegions => 'Regioni e confini';

  @override
  String get addSubRegion => 'Aggiungi città / villaggio / località';

  @override
  String get regionCoordinates => 'Coordinate di posizione';

  @override
  String get boundaryRadiusKm => 'Radius (km)';

  @override
  String get pickFromMap => 'Scegli sulla mappa';

  @override
  String get topUpRequestSubmitted =>
      'Richiesta top up presentata. Il portafoglio sarà accreditato dopo la recensione.';

  @override
  String get adjustWallet => 'Regolare il portafoglio';

  @override
  String adjustWalletSuccess(String balance) {
    return 'Portafoglio regolato. Nuovo saldo: $balance';
  }

  @override
  String adjustWalletFailed(String code) {
    return 'Regolazione del portafoglio guasto: $code';
  }

  @override
  String get noteRequired => 'È richiesta una nota per le regolazioni';

  @override
  String get signedAmountHint =>
      'Utilizzare un importo negativo per l\'addebito (es. - 750)';

  @override
  String get reviewDriverDocuments => 'Documenti del conducente di revisione';

  @override
  String get driverDocumentsReviewedIdOnly => 'Ho esaminato l\'ID nazionale';

  @override
  String get driverDocumentsReviewedAll =>
      'Ho esaminato l\'ID nazionale, la patente di guida e la registrazione del veicolo';

  @override
  String get driverRequiredDocuments =>
      'Caricare il tuo ID nazionale prima di inviare. La patente di guida e la registrazione del veicolo sono facoltativi.';

  @override
  String get driverActiveVehicleRequired =>
      'Aggiungi un veicolo attivo prima di presentare la tua domanda.';

  @override
  String get identityDocumentSubtitle => 'Carta d\'identità nazionale';

  @override
  String get documentRequiredLabel => 'Obbligo';

  @override
  String get documentOptionalLabel => 'Facoltativo';

  @override
  String get documentOptionalHint => 'Non è necessario attivare il tuo account';

  @override
  String get documentRequiredHint => 'Richiesto per attivare il tuo account';

  @override
  String get documentUploadedShort => 'Caricato';

  @override
  String get documentNotUploadedLabel => 'Non caricato';

  @override
  String get documentsCompleteTitle => 'Pronti ad attivare';

  @override
  String get onboardingMissingRequiredDocument =>
      'Manca ancora un documento richiesto. Caricalo per continuare.';

  @override
  String get onboardingDocumentsRuleUnconfirmed =>
      'Non possiamo confermare quali documenti sono richiesti. Noi confermeremo quando verrai presentato.';

  @override
  String get nationalIdRejectedSentence =>
      'Il tuo documento d\'identità nazionale e\' stato respinto. Carica una nuova foto e la rivedremo di nuovo.';

  @override
  String get documentsCompleteBody =>
      'Il tuo documento d\'identità nazionale è richiesto. La patente di guida e la registrazione del veicolo sono facoltativi, e così è ogni altro documento su questa schermata.';

  @override
  String get nationalIdUploadedShort => 'ID nazionale caricato.';

  @override
  String get onboardingDocumentsLead =>
      'Il tuo ID nazionale è l\'unico documento richiesto.';

  @override
  String get onboardingDocumentsLeadAll =>
      'Il tuo ID nazionale, patente di guida e la registrazione del veicolo sono richiesti.';

  @override
  String get onboardingNoOtherDocuments =>
      'Nessun altro documento verrà chiesto';

  @override
  String get driverDocumentsMissingForReview =>
      'Questo corriere non ha un documento richiesto.';

  @override
  String get pickupHandoffCode => 'Pickup codice di handoff';

  @override
  String get recipientHandoffCode => 'Codice di consegna sensibile';

  @override
  String get pickupHandoffHint =>
      'Dare questo codice al driver solo quando si consegna gli elementi.';

  @override
  String get recipientHandoffHint =>
      'Dare questo codice al driver solo dopo aver ricevuto gli elementi. Per un altro destinatario, condividilo con loro, non con il conducente.';

  @override
  String get showHandoffCode => 'Mostra il codice handoff';

  @override
  String get askRecipientHandoff =>
      'Chiedi al destinatario il loro codice dopo aver consegnato gli elementi.';

  @override
  String get askPickupHandoff =>
      'Chiedere al commerciante o mittente per il loro codice quando la raccolta degli articoli.';

  @override
  String get adminUsersPageSubtitle =>
      'Ogni account registrato sulla piattaforma';

  @override
  String get adminUsersSearchHint => 'Cerca per nome, e-mail o telefono...';

  @override
  String get adminUsersListForbidden =>
      'Non hai il permesso di elencare gli utenti.';

  @override
  String get adminUsersInvalidRole => 'Filtro di ruolo sconosciuto.';

  @override
  String get joinedDate => 'Abbonato';

  @override
  String get posCashier => 'Cassa (POS)';

  @override
  String get posCompleteSale => 'Vendita completa';

  @override
  String get posSaleComplete => 'Vendita completata';

  @override
  String get posSaleTotal => 'Totale di carico';

  @override
  String get posCustomerNameOptional => 'Nome del cliente (opzionale)';

  @override
  String get posTapToAdd => 'Toccare un prodotto per aggiungerlo';

  @override
  String get posVodafoneCash => 'Vodafone Cash';

  @override
  String get posSaleFailed => 'Vendita fallita';

  @override
  String get posNoProducts => 'Nessun prodotto venduto ancora';

  @override
  String get each => 'ciascuno';

  @override
  String get mapUnavailableOnWeb =>
      'L\'anteprima della mappa non è disponibile nel browser. Cerca il tuo indirizzo sopra o usa Detect My Location.';

  @override
  String get mapUnavailableOnWebRide =>
      'L\'anteprima della mappa non è disponibile nel browser. Utilizza i pulsanti Navigate qui sotto.';

  @override
  String get webMapSearchHint =>
      'Cerca il tuo indirizzo o tocca Rileva la mia posizione';

  @override
  String get locationConfirmFailed =>
      'Non ho potuto confermare la posizione. Controlla la tua connessione e riprova.';

  @override
  String get earningsEmptyTitle => 'Nessun guadagno';

  @override
  String get earningsEmptyBody =>
      'Vai online e accetti la tua prima consegna per iniziare a guadagnare. Il tuo saldo, bonus e vincite si presenteranno qui.';

  @override
  String checkoutOutOfStock(String product) {
    return '$product è fuori azione';
  }

  @override
  String checkoutProductUnavailable(String product) {
    return '$product non è più disponibile';
  }

  @override
  String get checkoutMerchantUnavailable =>
      'Questo negozio non è disponibile al momento';

  @override
  String get checkoutEmptyCartError => 'Il tuo carrello è vuoto';

  @override
  String checkoutBelowMinOrder(String amount) {
    return 'Questo negozio richiede un ordine minimo $amount';
  }

  @override
  String get checkoutCouponInvalid =>
      'Questo coupon non può essere utilizzato per questo ordine';

  @override
  String get checkoutWalletNotAvailable =>
      'Il pagamento del portafoglio non è ancora disponibile. Si prega di pagare in contanti al momento della consegna.';

  @override
  String get checkoutCardNotAvailable =>
      'Il pagamento della carta non è disponibile. Si prega di pagare in contanti al momento della consegna.';

  @override
  String get checkoutMissingDeliveryLocation =>
      'Si prega di scegliere una posizione di consegna sulla mappa';

  @override
  String get checkoutDeliveryOutOfZone =>
      'Questo negozio non consegna a questo indirizzo. Si prega di selezionare un indirizzo di consegna più vicino';

  @override
  String get checkoutAccountSuspended =>
      'Il tuo account non può effettuare ordini in questo momento';

  @override
  String get checkoutRecipientPhoneRequired =>
      'Aggiungi un numero di telefono che il corriere può chiamare, poi riprovare';

  @override
  String get checkoutRecipientNameRequired =>
      'Aggiungere il nome della persona che riceve l\'ordine, quindi riprovare';

  @override
  String get checkoutItemOutOfStock => 'Questo articolo è esaurito';

  @override
  String checkoutRequiredModifier(Object group) {
    return 'Si prega di scegliere un\'opzione per: $group';
  }

  @override
  String checkoutModifierMaxExceeded(Object group) {
    return 'Troppe opzioni scelte per: $group';
  }

  @override
  String get checkoutCommissionRateMissing =>
      'Il tasso di commissione per questo ordine non è ancora impostato, quindi non può essere completato. Per favore riprovate più tardi.';

  @override
  String get checkoutIdempotencyMismatch =>
      'Il tuo ordine è cambiato mentre era in fase di messa. Si prega di rivedere il carrello e riprovare.';

  @override
  String acceptRideWithFare(Object fare) {
    return 'Accettare la corsa · $fare';
  }

  @override
  String get decline => 'Declinazione';

  @override
  String get offerTimedOut =>
      'La richiesta e\' scaduta. Sarà offerto ad un altro autista.';

  @override
  String get wentOfflineLocation =>
      'Gli aggiornamenti della posizione sono interrotti, quindi sei stato impostato offline. Vai di nuovo on-line quando sei tornato.';

  @override
  String get deliveryCompletedSuccess => 'Consegna completata.';

  @override
  String deliveryCompletedEarnings(Object amount) {
    return 'Consegna completata. Ti sei guadagnato $amount.';
  }

  @override
  String get pickupLabel => 'Ritiro';

  @override
  String get dropoffLabel => 'Goccia';

  @override
  String get secondsUnit => 'SECONDO';

  @override
  String get offerAddressAfterAccept =>
      'Indirizzo mostrato dopo aver accettato';

  @override
  String kmAway(Object km) {
    return '$km km di distanza';
  }

  @override
  String minutesAway(Object minutes) {
    return '$minutes min.';
  }

  @override
  String sinceMinutesAgo(Object minutes) {
    return '$minutes min fa';
  }

  @override
  String sinceHoursAgo(Object hours) {
    return '$hours h fa';
  }

  @override
  String get posCharge => 'Carico';

  @override
  String get authBrandingMerchant => 'Esegui il tuo negozio da un posto';

  @override
  String get authBrandingDriver =>
      'Lavorare sul vostro tempo, guadagnare ogni giorno';

  @override
  String get authBrandingAdmin => 'Delwaqty pannello di controllo';

  @override
  String stepXOfY(Object current, Object total) {
    return 'Passo $current di $total';
  }

  @override
  String get errorRetryCta => 'Prova di nuovo';

  @override
  String get noDriversYetAutoRetry =>
      'Nessun driver ancora libero. Continuiamo a riprovare automaticamente; toccate l\'invio per riprovare ora.';

  @override
  String get posModifierRequired => 'Obbligo';

  @override
  String get posModifierConfirm => 'Aggiungi al carrello';

  @override
  String get posErrModifierRequired =>
      'Un\'opzione richiesta manca per uno degli elementi';

  @override
  String get posErrModifierMax =>
      'Troppe opzioni selezionate per uno degli elementi';

  @override
  String get posErrModifierInvalid =>
      'Una delle opzioni selezionate non è valida';

  @override
  String get posErrStock => 'Non abbastanza stock per uno degli articoli';

  @override
  String get posErrRecordsIncomplete =>
      'I record di lotti per questo prodotto non corrispondono al suo stock. Contare il prodotto e fissare la quantità in modo da poterlo vendere.';

  @override
  String get posErrUnavailable => 'Uno degli articoli non è più disponibile';

  @override
  String get posErrInvalidQty => 'Quantità non valida per uno degli articoli';

  @override
  String get posErrMerchantSuspended =>
      'Questo negozio è sospeso — la vendita è fermata. Supporto di contatto.';

  @override
  String get posErrMerchantAccountSuspended =>
      'L’account del proprietario del negozio è sospeso — la vendita è interrotta. Supporto di contatto.';

  @override
  String get posErrLicenseRequired =>
      'L\'abbonamento al cassiere è mancante o scaduto — rinnovarlo per continuare a vendere.';

  @override
  String get posCashReceived => 'Importo ricevuto (cash)';

  @override
  String get posChangeDue => 'Variazione dovuta';

  @override
  String get posTenderedShort => 'L\'importo ricevuto è inferiore al totale';

  @override
  String get posErrTenderedShort =>
      'L\'importo ricevuto è inferiore al totale di vendita';

  @override
  String get posTransferRef => 'Riferimento del trasferimento';

  @override
  String get posErrTransferRef =>
      'Inserire il riferimento di trasferimento (6 a 64 caratteri) in modo che il trasferimento possa essere abbinato';

  @override
  String get posScanBarcode => 'Scansione del codice a barre';

  @override
  String get posSearchHint => 'Nome di ricerca o codice a barre';

  @override
  String get posScanAdded => 'Aggiunto al carrello';

  @override
  String get posQuickAddTitle => 'Nuovo prodotto per questo codice a barre';

  @override
  String get posQuickAddCreate => 'Creare e aggiungere';

  @override
  String get barcodeFieldLabel => 'Codice a barre';

  @override
  String get barcodeFieldHint => 'ID prodotto';

  @override
  String get barcodeUniqueHint =>
      'Un codice a barre per prodotto in questo negozio';

  @override
  String get merchantPriceHelper =>
      'Questo è il prezzo che il cliente paga. La commissione della piattaforma viene detratta da esso dopo la consegna dell\'ordine, in modo da ricevere il prezzo meno la commissione.';

  @override
  String merchantPriceHelperLive(String rate, String net) {
    return 'Questo è il prezzo che il cliente paga. La commissione è $rate%, dedotto dopo la consegna: per un prezzo di 100 si riceve $net.';
  }

  @override
  String get merchantOrderGoods => 'Merci';

  @override
  String merchantOrderCommission(String rate) {
    return 'Commissione$rate%';
  }

  @override
  String get merchantOrderNet => 'Ricevete';

  @override
  String get merchantDeliveryFeeHelper =>
      'La quota di consegna viene aggiunta alla fattura del cliente.';

  @override
  String get deliveryFeeFixedPlatformHelper =>
      'La tassa di consegna è a pagamento dalla piattaforma per questo negozio. Modificalo nelle impostazioni dei prezzi di consegna.';

  @override
  String get adminPricingModeTitle => 'Modalità tariffa di consegna';

  @override
  String adminPricingModeCurrent(String mode) {
    return 'Modalità attuale: $mode';
  }

  @override
  String get adminPricingModeManual => 'Manuale';

  @override
  String get adminPricingModeAuto => 'Automatico (distanza dalla strada)';

  @override
  String get adminPricingModeManualHint =>
      'La tassa viene dalle regole qui sotto, o la tassa di default quando nessuna regola corrisponde.';

  @override
  String get adminPricingModeAutoHint =>
      'La tassa è calcolata dalla distanza stradale con il tasso automatico qui sotto.';

  @override
  String get adminPricingDefaultPrice => 'Tassa di consegna predefinita (EGP)';

  @override
  String get adminPricingConfirmModeTitle =>
      'Modificare la modalità delle spese di consegna?';

  @override
  String get adminPricingConfirmModeManual =>
      'Nuovi ordini utilizzeranno le regole manuali e la tassa di default.';

  @override
  String get adminPricingConfirmModeAuto =>
      'Nuovi ordini saranno valutati dalla distanza della strada.';

  @override
  String get adminPricingActiveSection => 'Attivo ora';

  @override
  String get adminPricingRulesTitle => 'Regole tariffarie manuali';

  @override
  String get adminPricingPrecedence =>
      'Priorità: negozio specifico > luogo/villaggio/città/centro > tassa di default. Il costo minimo è sempre 15 EGP.';

  @override
  String get adminPricingScopeShop => 'Negozio specifico';

  @override
  String get adminPricingScopeRegion => 'Regione';

  @override
  String get adminPricingSearchShopHint => 'Ricerca di negozi per nome';

  @override
  String get adminPricingSearchRegionHint => 'Ricerca regioni per nome';

  @override
  String get adminPricingSearchEmpty => 'Nessun risultato';

  @override
  String get adminPricingRuleAmount => 'Tassa di consegna (EGP)';

  @override
  String get adminPricingAddRule => 'Aggiungi regola';

  @override
  String get adminPricingNoRules =>
      'Non sono ancora regole manuali. La tassa di default si applica a ogni ordine.';

  @override
  String get adminPricingRuleInactive => 'Inattivo';

  @override
  String adminPricingAmountEgp(String amount) {
    return '$amount EGP';
  }

  @override
  String get adminPricingDeleteRuleTitle => 'Eliminare questa regola?';

  @override
  String adminPricingDeleteRuleBody(String name) {
    return 'Ordini per $name cadrà di nuovo alla regola successiva in priorità, o la tassa di default.';
  }

  @override
  String get adminPricingRuleSaved => 'Regola salvata';

  @override
  String get adminPricingRuleDeleted => 'Regola cancellata';

  @override
  String get adminPricingSelectTarget =>
      'Scegli prima un negozio o una regione';

  @override
  String get adminPricingAmountInvalid => 'Inserire una tassa tra 15 e 500 EGP';

  @override
  String get adminPricingAutoTitle => 'Prezzi automatici';

  @override
  String get adminPricingAutoFormula =>
      'Fee = max(15, tassa di base + per-km x distanza stradale in km)';

  @override
  String get adminPricingExampleDistance => 'Distanza di esempio (km)';

  @override
  String adminPricingPreviewFare(String km, String fare) {
    return 'Tariffa per $km km: $fare EGP';
  }

  @override
  String get adminPricingAutoInvalid =>
      'Inserire numeri validi. Costo base fino a 500, per km fino a 50.';

  @override
  String deliveryFeeFrom(String amount) {
    return 'Da $amount';
  }

  @override
  String get deliveryFeeCalculating => 'Calcolo della tassa di consegna...';

  @override
  String get deliveryFeeUnavailable =>
      'Non è possibile calcolare la tassa di consegna';

  @override
  String get deliveryFeePickLocation =>
      'Scegli la tua posizione di consegna per vedere la tassa';

  @override
  String get deliveryFeeUpdatedReviewTotal =>
      'La quota di consegna è cambiata. Si prega di rivedere il nuovo totale, quindi effettuare l\'ordine.';

  @override
  String get merchantMinOrderHelper =>
      'Il valore dell\'ordine più basso accetta il negozio.';

  @override
  String get merchantDeliveryTimeHelper =>
      'Tempo di consegna previsto in pochi minuti, indicato al cliente.';

  @override
  String get merchantDeliveryPolicyNote =>
      'Questi valori sono impostati dal Delwaqty squadra. Contattare il supporto per cambiarli.';

  @override
  String get barcodeScanToFill => 'Scansione per riempire';

  @override
  String get barcodeDuplicateError =>
      'Un altro prodotto in questo negozio utilizza già questo codice a barre';

  @override
  String get scannerTitle => 'Scansione del codice a barre';

  @override
  String get scannerTorch => 'Torcia';

  @override
  String get scannerEnterManually => 'Digitare il codice a barre manualmente';

  @override
  String get scannerManualHint => 'Numero di codice a barre';

  @override
  String get scannerAimHint =>
      'Puntare la fotocamera al codice a barre del prodotto';

  @override
  String get scannerPermissionNeeded =>
      'L\'accesso alla telecamera è necessario per la scansione dei codici a barre. È ancora possibile digitare il codice a barre manualmente.';

  @override
  String get scannerGrantPermission => 'Consentire la fotocamera';

  @override
  String get scannerOpenSettings => 'Impostazioni aperte';

  @override
  String get productModifierRequiredError =>
      'Si prega di selezionare prima le opzioni richieste';

  @override
  String get modifiersManage => 'Modificatori';

  @override
  String get modifierAddGroup => 'Aggiungi gruppo';

  @override
  String get modifierAddOption => 'Aggiungi l\'opzione';

  @override
  String get modifierGroupTitle => 'Gruppo di modifica';

  @override
  String get modifierOptionTitle => 'Opzione di modifica';

  @override
  String get modifierNameEn => 'Nome (Italiano)';

  @override
  String get modifierNameAr => 'Nome (arabo)';

  @override
  String get modifierPriceAdjustment => 'Regolazione dei prezzi';

  @override
  String get modifierMaxSelections => 'Max selezioni (0 = illimitato)';

  @override
  String get modifierMaxInvalid => 'Inserisci un numero intero, 0 o più';

  @override
  String get modifierEmptyGroups => 'Nessun gruppo di modificatori ancora';

  @override
  String get accountSuspendedBody =>
      'Il tuo accesso all\'amministratore e\' stato sospeso. Contattare il proprietario della piattaforma se si ritiene che questo sia un errore.';

  @override
  String get appInvitationsTitle => 'App download inviti';

  @override
  String get appInvitationsSubtitle =>
      'Il tuo ruolo approvato ha una sua app. Scaricala qui e accedi con lo stesso account.';

  @override
  String get appInvitationsEmpty =>
      'Non ci sono inviti app attivi per questo account. I ruoli approvati appaiono qui dopo l\'attivazione.';

  @override
  String get appInvitationsLoadFailed =>
      'Non posso controllare i tuoi inviti. Riprova.';

  @override
  String get appInvitationUnavailable =>
      'Questo invito non è più attivo. Contatta il supporto se hai bisogno di aiuto.';

  @override
  String get appInvitationProvider => 'Venditore Delwaqty';

  @override
  String get appInvitationDriver => 'Delwaqty Consegna';

  @override
  String get appInvitationAdmin => 'Delwaqty Amministrazioni';

  @override
  String get appInvitationApproved => 'Approvato e attivo';

  @override
  String get appInvitationDownload => 'Scarica l\'app';

  @override
  String get appInvitationDownloading => 'Scarica in modo sicuro...';

  @override
  String get appInvitationInstallReady =>
      'Il download verificato è pronto. Seguire il prompt di installazione.';

  @override
  String get appInvitationInstall => 'Installazione';

  @override
  String get appInvitationOpen => 'Aprire';

  @override
  String get appInvitationUpdate => 'Aggiornamento';

  @override
  String get appInvitationUpToDate => 'Installato e aggiornato';

  @override
  String get appInvitationDownloadFailed =>
      'Il download non poteva iniziare. Controllare la connessione e il permesso di installazione, quindi riprovare.';

  @override
  String get appInvitationsFooter =>
      'Il download di un\'app non garantisce un ruolo. L\'accesso segue l\'approvazione del tuo account corrente. Il permesso di installazione Android può essere richiesto.';

  @override
  String get adminProviderPricing => 'Prezzi di Merchant';

  @override
  String get adminProviderPricingDesc =>
      'Impostare tariffe orarie e fisse per i commercianti di home-service e le categorie di default';

  @override
  String get providerPricingTabProviders => 'Venditori';

  @override
  String get providerPricingTabCategories => 'Di default di categoria';

  @override
  String get providerPricingSearchHint => 'Ricerca per nome o città';

  @override
  String get providerPricingAllCategories => 'Tutti i gruppi';

  @override
  String get providerPricingHourly => 'Tasso orario';

  @override
  String get providerPricingFixedMin => 'Prezzo fisso da';

  @override
  String get providerPricingFixedMax => 'Prezzo fisso a';

  @override
  String get providerPricingNote => 'Nota (opzionale)';

  @override
  String get providerPricingCustom => 'Personale';

  @override
  String get providerPricingCategoryDefault => 'Categoria di default';

  @override
  String get providerPricingPlatformDefault => 'Di default della piattaforma';

  @override
  String get providerPricingNoFixed => 'Nessun prezzo fisso';

  @override
  String get providerPricingEditTitle => 'Modifica dei prezzi';

  @override
  String get providerPricingSaved => 'Prezzi aggiornati';

  @override
  String get providerPricingFailed => 'Non potrebbe aggiornare i prezzi';

  @override
  String get providerPricingEmpty => 'Nessun mercante nella tua portata';

  @override
  String get providerPricingReadOnlyHint =>
      'I default di categoria possono essere modificati solo dal proprietario o dagli amministratori di paese';

  @override
  String get providerPricingLeaveEmpty =>
      'Lasciare vuoto per utilizzare il default';

  @override
  String get providerMyPricing => 'I miei prezzi';

  @override
  String get providerMyPricingAdminNote =>
      'I prezzi sono fissati dall\'amministrazione. Contattare il supporto per richiedere un cambiamento.';

  @override
  String get providerMyPricingEmpty => 'Nessun profilo di servizio ancora';

  @override
  String get closesNextDay => 'Chiude il giorno successivo';

  @override
  String get open24Hours => 'Aperto 24 ore';

  @override
  String get cashToCollectTitle => 'Contanti da raccogliere';

  @override
  String cashToCollectBody(String amount) {
    return 'Consegnato. Collezioni $amount dal cliente, quindi confermare.';
  }

  @override
  String get collectCashCta => 'Contanti raccolti';

  @override
  String get cashCollectedTitle => 'Contanti raccolti';

  @override
  String cashCollectedBody(String amount) {
    return 'Raccolti $amount. Appare nella tua liquidazione.';
  }

  @override
  String get rateDriverAfterCollection =>
      'È possibile votare il conducente una volta che il denaro è raccolto.';

  @override
  String get cashCollectionStateError =>
      'Non poteva caricare lo stato della collezione. Controllare la connessione e riprovare.';

  @override
  String get driverReviewHint =>
      'Scrivi la tua recensione del corriere (opzionale)';

  @override
  String get providerPricingInvalidInput =>
      'Inserisci un numero valido all\'interno dell\'intervallo consentito';

  @override
  String providerPricingShowingOf(int shown, int total) {
    return 'Mostrare $shown di $total';
  }

  @override
  String get providerPricingLoadMore => 'Caricamento di più';

  @override
  String get otaTitle => 'Un nuovo aggiornamento è disponibile';

  @override
  String get otaIntro =>
      'Nuovi miglioramenti sono pronti per l\'installazione.';

  @override
  String get otaIntroHint =>
      'L\'aggiornamento verrà scaricato e installato senza reinstallare l\'app.';

  @override
  String get otaDownloading => 'Scarica...';

  @override
  String get otaReadyTitle => 'L\'aggiornamento è pronto per l\'installazione';

  @override
  String get otaReadyBody =>
      'L\'aggiornamento è stato scaricato. Toccare Install per terminare.';

  @override
  String get otaPermissionBody =>
      'Consenti Delwaqty per installare gli aggiornamenti nella schermata delle impostazioni, quindi tornare indietro. L\'installazione continuerà da sola e il download viene mantenuto.';

  @override
  String get otaDownloadFailed =>
      'Non è possibile scaricare l\'aggiornamento. Controlla la tua connessione e riprova.';

  @override
  String get otaInstallFailed =>
      'Non è possibile avviare l\'installazione. Toccare Install per riprovare.';

  @override
  String get otaChecksumFailed =>
      'L\'aggiornamento scaricato non poteva essere verificato. Toccare Aggiorna ora per scaricarlo di nuovo.';

  @override
  String get otaLater => 'Più tardi.';

  @override
  String get otaUpdateNow => 'Aggiorna ora';

  @override
  String get otaInstall => 'Installazione';

  @override
  String get otaRetry => 'Prova di nuovo';

  @override
  String get minVersionTitle => 'Aggiornare l\'app';

  @override
  String get minVersionBody =>
      'Questa versione è troppo vecchia per continuare a lavorare. Aggiorna ora per continuare.';

  @override
  String get minVersionNoBuild =>
      'La nuova versione non è ancora pronta. Riprova in un momento.';

  @override
  String get whatsappLaunchUnavailable =>
      'WhatsApp non poteva aprire. Copiare il codice e inviarlo manualmente.';

  @override
  String get whatsappOtpRateLimited =>
      'Troppe richieste. Per favore riprovate più tardi.';

  @override
  String get whatsappNotConfigured =>
      'La verifica di WhatsApp non è ancora disponibile. È ancora possibile accedere con Google.';

  @override
  String get approved => 'Approvato';

  @override
  String get settled => 'Liquidato';

  @override
  String get collected => 'Collezionato';

  @override
  String get outstanding => 'Eccezionale';

  @override
  String get underReview => 'Sottotitoli';

  @override
  String get failed => 'Non riuscito';

  @override
  String get reconciliation => 'Riconciliazione';

  @override
  String get totalCollected => 'Totale raccolto';

  @override
  String get approvedSettlements => 'Liquidazioni approvate';

  @override
  String get closingOutstanding => 'Chiusura eccezionale';

  @override
  String get collectionLedger => 'Collezione Ledger';

  @override
  String get noCollections => 'Nessuna raccolta';

  @override
  String get noCollectionsYet =>
      'Non hanno ancora ricevuto top-up in questa regione.';

  @override
  String get platformCollectionsAllRegions =>
      'Collezioni di Piattaforma (tutte le regioni)';

  @override
  String get platformSettlementsAllRegions =>
      'Liquidazioni piattaforma (tutte le regioni)';

  @override
  String get graceLimitLabel => 'Limite';

  @override
  String get graceUsedLabel => 'Usato';

  @override
  String get graceRemainingLabel => 'Rimanere';

  @override
  String revokeSanctionConfirm(Object role, Object type) {
    return 'Revoke $type per $role?';
  }

  @override
  String get adminRegionScopeTitle => 'Regione Ambito';

  @override
  String get adminRegionSelectUser =>
      'Selezionare un utente amministratore per gestire l\'ambito';

  @override
  String get adminRegionScopeSubtitle =>
      'Assegnare l\'area di accesso agli utenti di livello amministrativo a qualsiasi livello (governorato, markaz, distretto, villaggio, ...). Un amministratore senza incarichi è globale.';

  @override
  String get adminManagement => 'Gestione degli amministratori';

  @override
  String get customerTourStep1Title => 'Scopri tutto ciò che ti circonda';

  @override
  String get customerTourStep1Body =>
      'Ristoranti, mercati, servizi di casa e altro ancora, tutti dalla schermata principale di fronte a voi.';

  @override
  String get customerTourStep3Title => 'Traccia il tuo ordine dal vivo';

  @override
  String get customerTourStep3Body =>
      'Seguire il vostro ordine sulla mappa e ottenere una notifica ad ogni passo fino a raggiungere la porta.';

  @override
  String get customerTourStep4Title => 'Il portafoglio e le ricompense';

  @override
  String get customerTourStep4Body =>
      'Tieni d\'occhio il saldo del portafoglio e raccogli punti di ricompensa con ogni ordine.';

  @override
  String get customerTourStep5Title => 'Menu e notifiche';

  @override
  String get customerTourStep5Body =>
      'Dal menu laterale si raggiungono i vostri ordini, profili e reclami, e la campana vi mantiene aggiornati.';

  @override
  String get merchantGuideStep1Title => 'Apri i tuoi prodotti';

  @override
  String get merchantGuideStep1Body =>
      'Dal tuo cruscotto, apri lo schermo dei prodotti per vedere e gestire tutto quello che vendi.';

  @override
  String get merchantGuideStep2Title => 'Toccare il pulsante Aggiungi';

  @override
  String get merchantGuideStep2Body =>
      'Tocca il tasto + per iniziare ad aggiungere un nuovo prodotto al tuo catalogo.';

  @override
  String get merchantGuideStep3Title => 'Una vera foto e un nome chiaro';

  @override
  String get merchantGuideStep3Body =>
      'Aggiungi una vera foto, un nome chiaro e una breve descrizione in modo che i clienti acquistino più velocemente.';

  @override
  String get merchantGuideStep4Title => 'Prezzo e stock';

  @override
  String get merchantGuideStep4Body =>
      'Impostare il prezzo giusto e mantenere la quantità fino ad oggi in modo che i clienti vedono sempre ciò che è disponibile.';

  @override
  String get merchantGuideStep5Title => 'Salvare e iniziare a vendere';

  @override
  String get merchantGuideStep5Body =>
      'Una volta salvato, il prodotto è nel tuo catalogo e i clienti lo vedono ogni volta che è disponibile - è possibile modificarlo o fermarlo in qualsiasi momento.';

  @override
  String get merchantGuideOpenTooltip => 'Come aggiungere prodotti';

  @override
  String get cashierLicenseTitle => 'Patente di cassa';

  @override
  String get cashierLicenseStartTrial => 'Avvio di prova gratuita di 30 giorni';

  @override
  String get cashierLicenseIssuePaid => 'Emissione di una licenza pagata';

  @override
  String get cashierLicenseYourKey => 'Chiave di licenza';

  @override
  String get cashierLicenseKeyHint =>
      'Inserisci questo codice nel Delwaqty App di cassa. Tienila privata.';

  @override
  String get cashierLicenseCopy => 'Codice copia';

  @override
  String get cashierLicenseCopied => 'Codice copiato';

  @override
  String get cashierLicenseNone => 'Ancora nessuna licenza';

  @override
  String get cashierLicenseDaysOptional => 'Giorni (opzionale)';

  @override
  String get cashierLicenseTrialUsed =>
      'La prova gratuita era già usata per questo negozio.';

  @override
  String get cashierLicenseAdminOnly =>
      'Le licenze a pagamento sono rilasciate solo dal proprietario della piattaforma.';

  @override
  String get cashierLicenseNotAllowed =>
      'Non è consentito rilasciare una licenza per questo negozio.';

  @override
  String get cashierLicenseIssueFailed =>
      'Non poteva emettere la licenza. Riprova.';

  @override
  String get cashierLicenseInvalidDays => 'I giorni devono essere tra 1 e 400.';

  @override
  String get cashierLicenseNeverExpires => 'Non scade mai';

  @override
  String cashierLicenseExpiresOn(String date) {
    return 'Scade il $date';
  }

  @override
  String get cashierLicensePrices => 'Prezzi di licenza Cashier';

  @override
  String cashierLicensePlanWithPrice(String plan, int price) {
    return '$plan: $price EGP';
  }

  @override
  String cashierLicensePlanPriceSoon(String plan) {
    return '$plan: prezzo in arrivo';
  }

  @override
  String get cashierLicensePlanTrial => 'Prove libere';

  @override
  String get cashierLicensePlanMonthly => 'Mensile';

  @override
  String get cashierLicensePlanBimonthly => 'Due mesi';

  @override
  String get cashierLicensePricesUnavailable => 'Non poteva caricare i prezzi';

  @override
  String get cashierLicensePlanQuarterly => 'Trimestrale';

  @override
  String get cashierLicensePlanSemiannual => 'Sei mesi';

  @override
  String get cashierLicensePlanAnnual => 'Annuale';

  @override
  String get cashierLicensePlanLifetime => 'Tempo di vita';

  @override
  String get cashierLicenseOpen => 'Patente di cassa';

  @override
  String get cashierLicenseIssue => 'Fascicolo';

  @override
  String get cashierLicenseStatusIssued => 'Emessa, non attivata';

  @override
  String get cashierLicenseStatusActive => 'Attivo';

  @override
  String get cashierLicenseStatusExpired => 'Scadenza';

  @override
  String get cashierLicenseStatusSuspended => 'Sospeso';

  @override
  String get cancelOrderConfirmBody =>
      'Annullare l\'ordine? Se hai già pagato, l\'importo è rimborsato.';

  @override
  String get cancelOrderLimitNote =>
      'È possibile annullare 2 ordini al mese. Una terza cancellazione nello stesso mese sospende il tuo account per alcuni giorni. Se ciò accade, contattare il supporto nell\'app per spiegare le cancellazioni ripetute.';

  @override
  String get cancelOrderKeep => 'Mantenere ordine';

  @override
  String get cancelOrderDone => 'Ordinanza annullata';

  @override
  String get cancelOrderOutForDelivery =>
      'L\'ordine è già fuori per la consegna e non può essere cancellato qui.';

  @override
  String get cancelOrderNotAllowed =>
      'Questo ordine non può più essere annullato.';

  @override
  String get cancelOrderFailed => 'Non poteva cancellare l\'ordine. Riprova.';

  @override
  String get refundRequestTitle => 'Richiedi un rimborso';

  @override
  String get refundReasonMissingItem => 'Articolo mancante';

  @override
  String get refundReasonWrongItem => 'Articolo sbagliato';

  @override
  String get refundReasonQuality => 'Problema di qualità';

  @override
  String get refundReasonLate => 'Arrivato troppo tardi';

  @override
  String get refundReasonDamaged => 'Danneggiato';

  @override
  String get refundReasonOther => 'Altri';

  @override
  String get refundDetailsHint => 'Dicci cosa è successo (opzionale)';

  @override
  String get refundSubmit => 'Invia richiesta';

  @override
  String get refundRequestSent => 'Richiesta di rimborso inviata';

  @override
  String get refundStatusPending => 'Richiesta di rimborso in recensione';

  @override
  String get refundStatusApproved => 'Rimborso aggiunto al tuo portafoglio:';

  @override
  String get refundStatusRejected => 'Richiesta di rimborso respinta';

  @override
  String get refundErrorAlready =>
      'Una richiesta di rimborso esiste già per questo ordine.';

  @override
  String get refundErrorWindow =>
      'La finestra di rimborso di 14 giorni è passata.';

  @override
  String get refundErrorNotEligible =>
      'Questo ordine non è idoneo per un rimborso.';

  @override
  String get refundErrorGeneric =>
      'Non è possibile inviare la richiesta di rimborso. Riprova.';

  @override
  String get returnRequestTitle => 'Richiedi un ritorno';

  @override
  String get returnPolicyWarning =>
      'I contanti sono rimborsati solo restituendo l\'ordine. Le merci devono essere in buone condizioni e non devono essere cibo o bevande. Sostiene entrambi i costi di consegna: la consegna originale e la consegna di ritorno.';

  @override
  String returnCashBackHint(String goods, String delivery) {
    return 'Prezzo delle merci: $goods EGP. La consegna originale ($delivery EGP) non è rimborsato; la consegna del reso viene detratta dal rimborso.';
  }

  @override
  String get returnFoodNotAllowed =>
      'Il cibo e la bevanda non possono essere restituiti.';

  @override
  String get returnUseReturn =>
      'Gli ordini di cassa sono rimborsati solo per restituzione.';

  @override
  String get returnRequestSent => 'Richiesta di restituzione inviata';

  @override
  String get returnStatusPending => 'Richiesta di ritorno in recensione';

  @override
  String get returnStatusApproved => 'Ritorno approvato — cash back:';

  @override
  String get returnAwaitingHandover =>
      'I contanti saranno consegnati a voi quando il ritorno è raccolto.';

  @override
  String get returnHanded => 'Contanti restituiti.';

  @override
  String get adminReturnKind => 'Ritorno (cash)';

  @override
  String get adminRefundKind => 'Rimborso (wallet)';

  @override
  String get adminReturnCondition => 'I beni sono in buone condizioni';

  @override
  String get adminReturnConditionRequired =>
      'Confermare le merci sono in buone condizioni prima';

  @override
  String get adminReturnFeeHint => 'Spese di consegna (EGP)';

  @override
  String get adminReturnFeeRequired => 'Inserire la quota di consegna del reso';

  @override
  String get adminReturnApproveBody =>
      'Contanti di ritorno al cliente (beni meno consegna di ritorno):';

  @override
  String get adminReturnConfirmHanded => 'Confermare i contanti consegnati';

  @override
  String get adminReturnHanded => 'Spese di cassa registrate';

  @override
  String get adminRefundRequests => 'Richiesta di rimborso';

  @override
  String get adminRefundNone => 'Nessuna richiesta di rimborso in sospeso';

  @override
  String get adminRefundApproveBody =>
      'Credita questo importo al portafoglio del cliente:';

  @override
  String get adminRefundRejectHint => 'Motivo indicato al cliente';

  @override
  String get adminRefundNoteRequired => 'Un motivo è tenuto a rifiutare';

  @override
  String get adminRefundApproved => 'Rimborso approvato e accreditato';

  @override
  String get adminRefundRejected => 'Richiesta di rimborso respinta';

  @override
  String get merchantPayouts => 'Sovvenzioni e registro';

  @override
  String get payoutRequest => 'Richiesta pagamento';

  @override
  String get payoutRequested => 'Richiesta di pagamento inviata';

  @override
  String get payoutRequestsTitle => 'Richieste di pagamento';

  @override
  String get payoutLedgerTitle => 'Registro';

  @override
  String get payoutLedgerEmpty => 'Nessuna registrazione del registro';

  @override
  String get payoutStatusApproved => 'Approvato';

  @override
  String get payoutErrorBalance => 'L\'importo è più del saldo disponibile.';

  @override
  String get payoutErrorPending =>
      'Hai già una richiesta di pagamento in sospeso.';

  @override
  String get payoutErrorAmount =>
      'Inserisci un importo valido (fino a 2 decimali).';

  @override
  String get payoutErrorGeneric =>
      'Non poteva completare l\'azione di pagamento. Riprova.';

  @override
  String get payoutErrorForbidden => 'Non hai il permesso di farlo.';

  @override
  String get adminPayoutRequests => 'Richieste di pagamento';

  @override
  String get adminPayoutNone => 'Nessuna richiesta di pagamento in sospeso';

  @override
  String get adminPayoutApproveBody =>
      'Approva e addebita il mercante guidato da:';

  @override
  String get adminPayoutApproved => 'Pagamenti approvati';

  @override
  String get adminPayoutRejected => 'Pagamenti respinti';

  @override
  String get payoutErrorMerchantUnsupported =>
      'I pagamenti non sono ancora supportati per gli account con più di un negozio, o senza un negozio.';

  @override
  String get adminPayoutManualNote =>
      'L\'approvazione registra solo l\'addebito nel registro del commerciante. Il trasferimento effettivo (InstaPay, Vodafone Cash o cash) viene effettuato manualmente dal personale.';

  @override
  String get adminWithdrawalApproveBody =>
      'Approvo questo prelievo. L\'importo era già tenuto dal saldo del conducente quando la richiesta è stata creata.';

  @override
  String get adminWithdrawalApproved => 'Approvazione del prelievo';

  @override
  String get adminWithdrawalRejected =>
      'Rifiutato il ritiro — l\'importo detenuto è stato restituito al conducente';

  @override
  String get adminWithdrawalMarkedPaid => 'Ritiro indicato come pagato';

  @override
  String get adminWithdrawalMarkPaid => 'Marco pagato';

  @override
  String get adminWithdrawalMarkPaidBody =>
      'Registrare che il bonifico bancario per questo prelievo è stato inviato?';

  @override
  String get adminWithdrawalManualNote =>
      'L\'approvazione autorizza solo il trasferimento. L\'importo era già detenuto dal saldo del conducente al momento della richiesta; la marcatura pagava solo i record che il bonifico era stato inviato.';

  @override
  String get adminWithdrawalRejectHint => 'Motivo indicato al conducente';

  @override
  String get adminWithdrawalNone => 'Nessuna richiesta di prelievo';

  @override
  String get adminPayoutReverse => 'Contributo inverso';

  @override
  String get adminPayoutReverseHint => 'Ragione mostrata al commerciante';

  @override
  String get adminPayoutReversed => 'Pagamenti invertiti';

  @override
  String get adminPayoutMarkedPaid => 'Pagamenti indicati come a pagamento';

  @override
  String get adminPayoutMarkPaid => 'Marco pagato';

  @override
  String get adminPayoutMarkPaidBody =>
      'Registrare che il bonifico bancario per questa vincita è stato inviato?';

  @override
  String get payoutStatusReversed => 'Invertito';

  @override
  String get cartConflictTitle => 'Articoli da un altro negozio';

  @override
  String cartConflictMessage(String merchantName) {
    return 'Il tuo carrello ha articoli da $merchantName. Aggiungendo questo articolo li sgombererà e avviare un nuovo carrello da questo negozio.';
  }

  @override
  String get cartConflictStartNew => 'Avviare nuovo carrello';

  @override
  String get cartConflictMultiTitle => 'Aggiungi da un altro negozio?';

  @override
  String cartConflictMultiMessage(String merchantName) {
    return 'Il tuo carrello ha articoli da $merchantName. È possibile aggiungere anche da questo negozio - solo 5 EGP consegna extra per il negozio in più.';
  }

  @override
  String get cartConflictMultiAdd => 'Aggiungi da un altro negozio (+5 EGP)';

  @override
  String get cartMultiStoreFeeNote => '+5 EGP consegna per ogni negozio extra';

  @override
  String get cartOtherStoresLabel =>
      'Il tuo carrello ha articoli da altri negozi';

  @override
  String checkoutOrdersPartialFailure(int count) {
    return 'Ordini da $count I negozi sono passati, ma il resto ha colpito un problema. Quelli posti sono nei Miei Ordini.';
  }

  @override
  String get checkoutOrdersAlreadyPlaced =>
      'Questi ordini erano già stati posti. Li troverai nei Miei Ordini.';

  @override
  String get fulfillmentTypeLabel => 'Tipo di riempimento';

  @override
  String get fulfillmentTypeDelivery => 'Consegna';

  @override
  String get fulfillmentTypeShipping => 'Spedizione';

  @override
  String get fulfillmentTypeHelper =>
      'Un negozio che navi a governatorati non condivide mai un carrello con altri negozi.';

  @override
  String get appSection => 'App';

  @override
  String get chooseAppLanguage => 'Scegli la lingua dell\'app';

  @override
  String get languageChangeAnytime =>
      'È possibile modificare la lingua dell\'app in qualsiasi momento.';

  @override
  String get contactUs => 'Contattaci';

  @override
  String get adminDeliveryPricing => 'Prezzo di consegna';

  @override
  String get adminDeliveryPricingNote =>
      'Le modifiche si applicano solo alle nuove richieste di consegna. Rides già richiesto mantenere il loro prezzo.';

  @override
  String get adminPricingBaseFee => 'Tassa di base';

  @override
  String get adminPricingPerKm => 'Al km';

  @override
  String get adminPricingPerKg => 'Al kg';

  @override
  String get adminPricingMinFee => 'Tassa minima';

  @override
  String get adminPricingPriorityX => 'moltiplicatore di priorità';

  @override
  String get adminPricingExpressX => 'Moltiplicatore espresso';

  @override
  String get adminPricingActive => 'Attivo';

  @override
  String get adminPricingInvalid =>
      'Inserire numeri validi. Tasse: base e minimo fino a 500, per km e per kg fino a 50. Moltiplicatori tra 1 e 3.';

  @override
  String get adminPricingNotSaved =>
      'Non salvato. Non hai il permesso di modificare i prezzi di consegna.';

  @override
  String get adminPricingDisableWarning =>
      'Spegnere questo blocco nuove richieste di questo tipo di servizio fino a quando non è acceso di nuovo.';

  @override
  String adminPricingConfirmSample(String fare) {
    return 'Tariffa del campione per 5 km, 1 kg, standard: $fare';
  }

  @override
  String get adminPricingConfirmOff =>
      'Questo servizio sarà disattivato. Le nuove richieste saranno bloccate.';

  @override
  String get permShopTypesManage => 'Gestire i tipi di negozio';

  @override
  String get adminPricingSaved => 'Prezzo salvato';

  @override
  String get adminPricingReadOnly =>
      'Solo gli amministratori di livello nazionale e il proprietario possono modificare i prezzi. Potete vederli qui.';

  @override
  String adminPricingConfirmTitle(String service) {
    return 'Salvare i prezzi per $service?';
  }

  @override
  String get adminPricingConfirmNewOnly => 'Riguarda solo le nuove richieste.';

  @override
  String get loginSecurityTitle => 'Accesso e sicurezza';

  @override
  String get showSavedPassword => 'Mostra la password salvata';

  @override
  String get savedPasswordTitle => 'Password salvata';

  @override
  String get noSavedPassword =>
      'Nessuna password viene salvata su questo dispositivo. Accendere il login impronte digitali per salvarlo qui.';

  @override
  String get deviceLockReason =>
      'Conferma che sei tu con la tua impronta digitale o la serratura del telefono';

  @override
  String get deviceLockFailed =>
      'Non posso confermare la tua identità. Non e\' stato cambiato niente.';

  @override
  String get setLoginPassword => 'Impostare o modificare la password di login';

  @override
  String get setLoginPasswordHint =>
      'Utilizzare questa password con la tua e-mail o nome utente per accedere.';

  @override
  String get loginPasswordSaved => 'Password salvata. Puoi iscriverti ora.';

  @override
  String get changeEmail => 'Modifica e-mail';

  @override
  String get changeEmailHint =>
      'Inviamo un link di conferma al nuovo indirizzo. La tua email cambia solo dopo averlo aperto.';

  @override
  String get newEmailLabel => 'Nuova email';

  @override
  String get emailChangeSent =>
      'Controlla la tua nuova email e apri il link per confermare la modifica.';

  @override
  String get adminWorkRequests => 'Richieste di lavoro';

  @override
  String get workRequestsEmpty => 'Nessuna richiesta di lavoro in sospeso';

  @override
  String get workRequestsEmptyApproved => 'Nessuna applicazione autorizzata';

  @override
  String get workRequestsEmptyRejected => 'Nessuna domanda respinta';

  @override
  String get workRequestsEmptyAll => 'Nessuna applicazione ancora';

  @override
  String get workRequestsOwnerOnly =>
      'Solo il proprietario può rivedere le richieste di lavoro';

  @override
  String get workRequestDetails => 'Dettagli dell\'applicazione';

  @override
  String get workRequestViewDetails => 'Visualizza dettagli';

  @override
  String get workRequestSubmittedAt => 'Inviato';

  @override
  String get workRequestsTitleShort => 'Applicazioni';

  @override
  String get workRequestFilterType => 'Tipologia';

  @override
  String get workRequestRejectTitle => 'Respiro l\'applicazione';

  @override
  String get workRequestReasonRequired => 'Motivo di iniezione richiesto';

  @override
  String get workRequestNoDocuments => 'Nessun documento allegato';

  @override
  String get workRequestTypeAreaAdmin => 'Admin di area';

  @override
  String get workRequestFieldFullName => 'Nome completo';

  @override
  String get workRequestFieldService => 'Servizio';

  @override
  String get workRequestFieldWhy => 'Perché vuole lavorare con noi';

  @override
  String get workRequestDocuments => 'Documenti';

  @override
  String get adminUrgentInbox => 'Ha bisogno di attenzione ora';

  @override
  String get workRequestTypeMerchant => 'Venditore';

  @override
  String get workRequestTypeProvider => 'Merchant (servizi)';

  @override
  String get workRequestTypeDriver => 'Corriere di consegna';

  @override
  String get workRequestIdCard => 'Foto d\'identità nazionale';

  @override
  String get workRequestViewIdCard =>
      'Visualizza foto di identificazione nazionale';

  @override
  String get workRequestNoIdCard =>
      'Nessun documento d\'identità (non richiesto per i commercianti)';

  @override
  String get workRequestOptionalDocs => 'Documenti facoltativi inviati';

  @override
  String get workRequestDrivingLicense => 'Patente di guida';

  @override
  String get workRequestTradeLicense => 'Patente di commercio';

  @override
  String get workRequestCommercialRegister => 'Registro commerciale';

  @override
  String get workRequestConfirmApprove =>
      'Approva questa richiesta? Il membro diventa questo tipo di account ed è invitato a scaricare l\'app corrispondente.';

  @override
  String get authOr => 'o';

  @override
  String get authContinueWithGoogle => 'Continua con Google';

  @override
  String get authContinueWithFacebook => 'Continua con Facebook';

  @override
  String get authLoginIdentifierHint => 'Mobile, nome utente o e-mail';

  @override
  String get forgotPasswordIntro =>
      'Non preoccuparti! Inserisci la tua email e ti invieremo un link di reset.';

  @override
  String get forgotPasswordSendLink => 'Invia il link';

  @override
  String get forgotPasswordSent =>
      'Se questa e-mail è registrata con noi, un link di reset ti raggiungerà in pochi minuti. Controlla anche la cartella spam.';

  @override
  String get forgotPasswordEmailInvalid =>
      'Inserisci l\'indirizzo e-mail del tuo account.';

  @override
  String get biometricSignInFirst =>
      'Accedi una volta prima con la tua password. Dopo di che, impronte digitali di login funziona.';

  @override
  String forgotPasswordResendIn(int seconds) {
    return 'Rimandare in $seconds- Sì.';
  }

  @override
  String get authFullNameHint => 'Nome completo';

  @override
  String get authMobileHint => 'Numero di cellulare';

  @override
  String get authAgreeTo => 'Sono d\'accordo';

  @override
  String get authTermsLink => 'Termini e condizioni';

  @override
  String get authTermsRequired =>
      'È necessario accettare i termini per continuare.';

  @override
  String get authHaveAccount => 'Hai gia\' un account?';

  @override
  String get authSessionExpired =>
      'La tua sessione e\' finita. Per favore, firma di nuovo.';

  @override
  String get authInvalidCredentials => 'Dati di accesso sbagliato o password.';

  @override
  String get authTooManyAttempts =>
      'Troppi tentativi. Si prega di riprovare in un po \'.';

  @override
  String get authSignupFailed =>
      'Non potevamo creare il tuo account in questo momento. Per favore riprovate più tardi.';

  @override
  String get authApplicantHint =>
      'Novità qui? Crea prima un account cliente, quindi tocca \"Lavorare con noi\" nel tuo profilo da applicare.';

  @override
  String get resetPasswordTitle => 'Impostare una nuova password';

  @override
  String get resetPasswordIntro =>
      'Scegli una nuova password per il tuo account.';

  @override
  String get resetPasswordSave => 'Salva la password';

  @override
  String get resetPasswordDone =>
      'La password è cambiata. Accedi con la tua nuova password.';

  @override
  String get resetPasswordFailed =>
      'Non poteva cambiare la password. Il link potrebbe essere scaduto. Ne richieda una nuova.';

  @override
  String get workSvcMotorcycle => 'Moto';

  @override
  String get workSvcTukTuk => 'Tuk-tuk';

  @override
  String get workSvcTricycle => 'Triciclo';

  @override
  String get workSvcCar => 'Carrozzeria';

  @override
  String get workSvcRestaurant => 'Ristorante';

  @override
  String get workSvcCafe => 'Caffetteria';

  @override
  String get workSvcBakery => 'Panificio';

  @override
  String get workSvcSweets => 'Dolci';

  @override
  String get workSvcGrocery => 'Alimentari';

  @override
  String get workSvcSupermarket => 'Supermercato';

  @override
  String get workSvcFashion => 'Moda';

  @override
  String get workSvcElectronics => 'Elettronica';

  @override
  String get workSvcGeneral => 'Negozio generale';

  @override
  String get workSvcPlumbing => 'Idraulica';

  @override
  String get workSvcElectrical => 'Elettricità';

  @override
  String get workSvcCleaning => 'Pulizia';

  @override
  String get workSvcHandyman => 'Manichino';

  @override
  String get workSvcCarpentry => 'Carpenteria';

  @override
  String get workSvcAcMaintenance => 'Manutenzione AC';

  @override
  String get workSvcPainting => 'Pittura';

  @override
  String get workSvcPestControl => 'Controllo dei parassiti';

  @override
  String get workSvcApplianceRepair => 'Riparazione dell\'appliance';

  @override
  String get workSvcDoctor => 'Dottore';

  @override
  String get workSvcClinic => 'Clinica';

  @override
  String get workSvcHomeServices => 'Servizi di ristorazione';

  @override
  String get workSvcAdvertising => 'Pubblicità e promozione';

  @override
  String get workSvcOther => 'Altri';

  @override
  String get workWithUsTitle => 'Lavora con noi';

  @override
  String get workWithUsSubtitle =>
      'Scegli il tipo di account e invia la tua richiesta';

  @override
  String get workWithUsChooseService => 'Scegli il servizio';

  @override
  String get workWithUsChooseVehicle => 'Scegli il veicolo';

  @override
  String get workWithUsBusinessName => 'Nome di affari';

  @override
  String get workWithUsFullName => 'Nome completo';

  @override
  String get workWithUsIdPhoto => 'Foto d\'identità';

  @override
  String get workWithUsRequired => 'Obbligo';

  @override
  String get workWithUsOptional => 'Facoltativo';

  @override
  String get workWithUsDrivingLicense => 'Patente di veicolo';

  @override
  String get workWithUsTradeLicense => 'Licenza commerciale / carta d\'imposta';

  @override
  String get workWithUsCommercialRegister => 'Registro commerciale';

  @override
  String get workWithUsOptionalNote =>
      'I documenti opzionali non sono richiesti ora e possono essere aggiunti in seguito.';

  @override
  String get workWithUsSubmit => 'Invia richiesta';

  @override
  String get workWithUsReviewNote =>
      'La vostra richiesta verrà esaminata dall\'amministrazione prima dell\'attivazione.';

  @override
  String get workWithUsAttached => 'Attaccato';

  @override
  String get workWithUsPendingTitle =>
      'La vostra richiesta è in corso di revisione';

  @override
  String get workWithUsPendingBody =>
      'Ti avviseremo non appena l\'amministrazione deciderà.';

  @override
  String get workWithUsCancel => 'Annulla richiesta';

  @override
  String get workWithUsCancelled => 'Richiesta annullata.';

  @override
  String get workWithUsRejectedTitle =>
      'La vostra ultima richiesta non è stata approvata';

  @override
  String get workWithUsSent =>
      'Richiesta inviata. Ti avviseremo dopo la recensione.';

  @override
  String get workWithUsIdRequired => 'La foto dell\'ID è richiesta.';

  @override
  String get workWithUsNameRequired => 'Inserisci il nome dell\'azienda.';

  @override
  String get workWithUsFullNameRequired => 'Inserisci il tuo nome completo.';

  @override
  String get workWithUsServiceRequired => 'Scegli prima un\'opzione.';

  @override
  String get workWithUsErrPending => 'Hai già una richiesta in esame.';

  @override
  String get workWithUsErrRate => 'Troppe richieste oggi. Riprova domani.';

  @override
  String get workWithUsErrUpload => 'Non poteva caricare il file. Riprova.';

  @override
  String get workWithUsErrNotEligible =>
      'Solo i clienti attivi possono inviare questa richiesta.';

  @override
  String get workWithUsAreaAdminRole =>
      'Admin di zona: segui un\'intera zona - visiti i negozi, li registri, mostri loro l\'app e segnali i problemi della tua zona. La richiesta va all\'ufficio, che ti contatta direttamente.';

  @override
  String get workWithUsAreaAdminRegion => 'La zona che seguirai';

  @override
  String get workWithUsAreaAdminWhy => 'Perché vuoi lavorare con noi?';

  @override
  String get workWithUsAreaAdminWhyRequired => 'Scrivi perché ti candidi.';

  @override
  String get workWithUsAreaAdminTermsAccept =>
      'Accetto le condizioni del ruolo';

  @override
  String get workWithUsAreaAdminTermsRequired => 'Accetta prima le condizioni.';

  @override
  String get workWithUsAreaAdminTermsClosed =>
      'Le candidature per il ruolo di admin di zona non sono aperte in questo momento. Riprova presto.';

  @override
  String get workWithUsAreaAdminRegionRequired => 'Scegli prima la zona.';

  @override
  String get workWithUsAreaAdminAlready => 'Sei già un admin di zona.';

  @override
  String workWithUsRejectedReason(String reason) {
    return 'Motivo: $reason';
  }

  @override
  String get workApprovedTitle =>
      'Congratulazioni! La vostra richiesta è stata approvata';

  @override
  String get workApprovedBody =>
      'Il tuo account è attivo. Scarica l\'app corrispondente e accedi con gli stessi dettagli.';

  @override
  String get workApprovedDownload => 'Scarica l\'app';

  @override
  String get workApprovedLater => 'Più tardi.';

  @override
  String get authSignupClosedTitle => 'Le nuove iscrizioni si aprono presto';

  @override
  String get authSignupClosedBody =>
      'Ci stiamo preparando ad accogliere nuovi membri. Se hai già un account, accedi di seguito.';

  @override
  String get authSignupClosedGoogle =>
      'Puoi anche continuare con Google dalla schermata di accesso.';

  @override
  String get authSignupBusy =>
      'Molte persone si stanno iscrivendo in questo momento. Si prega di riprovare in pochi minuti.';

  @override
  String get authSignupWait => 'Ti prego, aspetta un minuto, poi riprova.';

  @override
  String get linkExpiredTitle => 'Questo link non può più essere utilizzato';

  @override
  String get linkExpiredBody =>
      'Il link è scaduto o è già stato utilizzato. Se il tuo account non è ancora attivo, accedi e ti offriremo di inviare una nuova email di attivazione. Per un reset della password, richiedi un nuovo link di reset.';

  @override
  String get verifiedBadgeTitle => 'Tassetto verificato';

  @override
  String get verifiedBadgeGranted => 'L’account è verificato';

  @override
  String get verifiedBadgeNotGranted => 'L\'account non è verificato';

  @override
  String get verifiedBadgeGrant => 'Tassetto verificato Grant';

  @override
  String get verifiedBadgeRevoke => 'Rimuovere il distintivo verificato';

  @override
  String get verifiedBadgeDone => 'Tassetto verificato aggiornato';

  @override
  String get verifiedBadgeDocsMissing =>
      'I documenti richiesti non sono completi';

  @override
  String get verifiedBadgeReviewIncomplete =>
      'La revisione dell\'account non è ancora completa';

  @override
  String get verifiedBadgeNoPermission =>
      'Non hai il permesso di concedere la verifica';

  @override
  String get verifiedBadgeOwnerOnly =>
      'Solo il proprietario, o un amministratore il proprietario consentito, può concedere la verifica';

  @override
  String get verifiedBadgeDocIdCard => 'Carta d\'identità nazionale';

  @override
  String get verifiedBadgeDocDrivingLicense => 'Patente di guida';

  @override
  String get verifiedBadgeDocTradeLicense => 'Patente di commercio';

  @override
  String get verifiedBadgeDocCommercialRegister => 'Registro commerciale';

  @override
  String verifiedBadgeMissingDocs(String docs) {
    return 'Documenti mancanti: $docs';
  }

  @override
  String get workApprovedRibbon => 'Congratulazioni!';

  @override
  String get workApprovedLine => 'La sua richiesta e\' stata approvata.';

  @override
  String workApprovedAs(String role) {
    return 'Ora puoi lavorare con noi come $role.';
  }

  @override
  String get workRoleDriver => 'un corriere di consegna';

  @override
  String get workRoleMerchant => 'un mercante';

  @override
  String get workRoleProvider => 'un mercante';

  @override
  String get workApprovedDownloadDriver => 'Scarica l\'app del corriere';

  @override
  String get workApprovedDownloadMerchant => 'Scarica l\'app del commerciante';

  @override
  String get workApprovedDownloadProvider => 'Scarica l\'app del commerciante';

  @override
  String get saveAccountPromptTitle =>
      'Salvare questo account su questo dispositivo?';

  @override
  String get saveAccountPromptMessage =>
      'Risparmio richiede anche per il blocco di impronte o dispositivi ogni volta che si apre l\'app. La prossima volta è possibile accedere dal pulsante account salvati. La tua password rimane crittografata solo su questo dispositivo.';

  @override
  String get saveAccountNoThanks => 'No grazie.';

  @override
  String get verifiedCelebrationLine => 'Il tuo account è verificato.';

  @override
  String verifiedCelebrationAs(String role) {
    return 'Il tuo account è ora verificato come $role.';
  }

  @override
  String get verifiedCelebrationBodyGeneric =>
      'Il tuo account è ora verificato.';

  @override
  String get verifiedCelebrationGreat => 'Grande.';

  @override
  String get activatedCelebrationLine => 'Il tuo account è attivo.';

  @override
  String get activatedCelebrationBody =>
      'La tua email è confermata. Benvenuti a Delwaqty!';

  @override
  String get activatedCelebrationContinue => 'Continua';

  @override
  String get biometricNeedsPassword =>
      'Fingerprint login ha bisogno di una password. Il tuo account firmato con Google o Facebook e non ha ancora: utilizzare la password dimenticata sulla schermata di login per impostare uno, quindi tornare indietro.';

  @override
  String get biometricNeedsIdentifier =>
      'Aggiungi un nome utente o un numero di telefono al tuo profilo prima, quindi attiva il login impronte digitali.';

  @override
  String get adminHeroGmv => 'Vendite totali (GMV)';

  @override
  String get adminHeroAccrued => 'Accluso (non guadagnato)';

  @override
  String get adminAllActions => 'Tutti gli atti';

  @override
  String get adminHeroDelivered => 'ordini consegnati';

  @override
  String get adminHeroAllTime => 'Tutto il tempo';

  @override
  String get opProofVisible =>
      'Il commerciante vedrà l\'immagine di prova che si attacca.';

  @override
  String get opOwnerOnly =>
      'Solo il proprietario del commerciante può gestire i pagamenti.';

  @override
  String get adminNotifUnreadTab => 'Non c\'è da leggere';

  @override
  String adminNotifUnreadCount(int count) {
    return '$count non c\'è nessuno';
  }

  @override
  String get adminNotifAllRead => 'Tutti catturati';

  @override
  String get adminNavFinance => 'Finanza';

  @override
  String get adminNavMembers => 'Membri';

  @override
  String get adminNavMore => 'Altro';

  @override
  String get savedAccountsTitle => 'Account salvati';

  @override
  String get savedAccountNeedsPassword => 'Accedi con la tua password';

  @override
  String get saveAccountOffNotice =>
      'Il salvataggio delle impronte e\' spento su questo telefono. Accendilo dall\'interruttore sul modulo di accesso.';

  @override
  String get chooseSavedAccount => 'Scegli un account';

  @override
  String get saveAccountPromptMessageV2 =>
      'Il tuo login viene mantenuto criptato su questo telefono e aperto con le tue impronte digitali. Quando si accede, questo account rimane firmato su questo telefono fino a quando non lo si rimuove.';

  @override
  String get saveAccountSwitchLabel =>
      'Salvare questo account (Fingerprint sign-in)';

  @override
  String get savedAccountStaysSignedIn =>
      'Questo account rimane connesso su questo telefono. Rimuovilo dagli account salvati per disconnetterlo.';

  @override
  String get accountRemovedPendingRevoke =>
      'Rimossa da questo telefono. Sarà firmato sul server quando si è di nuovo in linea.';

  @override
  String get fingerprintSavedAccountsOff =>
      'Gli account salvati hanno bisogno di un\'impronta digitale su questo telefono.';

  @override
  String get setPasswordPromptTitle => 'Impostare una password';

  @override
  String get setPasswordPromptMessage =>
      'Hai firmato con Google. Aggiungi una password in modo da poter accedere anche con il tuo nome utente o numero di telefono.';

  @override
  String get setPasswordLater => 'Più tardi.';

  @override
  String get setPasswordNow => 'Impostare la password';

  @override
  String get signOutAllDevices => 'Iscriviti a tutti i dispositivi';

  @override
  String get signOutAllDevicesConfirm =>
      'Questo segna il tuo account ovunque, incluso questo telefono. Continuare?';

  @override
  String get passwordSetOthersSignedOut =>
      'Impostazione password. Altri dispositivi sono stati firmati.';

  @override
  String get welcomeBackLabel => 'Bentornato,';

  @override
  String get signInWithFingerprint => 'Accedi con l\'impronta digitale';

  @override
  String get usePasswordInstead => 'Utilizzare la password invece';

  @override
  String get switchAccount => 'Interruttore di account';

  @override
  String get addAnotherAccount => 'Aggiungi un altro account';

  @override
  String get removeFromThisPhone => 'Rimuovi questo account da questo telefono';

  @override
  String get turnOnFingerprintTitle =>
      'Accendere il login delle impronte digitali?';

  @override
  String get turnOnFingerprintYes => 'Sì, accendete.';

  @override
  String get turnOnFingerprintNotNow => 'Non ora.';

  @override
  String removeSessionConfirm(String name) {
    return 'Rimuovi $name da questo telefono? Sarà firmato su questo telefono e su tutti gli altri dispositivi, e il login di impronte digitali per esso sarà spento.';
  }

  @override
  String get accountRemovedNotRevoked =>
      'Rimuoveto da questo telefono, ma non potrebbe essere firmato sul server. Per terminare le sessioni su altri dispositivi, eseguire l\'accesso e utilizzare Segnala fuori da tutti i dispositivi.';

  @override
  String get fingerprintLoginToggleTitle => 'Accesso con impronta';

  @override
  String get fingerprintLoginToggleSubtitle =>
      'Accedi a questo account su questo telefono con le tue impronte digitali.';

  @override
  String get fingerprintLoginTurnedOff =>
      'Fingerprint login è spento. Questo telefono rimane firmato fino a quando non si accede.';

  @override
  String get adminFinanceTools => 'Strumenti finanziari';

  @override
  String get financeMerchantCommission => 'Commissione venditorile';

  @override
  String get commissionSpecificAccount => 'Account specifico';

  @override
  String get markDelivering => 'Consegno di marca';

  @override
  String adminOrdersToday(int count) {
    return 'Ordini oggi: $count';
  }

  @override
  String get adminOrderStatusUpdated => 'Stato dell\'ordine aggiornato';

  @override
  String get adminOrderMsgUnauthenticated => 'Per favore, firma di nuovo.';

  @override
  String get adminOrderMsgNotFound => 'Ordine non trovato.';

  @override
  String get adminOrderMsgForbidden =>
      'Non hai il permesso di cambiare questo ordine.';

  @override
  String get adminOrderMsgInvalidStatus => 'Questo stato non è valido.';

  @override
  String get adminOrderMsgTerminal => 'Questo ordine è già chiuso.';

  @override
  String get adminOrderMsgCompletionFlow =>
      'La consegna è completata dal commerciante o dal conducente, non da qui.';

  @override
  String get adminOrderMsgInvalidTransition =>
      'Questo ordine non può ancora passare a questo stato.';

  @override
  String get adminOrderMsgDriverRequired => 'Assegna prima un autista.';

  @override
  String get adminOrderMsgAssignedFlow =>
      'Questo ordine è gestito attraverso la sua consegna collegata.';

  @override
  String get adminDeliveryCancelTitle => 'Annulla consegna';

  @override
  String get adminOrderMsgReasonRequired => 'Inserire una ragione prima.';

  @override
  String get adminDeliveryMsgLinkedToOrder =>
      'Questa consegna appartiene ad un ordine. Cambialo dall\'ordine.';

  @override
  String get adminDeliveryMsgNotDelivery => 'Questa non e\' una consegna.';

  @override
  String get adminDeliveryMsgProofRequired =>
      'La consegna ha bisogno di una foto di prova o di denaro raccolto prima.';

  @override
  String get adminDeliveryMsgPaymentSettled =>
      'Questa consegna è già pagata. Cancellarlo dall\'ordine in modo che sia rimborsato.';

  @override
  String get adminDeliveryMsgInCustody =>
      'Le merci sono con l\'autista. E\' un incidente, non un\'annullamento.';

  @override
  String get adminOrderMsgNotCancellable =>
      'Questo ordine non può più essere annullato.';

  @override
  String get adminOrderMsgOutForDelivery =>
      'L\'ordine è fuori per la consegna e non può essere cancellato.';

  @override
  String get adminOrderCancelConfirmTitle => 'Annullare l\'ordine?';

  @override
  String get adminOrderCancelConfirmBody =>
      'Se il cliente ha già pagato, l\'importo viene restituito al portafoglio. Stock e\' rilasciato. Questo non può essere annullato.';

  @override
  String get adminOrderKeepOrder => 'Mantenere ordine';

  @override
  String adminActiveOrdersBadge(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ordini attivi',
      one: '$count ordine attivo',
      zero: 'Nessun ordine attivo',
    );
    return '$_temp0';
  }

  @override
  String adminPendingMerchantsBadge(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count venditori in revisione',
      one: '$count venditore in revisione',
      zero: 'Nessun venditore in revisione',
    );
    return '$_temp0';
  }

  @override
  String get homeSearchPill => 'Ricerca';

  @override
  String get homeSearchHint => 'Cerca cibo, mercati...';

  @override
  String get homeSearchRecentTitle => 'Recentemente ricercato';

  @override
  String get homeSearchRecentClear => 'Cancellazione';

  @override
  String get homeSearchSuggestTitle => 'Suggerimenti';

  @override
  String get homeSearchSectionCategories => 'Categorie';

  @override
  String get homeSearchSectionMerchants => 'Negozi e servizi';

  @override
  String get homeSearchRemoveRecent => 'Rimuovi dalla storia';

  @override
  String get homeLocationCollapse => 'Nascondi la posizione';

  @override
  String get homeLocationShow => 'Mostra la mia posizione';

  @override
  String get homeSuggestRestaurants => 'Ristoranti vicino a te';

  @override
  String get homeSuggestSupermarkets => 'Supermercati';

  @override
  String get homeSuggestFruitVeg => 'Frutta e verdura';

  @override
  String homeAreYouIn(String village) {
    return 'Sei qui. $village?';
  }

  @override
  String get homeAreaSaved => 'La tua area è salvata';

  @override
  String get homeChange => 'Cambiamento';

  @override
  String get homeChooseAnotherArea => 'Scegli un\'altra area';

  @override
  String get homeDismiss => 'Chiudi';

  @override
  String get homeCloseSearch => 'Chiudi la ricerca';

  @override
  String get homeYourLocation => 'La tua posizione';

  @override
  String get homeSearchSeeAll => 'Vedi tutti i risultati';

  @override
  String get orderChatWithStore => 'Chatta con il negozio';

  @override
  String get orderChatWithDriver => 'Parlare con il driver';

  @override
  String get orderChatClosedMerchant =>
      'Il negozio ha chiuso questa chat. Puoi ancora leggerlo.';

  @override
  String get orderChatClosedDriver =>
      'L\'autista ha chiuso questa chiacchierata. Puoi ancora leggerlo.';

  @override
  String get orderChatClosedAdmin =>
      'Supporto chiuso questa chat. Puoi ancora leggerlo.';

  @override
  String get orderChatClosedRated =>
      'Chat chiusa: l\'ordine è stato consegnato e valutato.';

  @override
  String get orderChatClosedAuto =>
      'Chatta chiusa automaticamente dopo un giorno.';

  @override
  String get orderChatClosedCancelled =>
      'Chatta chiusa perché l\'ordine è stato annullato.';

  @override
  String get orderChatRate => 'Vota questa chat';

  @override
  String get orderChatRatedThanks => 'Grazie per la tua valutazione.';

  @override
  String get orderChatComplain => 'Segnala un problema';

  @override
  String get orderChatComplainSent =>
      'Il tuo rapporto e\' stato inviato alla squadra.';

  @override
  String get orderChatCategoryConduct =>
      'Comportamento inappropriato nella chat';

  @override
  String get orderChatCategoryNotAsExpected => 'Ordine non come previsto';

  @override
  String get orderChatErrNotActive =>
      'La chat si apre una volta che il negozio conferma il vostro ordine.';

  @override
  String get orderChatErrClosed => 'Questa chat è chiusa.';

  @override
  String get orderChatErrForbidden =>
      'Non è consentito utilizzare questa chat.';

  @override
  String get orderChatErrNoDriver =>
      'Nessun driver è ancora assegnato a questo ordine.';

  @override
  String get orderChatErrAlreadyClosed => 'Questa chat è già chiusa.';

  @override
  String get orderChatErrAlreadyComplained =>
      'Hai gia\' segnalato questa chiacchierata.';

  @override
  String get orderChatErrInvalidCategory =>
      'Si prega di scegliere un tipo di rapporto valido.';

  @override
  String get orderChatErrInvalidRating =>
      'Si prega di scegliere da 1 a 5 stelle.';

  @override
  String get orderChatErrNotRateable =>
      'È possibile votare la chat dopo la consegna dell\'ordine.';

  @override
  String get orderChatCloseConfirm =>
      'Chiudi questa chiacchierata? Nessun nuovo messaggio può essere inviato, ma tutti possono ancora leggerlo.';

  @override
  String get checkoutPinHint =>
      'Il perno di consegna rimane al punto della mappa. Utilizzare il pulsante mappa per spostarlo.';

  @override
  String get quickRateTitle => 'Com\'e\' stato il tuo ultimo ordine?';

  @override
  String get quickRateLater => 'Non ora.';

  @override
  String quickRateStarLabel(int n) {
    return '$n di 5 stelle';
  }

  @override
  String get orderChatClose => 'Chiudi la chat';

  @override
  String get orderChatWithCustomer => 'Chatta con il cliente';

  @override
  String get earningsToday => 'Oggi';

  @override
  String get dailyTargetSet => 'Impostare un obiettivo';

  @override
  String get dailyTargetEditButton => 'Modifica del target';

  @override
  String get dailyTargetEdit => 'Obiettivo giornaliero';

  @override
  String get dailyTargetReached => 'Obiettivo raggiunto. Ottimo lavoro!';

  @override
  String dailyTargetProgress(String earned, String target) {
    return '$earned di $target';
  }

  @override
  String get problemRadarTitle => 'Problema radar';

  @override
  String get problemRadarOwnerOnly =>
      'Questa schermata è solo per il proprietario.';

  @override
  String get problemRadarAllClear => 'Tutto chiaro';

  @override
  String get problemRadarOverallGreen => 'Sembra tutto a posto.';

  @override
  String get problemRadarOverallAmber => 'Necessità di attenzione';

  @override
  String get problemRadarOverallRed => 'Qualcosa è rotto';

  @override
  String get problemRadarLevelGreen => 'Va bene.';

  @override
  String get problemRadarLevelAmber => 'Guarda';

  @override
  String get problemRadarLevelRed => 'Problematiche';

  @override
  String get problemRadarWindow15 => '15 min.';

  @override
  String get problemRadarWindow60 => '1 ora';

  @override
  String get problemRadarWindow1440 => '24 ore su 24';

  @override
  String get problemRadarFilterAll => 'Tutti';

  @override
  String get problemRadarClassCode => 'Codice';

  @override
  String get problemRadarClassOps => 'Operazioni';

  @override
  String get problemRadarClassUx => 'Design';

  @override
  String problemRadarWhere(String where) {
    return 'Dove: $where';
  }

  @override
  String get problemRadarSuggested => 'Azione suggerita';

  @override
  String problemRadarTrend(String delta) {
    return '$delta rispetto al periodo precedente';
  }

  @override
  String get problemRadarDetailsTitle => 'Dettagli';

  @override
  String problemRadarAgeMinutes(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n minuti',
      one: '$n minuto',
    );
    return '$_temp0';
  }

  @override
  String problemRadarAgeHours(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n ore',
      one: '$n ora',
    );
    return '$_temp0';
  }

  @override
  String problemRadarAgeDays(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n giorni',
      one: '$n giorno',
    );
    return '$_temp0';
  }

  @override
  String get problemRadarStatusPending => 'In attesa';

  @override
  String get problemRadarStatusConfirmed => 'Confermato';

  @override
  String get problemRadarStatusPreparing => 'Preparazione';

  @override
  String get problemRadarStatusReady => 'Pronti';

  @override
  String get problemRadarStatusDelivering => 'Sulla strada';

  @override
  String get problemRadarStatusDelivered => 'Consegnato';

  @override
  String get problemRadarStatusFailed => 'Non riuscito';

  @override
  String get problemRadarStatusSent => 'Inviato';

  @override
  String get problemRadarStatusLocked => 'Bloccato';

  @override
  String get problemRadarStatusExpired => 'Scadenza';

  @override
  String get problemRadarStatusWithinAllowance => 'Indennità';

  @override
  String get problemRadarStatusOverAllowance => 'Indennità';

  @override
  String get problemRadarWhereMerchantConfirm =>
      'Ordini: in attesa che il mercante confermi';

  @override
  String get problemRadarWhereDispatch => 'Dispatch: trovare un driver';

  @override
  String get problemRadarWhereRedispatch => 'Centrale: invio di nuovo';

  @override
  String get problemRadarWherePreparing => 'Ordini: preparazione';

  @override
  String get problemRadarWhereInTransit => 'Consegna: sulla strada';

  @override
  String get problemRadarWhereCashCollection =>
      'Consegna: raccolta di contanti';

  @override
  String get problemRadarWhereTopupReview => 'Portafoglio: recensione top-up';

  @override
  String get problemRadarWhereDriverDelay => 'Consegna: ritardo del conducente';

  @override
  String get problemRadarWherePush => 'Notifiche: push';

  @override
  String get problemRadarWherePayment => 'Checkout: pagamento';

  @override
  String get problemRadarWhereVerifyOtp => 'Accesso: controllo del codice';

  @override
  String get problemRadarWhereOtpSent => 'Accesso: codice inviato';

  @override
  String get problemRadarNoRows =>
      'Non c\'e\' niente da mostrare per questo segnale.';

  @override
  String problemRadarRef(String ref) {
    return '#$ref';
  }

  @override
  String get problemRadarRules => 'Regole e soglie';

  @override
  String get problemRadarThresholdAmber => 'Ambra da';

  @override
  String get problemRadarThresholdRed => 'Rosso da';

  @override
  String get problemRadarRuleEnabled => 'Mostra questo segnale';

  @override
  String get problemRadarClassLabel => 'Classe';

  @override
  String get problemRadarActionEn => 'Azione consigliata (Italiano)';

  @override
  String get problemRadarActionAr => 'Azione consigliata (arabo)';

  @override
  String get problemRadarSaved => 'Salvataggio';

  @override
  String get problemRadarInvalidThreshold =>
      'Il rosso deve essere almeno il valore ambra.';

  @override
  String get problemRadarSignalOrderPendingUnconfirmed =>
      'Ordini in attesa del mercante';

  @override
  String get problemRadarSignalOrderReadyNoDriver =>
      'Ordini pronti senza conducente';

  @override
  String get problemRadarSignalOrderDispatchFailed => 'Discussione guasto';

  @override
  String get problemRadarSignalOrderPrepLate => 'Preparazione tardiva';

  @override
  String get problemRadarSignalOrderDeliveryLate => 'Consegna tardiva';

  @override
  String get problemRadarSignalMerchantUnanswered => 'Venditori non risponde';

  @override
  String get problemRadarSignalCashNotCollected => 'Contanti non raccolti';

  @override
  String get problemRadarSignalTopupPendingLong =>
      'Top-up in attesa di recensione';

  @override
  String get problemRadarSignalDriverDelays =>
      'Rapporti di ritardo del conducente';

  @override
  String get problemRadarSignalPushFailed => 'Notifiche fallite';

  @override
  String get problemRadarSignalPaymentFailed => 'Pagamenti falliti';

  @override
  String get problemRadarSignalOtpLockouts => 'Telefoni bloccati da OTP';

  @override
  String get problemRadarSignalOtpExpiredUnverified =>
      'Codici scaduti non utilizzati';

  @override
  String get orderAgain => 'Ordine di nuovo';

  @override
  String get orderAgainClosed =>
      'Questo negozio è chiuso in questo momento. Riprova quando si apre.';

  @override
  String get orderAgainNoneAvailable =>
      'Quegli articoli non sono disponibili in questo momento.';

  @override
  String orderAgainSomeUnavailable(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count articoli sono stati esclusi: non sono disponibili o richiedono scelte nelle loro pagine.',
      one:
          '$count articolo è stato escluso: non è disponibile o richiede scelte nella sua pagina.',
    );
    return '$_temp0';
  }

  @override
  String get directTitle => 'Trasferimento diretto';

  @override
  String get directMethods => 'Metodi di pagamento del cliente';

  @override
  String get directEnable => 'Accettare trasferimenti diretti';

  @override
  String get directExplain =>
      'I clienti pagano direttamente il tuo negozio. L\'utente deve alla piattaforma la quota di consegna completa, stabilita mensilmente dopo la conferma del proprietario. Questi non sono dettagli di equilibrio top-up.';

  @override
  String get directAdd => 'Aggiungere il metodo di pagamento';

  @override
  String get directPayee => 'Numero di ricezione o indirizzo InstaPay';

  @override
  String get directLabel => 'Etichetta (opzionale)';

  @override
  String get directWallet => 'Portafoglio mobile';

  @override
  String get directInsta => 'InstaPay';

  @override
  String get directEmpty => 'Nessun metodo di pagamento';

  @override
  String get directEmptyHelp =>
      'Aggiungere fino a 3 metodi, quindi attivare i trasferimenti diretti quando la piattaforma li rende disponibili.';

  @override
  String get directError =>
      'Questa azione non potrebbe essere completata. Rifiutatevi e riprovate.';

  @override
  String get directNotLive =>
      'I trasferimenti diretti non sono ancora disponibili. I vostri metodi di pagamento sono salvati.';

  @override
  String get directNeedMethod => 'Aggiungere prima un metodo di pagamento.';

  @override
  String get directInvalid =>
      'Controlla i dettagli. Utilizzare 3–80 lettere latine, numeri, spazi o @ . _ + - per l\'indirizzo di ricezione.';

  @override
  String get directLimit => 'È possibile salvare fino a 3 metodi di pagamento.';

  @override
  String get directRate => 'Troppi cambiamenti. Riprova più tardi.';

  @override
  String get directDuplicate => 'Questo metodo di pagamento è già salvato.';

  @override
  String get directSaved => 'Salvataggio';

  @override
  String get directRemove => 'Rimuovere il metodo di pagamento?';

  @override
  String get directRemoveHelp =>
      'Gli ordini esistenti mantengono i loro dati di ricezione originali.';

  @override
  String get directDues => 'Spese di consegna dovute';

  @override
  String get directDuesHelp =>
      'Spese di consegna complete per gli ordini di trasferimento diretto completati. Segnare un pagamento non si risolve fino a quando il proprietario conferma. Ultimi 200 voci.';

  @override
  String get directDuesEmpty => 'Nessuna spesa di consegna dovuta finora';

  @override
  String get directDueOpen => 'Pagamento dovuto';

  @override
  String get directDueMarked => 'Attendere la conferma del proprietario';

  @override
  String get directDueSettled => 'Liquidato';

  @override
  String get directDueWaived => 'Condonato';

  @override
  String get directDisputed => 'Recensione del proprietario';

  @override
  String get directDueDate => 'Data di scadenza';

  @override
  String get directMarkDue => 'Ho pagato la piattaforma';

  @override
  String get directMarkDueConfirm =>
      'Confermare solo dopo aver pagato la piattaforma. Il proprietario verificherà il trasferimento.';

  @override
  String get directAwaitQuote => 'In attesa di una tassa di consegna';

  @override
  String get directAwaitDriver => 'Attendere che il conducente accetti';

  @override
  String get directAcceptTotal => 'Accettare la quota di consegna e il totale';

  @override
  String get directPay => 'Trasferimento al negozio';

  @override
  String get directMarkPaid => 'Ho trasferito l\'intero importo';

  @override
  String get directMarkPaidHelp =>
      'Solo confermare dopo che il trasferimento ha successo nella tua app di pagamento. Questo non fa un trasferimento per voi.';

  @override
  String get directPaidMarked =>
      'Trasferimento segnalato. In attesa che il negozio confermi la ricevuta.';

  @override
  String get directConfirmed => 'Il negozio ha confermato la ricevuta';

  @override
  String get directClosed => 'Chiuso senza pagamento confermato';

  @override
  String get directCancelledPaid =>
      'Ordine annullato. Se hai trasferito qualsiasi importo, contatta il negozio per un rimborso diretto.';

  @override
  String get directFee => 'Tassa di consegna';

  @override
  String get directPropose => 'Spese di consegna';

  @override
  String get directReceived => 'Ho ricevuto l\'intero importo';

  @override
  String get directNotReceived => 'Pagamento non ricevuto';

  @override
  String get directNotReceivedHelp =>
      'Questo apre una disputa per il proprietario. Non si applica una penalità.';

  @override
  String get directQuoteExpiry => 'L\'offerta scade';

  @override
  String get directConfirmDeadline => 'Termine di conferma della ricezione';

  @override
  String get directExpired =>
      'L\'offerta è scaduta o modificata. Rifiutare prima di continuare.';

  @override
  String get directDecline => 'Offerta Decline';

  @override
  String get directAcceptFee => 'Accettare la tassa di consegna';

  @override
  String get directInactive =>
      'Nessun flusso di trasferimento diretto per questo ordine';

  @override
  String get directUnknown =>
      'Stato di pagamento non disponibile. Rifiutare prima di agire.';

  @override
  String get directNoOffers =>
      'Nessun ordine di trasferimento diretto in attesa';

  @override
  String get directDriverQueue => 'Spese di consegna del negozio';

  @override
  String get directReceivedHelp =>
      'Confermare solo dopo che il trasferimento completo appare nel proprio account. Un rapporto cliente non è la prova di ricevuta.';

  @override
  String get directAcceptHelp =>
      'Questo blocca la quota di consegna visualizzata e totale. Trasferirsi solo dopo aver accettato.';

  @override
  String get directDriverHelp =>
      'Accettare corregge questa tassa di consegna. Il commerciante deve alla piattaforma la tassa di consegna completa su ordini di trasferimento diretto.';

  @override
  String get directFeeInvalid =>
      'Inserire un importo non negativo con fino a 2 decimali. Il server controlla i limiti del proprietario.';

  @override
  String get directWaiting => 'Attendere il prossimo passo';

  @override
  String get directCancelled =>
      'Trasferimento diretto chiuso perché l\'ordine è stato annullato.';

  @override
  String get directFeeBounds =>
      'La tassa di consegna è al di fuori dei limiti del proprietario. Chiedi supporto per la gamma consentita.';

  @override
  String get directNoDriver =>
      'Un autista deve essere assegnato prima di proporre una tassa.';

  @override
  String get directLimitsMissing =>
      'Il proprietario non ha ancora stabilito i limiti delle spese di consegna.';

  @override
  String directExpiresIn(String time) {
    return 'Scade tra $time min';
  }

  @override
  String directDeadlineIn(String time) {
    return 'Confermare la ricezione $time h';
  }

  @override
  String get directTimeExpired => 'Scomparso. Refresh per l\'ultimo stato.';

  @override
  String get directDriverOffer => 'Il negozio offre questa tassa di consegna';

  @override
  String get directDuesShort => 'Spese dovute';

  @override
  String get directCustomerExplain =>
      'Si paga il negozio direttamente dopo aver accettato la tassa di consegna e totale. Nessun denaro viene trasferito automaticamente.';

  @override
  String get directOffersShort => 'Offerte di consegna';

  @override
  String get podTitle => 'Prova di consegna';

  @override
  String get podNoCode => 'Non è possibile utilizzare il codice di consegna?';

  @override
  String get podPhoto => 'Fai una foto di consegna';

  @override
  String get podPhotoHint =>
      'Fotografare il pacco al punto di consegna. Evitare volti, ID e documenti privati.';

  @override
  String get podReason => 'Perche\' non e\' stato usato un codice?';

  @override
  String get podAbsent => 'Cliente assente';

  @override
  String get podCodeFailed => 'Codice non funzionante';

  @override
  String get podOther => 'Altri motivi';

  @override
  String get podReasonText => 'Breve spiegazione';

  @override
  String get podFlag =>
      'Questo completamento sarà contrassegnato per la revisione. La raccolta di contanti rimane un passo separato.';

  @override
  String get podSubmit => 'Completo di foto';

  @override
  String get podRetryPhoto => 'Recuperare foto';

  @override
  String get podReady => 'Foto pronta';

  @override
  String get podError =>
      'Non poteva salvare la prova di consegna. La vostra consegna non è stata confermata. Riprova.';

  @override
  String get podInvalidPhoto =>
      'Utilizzare un\'immagine JPEG, PNG o WebP sotto 10 MB.';

  @override
  String get podReasonRequired => 'Scegli un motivo o scrivi 3–300 caratteri.';

  @override
  String get podCode => 'Completato con codice verificato';

  @override
  String get podFallback =>
      'Completamento foto senza codice. Ho bisogno di una recensione.';

  @override
  String get podUnknown => 'Nessuna prova verificata registrata';

  @override
  String get podViewPhoto => 'Visualizza foto di consegna';

  @override
  String get podReadError => 'La prova di consegna non è disponibile. Retry.';

  @override
  String get podPhotoError =>
      'Non poteva caricare la foto. Chiudi e aprilo di nuovo.';

  @override
  String get podCustomerDone => 'Consegnato con una foto di conferma';

  @override
  String get podCameraDenied =>
      'Consentire l\'accesso della fotocamera nelle impostazioni del dispositivo, quindi riprovare.';

  @override
  String get podWrongState =>
      'Questa consegna non è più in corso. Torna indietro e rinfrescati.';

  @override
  String get podNotAssigned =>
      'Questa consegna non ti viene assegnata. Torna indietro e rinfrescati.';

  @override
  String get podDisabledHint =>
      'Prendere una foto e scegliere un motivo per abilitare il completamento.';

  @override
  String get adminOwnerOnly =>
      'Solo il proprietario dell\'account può farlo per ora.';

  @override
  String get walletTitle => 'Commissione';

  @override
  String get walletOwed => 'Dovete la piattaforma';

  @override
  String get walletAvailable => 'Disponibile';

  @override
  String get walletAvailableUnknown => 'Non ancora disponibile';

  @override
  String get walletDues => 'Tu devi';

  @override
  String walletDuesLine(String amount) {
    return 'Tu devi $amount';
  }

  @override
  String get walletDuesUnknown => 'Non è ancora finita';

  @override
  String get walletCompensations => 'Compensazioni';

  @override
  String get walletPrepaidCredit => 'Credito prepagato';

  @override
  String get walletCredit => 'Il tuo credito';

  @override
  String get walletSettled => 'L’account è chiaro';

  @override
  String get walletStateGrace =>
      'Paga entro il periodo di grazia per continuare a prendere ordini.';

  @override
  String get walletStateWarning =>
      'Il tuo negozio si chiuderà presto a meno che non ti alzi.';

  @override
  String get walletStateLocked =>
      'Il tuo negozio e\' chiuso a nuovi ordini finche\' non ti alzi. Gli ordini già in corso finiranno ancora.';

  @override
  String walletGraceEnds(String date) {
    return 'Paga prima $date';
  }

  @override
  String walletDebtCap(String amount) {
    return 'Chiude automaticamente a $amount deve';
  }

  @override
  String get walletTopupAction => 'Ho mandato un top-up';

  @override
  String get walletTopupHelp =>
      'Invia l\'importo alla piattaforma, quindi dicci l\'importo e il tuo riferimento di trasferimento. La piattaforma lo controlla e accredita il tuo account.';

  @override
  String get walletTopupHelpNoDestination =>
      'Hai gia\' mandato un top-up? Dicci l\'importo e il tuo riferimento di trasferimento qui. La piattaforma lo controlla e accredita il tuo account. Invia nuovi top-up solo dopo la presentazione dei dettagli di pagamento.';

  @override
  String get walletTopupAmount => 'Importo';

  @override
  String get walletTopupRef => 'Riferimento del trasferimento';

  @override
  String get walletTopupSent =>
      'Richiesta top-up inviata. Sarà accreditato dopo la revisione.';

  @override
  String get walletTopupPending => 'Attendere la recensione';

  @override
  String get walletTopupApproved => 'Credito';

  @override
  String get walletTopupRejected => 'Rifiutato';

  @override
  String get commissionTopupsTitle => 'Top-up della Commissione';

  @override
  String get commissionTopupsEmpty => 'Nessuna commissione top-up qui';

  @override
  String get commissionTopupApproveTitle => 'Approvo top-up';

  @override
  String get commissionTopupRejectTitle => 'Rifiutare il top-up';

  @override
  String commissionTopupRequestedLine(Object amount, Object symbol) {
    return 'Richiesta: $amount $symbol';
  }

  @override
  String get commissionTopupCreditedAmount => 'Importo accreditato';

  @override
  String get commissionTopupReason => 'Motivazione';

  @override
  String get commissionTopupReasonHint =>
      'Obbligatorio quando si accredita meno o rifiuta';

  @override
  String get commissionTopupReasonRequired =>
      'Aggiungi un motivo quando si accredita meno o si rifiuta';

  @override
  String commissionTopupReasonLine(Object reason) {
    return 'Nota: $reason';
  }

  @override
  String get commissionTopupReplyAttach =>
      'Attaccare uno screenshot di risposta (opzionale)';

  @override
  String get commissionTopupReplyChange => 'Cambia lo screenshot di risposta';

  @override
  String commissionTopupCreditedOf(
    Object credited,
    Object requested,
    Object symbol,
  ) {
    return 'Credito $credited di $requested $symbol';
  }

  @override
  String commissionTopupPriorClaims(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Lo stesso riferimento è stato usato in $count richieste precedenti già esaminate',
      one:
          'Lo stesso riferimento è stato usato in $count richiesta precedente già esaminata',
    );
    return '$_temp0';
  }

  @override
  String get commissionTopupProofView => 'Visualizza la prova';

  @override
  String get commissionTopupProofTitle => 'Prova';

  @override
  String get commissionTopupCreditScale => 'Utilizzare al massimo 2 decimali.';

  @override
  String get commissionTopupCreditTooHigh =>
      'Il credito non può essere più dell\'importo richiesto.';

  @override
  String get commissionTopupErrInvalidAmount =>
      'Quella cifra non e\' valida. Controllalo e riprova.';

  @override
  String get commissionTopupErrReasonRequired =>
      'Aggiungete prima una ragione.';

  @override
  String get commissionTopupErrInvalidProof =>
      'Lo screenshot della risposta non poteva essere verificato. Attacca di nuovo.';

  @override
  String get commissionTopupErrForbidden =>
      'Non è possibile rivedere questa richiesta.';

  @override
  String get commissionTopupReplyView => 'Visualizza risposta';

  @override
  String get commissionTopupSaved => 'Recensione salvata';

  @override
  String get commissionTopupConfirmTitle => 'Confermare la recensione';

  @override
  String commissionTopupConfirmShop(Object name) {
    return 'Negozio: $name';
  }

  @override
  String commissionTopupConfirmRef(Object reference) {
    return 'Riferimento: $reference';
  }

  @override
  String commissionTopupConfirmRequested(Object requested, Object symbol) {
    return 'Richiesta: $requested $symbol';
  }

  @override
  String commissionTopupConfirmCredit(Object credited, Object symbol) {
    return 'Credito al negozio: $credited $symbol';
  }

  @override
  String commissionTopupConfirmCreditLower(Object credited, Object symbol) {
    return 'Credito al negozio: $credited $symbol (meno di quanto richiesto)';
  }

  @override
  String get commissionTopupConfirmRejectNote => 'Questo top-up sarà respinto';

  @override
  String get commissionTopupProofFailed =>
      'Non ho potuto aprire la prova. Riprova.';

  @override
  String commissionTopupFailed(Object code) {
    return 'Recensione fallita ($code)';
  }

  @override
  String get walletTopupsTitle => 'Richieste top-up';

  @override
  String walletTopupCreditedOf(Object credited, Object requested) {
    return 'Credito $credited della richiesta $requested';
  }

  @override
  String walletTopupReason(Object reason) {
    return 'Nota: $reason';
  }

  @override
  String get walletTopupViewReply => 'Visualizza la risposta';

  @override
  String get walletTopupReplyUnavailable =>
      'Non è possibile aprire la risposta';

  @override
  String get walletLedgerTitle => 'Storia dell\'account';

  @override
  String get walletLedgerEmpty => 'Nessuna registrazione';

  @override
  String get walletKindTopup => 'Ricarica';

  @override
  String get walletKindCommission => 'Commissione dell\'ordine';

  @override
  String get walletKindDelivery => 'Commissioni di consegna';

  @override
  String get walletKindReversal => 'Commissione restituita';

  @override
  String get walletKindAdjust => 'Regolazione';

  @override
  String get walletLocked =>
      'Il tuo negozio e\' chiuso perche\' l’account della commissione e\' in ritardo.';

  @override
  String get walletDebt =>
      'Cancella il tuo account della commissione prima di cambiarlo.';

  @override
  String get handoffConfirm => 'Ho consegnato la tassa di consegna';

  @override
  String get handoffConfirmDriver => 'Ho ricevuto la tassa di consegna';

  @override
  String get handoffConfirmBody =>
      'Confermare solo quando il denaro ha cambiato le mani.';

  @override
  String get handoffComplain => 'Segnala un problema';

  @override
  String get handoffReasonHint => 'Cos\'e\' successo?';

  @override
  String get handoffDone => 'Salvataggio';

  @override
  String get handoffComplaintSent => 'Rapporto inviato alla piattaforma.';

  @override
  String get handoffUnderReview =>
      'Rapporto inviato. La piattaforma lo sta recensendo.';

  @override
  String get handoffWaitingOther =>
      'Hai confermato. Aspettando che l\'altra faccia confermi.';

  @override
  String get handoffAwaitDriver =>
      'In attesa di voi: confermare una volta che il commerciante vi ha pagato la tassa di consegna.';

  @override
  String get handoffAwaitMerchant =>
      'In attesa di voi: confermare una volta pagato l\'autista la tassa di consegna.';

  @override
  String get handoffLoadFailed =>
      'Non è possibile caricare le conferme delle spese di consegna.';

  @override
  String get handoffErrNotFound =>
      'Questo record di spese di consegna non è stato trovato.';

  @override
  String get handoffErrState =>
      'Questo record di spese di consegna è già cambiato. Mostrando l\'ultimo stato.';

  @override
  String get handoffReasonShort => 'Almeno 3 caratteri.';

  @override
  String handoffShopLabel(String shop) {
    return 'Negozio: $shop';
  }

  @override
  String get handoffScopeUnknown =>
      'Le conferme delle spese di consegna sono aggiornate. Riprovare in un momento.';

  @override
  String get walletAmountInvalid =>
      'Inserire un importo superiore a zero, come 200 o 150.50.';

  @override
  String get walletErrPending =>
      'Hai già diverse richieste top-up in attesa. Attendi prima la recensione.';

  @override
  String get walletErrProof => 'La prova allegata non è valida.';

  @override
  String get walletErrNoMerchant =>
      'Nessun negozio trovato per questo account.';

  @override
  String get walletAccountInstapay => 'InstaPay';

  @override
  String get walletAccountVodafone => 'Vodafone Cash';

  @override
  String get walletAccountsUnavailable =>
      'Dettagli di pagamento non disponibili. Accosta a rinfrescare.';

  @override
  String get walletErrKeyStore =>
      'Non poteva salvare questa richiesta in modo sicuro su questo dispositivo, quindi nulla è stato inviato. Libera un po \'di deposito e riprovare.';

  @override
  String get walletPayeeCopy => 'Copia';

  @override
  String get walletPayeeCopied => 'Affrontato';

  @override
  String get walletGraceNeutral =>
      'Paga l\'importo che devi per mantenere aperto il tuo negozio.';

  @override
  String get merchantRemoved => 'Merchant rimosso';

  @override
  String get complaintDelete => 'Cancellare il reclamo';

  @override
  String get complaintDeleteConfirmTitle => 'Eliminare questo reclamo?';

  @override
  String get complaintDeleteConfirmBody =>
      'La denuncia e le sue notifiche saranno rimosse per sempre. Una chat o una sanzione collegata rimane, ma non è più legata ad esso.';

  @override
  String get complaintDeleted => 'Spiegazione cancellata';

  @override
  String get complaintDeleteFailed =>
      'Non è possibile eliminare il reclamo. Per favore riprovate.';

  @override
  String get complaintStatusSaved => 'Stato aggiornato';

  @override
  String get complaintNoteAdded => 'Nota aggiunta';

  @override
  String get complaintDeleteNoPermission =>
      'Non hai il permesso di cancellare questo reclamo.';

  @override
  String get complaintDecisionLabel => 'Decisione per il cliente';

  @override
  String get complaintDecisionHint =>
      'Il cliente vede questo testo. Le note interne di amministrazione rimangono private.';

  @override
  String get complaintResolutionNote => 'Risoluzione';

  @override
  String get complaintUnderReview => 'In rassegna';

  @override
  String get myRolesTitle => 'I tuoi account';

  @override
  String get myRolesExplain =>
      'È possibile utilizzare Delwaqty in più di un modo con lo stesso login. Per cambiare, aprire l\'altro Delwaqty app e accedi con lo stesso account.';

  @override
  String get myRolesSignInWith => 'Accedi con:';

  @override
  String get myRolesMainAccount => 'Questo è il tuo account principale';

  @override
  String myRolesOpenApp(String app) {
    return 'Aprire $app app';
  }

  @override
  String get myRolesAppCustomer => 'Delwaqty';

  @override
  String get myRolesAppDriver => 'Delwaqty Consegna';

  @override
  String get myRolesAppProvider => 'Venditore Delwaqty';

  @override
  String myRolesOpenAppStore(String app) {
    return 'Aprire $app app. La plancia del tuo negozio e\' li\'.';
  }

  @override
  String get permMemberView => 'Visualizza i membri';

  @override
  String get permMemberViewTimeline => 'Vedere la storia di un membro';

  @override
  String get permMemberViewComplaints => 'Vedere le lamentele di un membro';

  @override
  String get permMemberViewDocuments => 'Vedere i documenti di un membro';

  @override
  String get permMemberViewLocation => 'Vedere la posizione di un membro';

  @override
  String get permMemberViewChatHistory => 'Leggi le chat di un membro';

  @override
  String get permMemberWarn => 'Membri Warn';

  @override
  String get permMemberRestrict => 'Membri dello Stato';

  @override
  String get permMemberSuspend => 'Sospendere i membri';

  @override
  String get permMemberModerate => 'Richiesta del membro del cliente';

  @override
  String get permMemberBan => 'Membri del bando';

  @override
  String get permMemberDelete => 'Elimina i membri';

  @override
  String get permOrderView => 'Vedi gli ordini';

  @override
  String get permOrderManage => 'Gestione degli ordini';

  @override
  String get permOrderDispatch => 'Inviare ordini ai conducenti';

  @override
  String get permOrderCancel => 'Annullare gli ordini';

  @override
  String get permMerchantView => 'Vedi i commercianti';

  @override
  String get permMerchantEdit => 'Modificare i commercianti';

  @override
  String get permMerchantApprove => 'Approvi i commercianti';

  @override
  String get permMerchantSuspend => 'Suspend venditori';

  @override
  String get permPharmacyLicenseApprove => 'Approva licenze farmacia';

  @override
  String get permDriverView => 'Vedere i driver';

  @override
  String get permDriverApprove => 'Approfondire i driver';

  @override
  String get permDriverVerify => 'Verificare i driver';

  @override
  String get permDriverSuspend => 'Sospendere i driver';

  @override
  String get permOfferCreate => 'Creare offerte';

  @override
  String get permOfferReview => 'Offerte di lavoro';

  @override
  String get permOfferApprove => 'Offerte di Approve';

  @override
  String get permOfferPublish => 'Offerte editoriali';

  @override
  String get permFinancialView => 'Vedere le schermate di denaro';

  @override
  String get permFinancialSettlementApprove => 'Approva liquidazioni';

  @override
  String get permFinancialTopupApprove => 'Approvo top-up';

  @override
  String get permFinancialWalletManage => 'Gestione dei portafogli';

  @override
  String get permFinancialCollect => 'Raccogliere denaro';

  @override
  String get permPlatformRevenue => 'Vedere le entrate della piattaforma';

  @override
  String get permEscalationView => 'Vedi casi estensivi';

  @override
  String get permEscalationResolve => 'Risolvere i casi estensivi';

  @override
  String get permEmergencyView => 'Vedi le emergenze';

  @override
  String get permEmergencyAudio => 'Ascolta l\'audio di emergenza';

  @override
  String get permAdminCreate => 'Creare amministratori';

  @override
  String get permAdminAssign => 'Assegna gli amministratori';

  @override
  String get permAdminRoleAssign => 'Cambiare i ruoli di amministratore';

  @override
  String get permAdminRegionAssign => 'Set di aree di amministrazione';

  @override
  String get permAdminSupervisorAssign =>
      'Impostare i rapporti di un amministratore';

  @override
  String get permAdminSuspend => 'Sospendere gli amministratori';

  @override
  String get permAnalyticsView => 'Vedi le relazioni';

  @override
  String get permAuditLogView => 'Vedi il registro delle attività';

  @override
  String get permSettingsView => 'Visualizza le impostazioni';

  @override
  String get permSettingsEdit => 'Modifica delle impostazioni';

  @override
  String get permVerificationGrant => 'Dare il distintivo verificato';

  @override
  String get permGroupMembers => 'Membri';

  @override
  String get permGroupOrders => 'Ordini';

  @override
  String get permGroupMerchants => 'Venditori';

  @override
  String get permGroupDrivers => 'Corrieri';

  @override
  String get permGroupOffers => 'Offerte';

  @override
  String get permGroupFinance => 'Soldi';

  @override
  String get permGroupSupport => 'Sostegno ed emergenze';

  @override
  String get permGroupAdmins => 'Admin';

  @override
  String get permGroupPlatform => 'Rapporti e impostazioni';

  @override
  String permGroupCount(int granted, int total) {
    return '$granted di $total su';
  }

  @override
  String get permOwnerOnlyHint =>
      'Alcune autorizzazioni (money, ban, cancellazione, gestione di amministrazione e altri) possono essere modificate solo dal proprietario dell\'account.';

  @override
  String get permNeedAreaFirst =>
      'Scegli prima l\'area di questo amministratore, poi riprovare.';

  @override
  String get permNothingToRevoke =>
      'Non puoi rimuovere questo permesso. Il proprietario l\'ha impostata, o è fuori dalla tua zona.';

  @override
  String get permNotHeld => 'Puoi dare solo i permessi che hai te stesso.';

  @override
  String get permAreaOutOfScope => 'Quella zona e\' fuori dalla tua zona.';

  @override
  String get permNotYourAdmin => 'Questo amministratore non e\' sotto di te.';

  @override
  String permPartialFail(int count, String names) {
    return 'Il ruolo è stato salvato, ma $count i cambiamenti di autorizzazione non sono passati attraverso: $names.';
  }

  @override
  String permGroupCountLocked(int granted, int total, int locked) {
    return '$granted di $total su · $locked proprietario solo';
  }

  @override
  String get permStateOn => 'Attivo';

  @override
  String get permStateOff => 'Disattivo';

  @override
  String get permStateOwnerOnly => 'Solo proprietario';

  @override
  String get permLockedReason =>
      'Solo il proprietario dell\'account può cambiare questa autorizzazione.';

  @override
  String get permSearchEmpty =>
      'Nessuna autorizzazione corrisponde alla tua ricerca.';

  @override
  String get permConfirmTitle => 'Dare questo permesso?';

  @override
  String permConfirmBody(String name) {
    return '\"$name\" dà accesso ai soldi o alla gestione di altri amministratori. Sei sicuro?';
  }

  @override
  String get permConfirmYes => 'Sì, dammela.';

  @override
  String permGroupAllLocked(int locked) {
    return '$locked proprietario solo';
  }

  @override
  String get permDifferentScope =>
      'Questo permesso esiste già per questo amministratore in un\'area diversa. Toglila prima.';

  @override
  String get permStateOnOwnerOnly => 'Attivo · solo proprietario';

  @override
  String get idVerificationTitle => 'Verifica ID';

  @override
  String get idVerificationNone => 'Non presentato';

  @override
  String get idVerificationNoneSubtitle => 'Fai una foto del tuo ID e invialo';

  @override
  String get idVerificationPending => 'In rassegna';

  @override
  String get idVerificationPendingSubtitle =>
      'Stiamo rivedendo la vostra richiesta';

  @override
  String get idVerificationVerified => 'Verificato';

  @override
  String get idVerificationVerifiedSubtitle => 'Il tuo account è verificato';

  @override
  String get idVerificationRejected => 'Rifiutato';

  @override
  String idVerificationRejectedReason(String reason) {
    return 'Rifiutato: $reason';
  }

  @override
  String get idVerificationSheetIntro =>
      'Fai una foto del tuo ID nazionale e il tuo account viene verificato';

  @override
  String get idVerificationPickPhoto => 'Fotografie dell\'ID';

  @override
  String get idVerificationRetakePhoto => 'Recuperare la foto';

  @override
  String get idVerificationPrivacy =>
      'Solo il team di amministrazione può vedere la foto';

  @override
  String get idVerificationSubmit => 'Invia richiesta';

  @override
  String get idVerificationSuccessTitle => 'Richiesta ricevuta';

  @override
  String get idVerificationSuccessBody =>
      'Rivedremo la foto e torneremo presto';

  @override
  String get idVerificationAlreadyPending => 'Hai già una richiesta in esame';

  @override
  String get idVerificationAlreadyVerified => 'Il tuo account è già verificato';

  @override
  String get idVerificationSubmitFailed =>
      'La richiesta non e\' andata avanti. Prova di nuovo';

  @override
  String get idVerificationUnsupportedType =>
      'Questo tipo di file non è supportato. Scegli una foto';

  @override
  String get idVerificationTooLarge =>
      'Il file e\' troppo grande. Deve essere di 10 MB o meno';

  @override
  String get workRequestsTabApplications => 'Applicazioni';

  @override
  String get workRequestsTabIdVerifications => 'Verifica ID';

  @override
  String get idVerificationsEmpty => 'Nessuna richiesta di verifica qui';

  @override
  String get idVerificationRejectReasonHint =>
      'Scrivere il motivo di rifiuto qui';

  @override
  String get idVerificationReasonShownToCustomer =>
      'Il cliente vedrà questa ragione';

  @override
  String get driverNotOperational =>
      'Il tuo account non può effettuare consegne in questo momento. Supporto di contatto.';

  @override
  String get rolesMatrixTitle => 'Ruoli e autorizzazioni';

  @override
  String get rolesMatrixIntro =>
      'Il proprietario detiene ogni permesso. Altri amministratori detengono il set predefinito per il proprio livello all\'interno della propria regione e ramo, oltre a qualsiasi concessione del proprietario o del loro supervisore. I default differiscono per livello: un amministratore del villaggio ottiene ordini nel suo villaggio, un centro o governatorato admin il set operativo, quindi la colonna predefinita è quella per il tuo livello. Un proprietario negazione rimuove un permesso anche quando il default lo darebbe, e una sovvenzione non cancella una negazione. Il server applica tutto questo; questa pagina lo mostra solo.';

  @override
  String get rolesMatrixColPermission => 'Permesso';

  @override
  String get rolesMatrixColOwner => 'Proprietario';

  @override
  String get rolesMatrixColAdmin => 'Predefinito per il tuo livello';

  @override
  String get rolesMatrixColGrant => 'Chi può concederlo';

  @override
  String get rolesMatrixColYouHold => 'Aspetta.';

  @override
  String get rolesMatrixYouHoldYes => 'Sì.';

  @override
  String get rolesMatrixYouHoldNo => 'No.';

  @override
  String get rolesMatrixYouHoldFailed =>
      'Le tue autorizzazioni non potrebbero essere lette, quindi la colonna che mostra ciò che tieni è nascosta.';

  @override
  String get permissionReachMemberChanged =>
      'Il membro è cambiato mentre questo era aperto, quindi nulla è stato cambiato. Aprila di nuovo per il membro che intendevi.';

  @override
  String get permissionReachReplaceEverywhere =>
      'Questo permesso attualmente si applica ovunque. L\'aggiunta di una regione sostituisce che: l\'amministratore lo mantiene solo in quella regione, non ovunque.';

  @override
  String get permissionReachReplaceFailedRestored =>
      'La sovvenzione regionale è fallita, quindi la sovvenzione ovunque è stata rimessa. Non e\' cambiato niente.';

  @override
  String get permissionReachReplaceFailedLost =>
      'La sovvenzione regionale fallì e la sovvenzione ovunque non poteva essere restituita. Questo amministratore ha perso il permesso; darlo di nuovo.';

  @override
  String get permissionReachChanged =>
      'Queste sovvenzioni sono cambiate mentre stavate confermando, quindi niente è stato rimosso. Controllare la lista e confermare di nuovo.';

  @override
  String get rolesMatrixYes => 'Sì.';

  @override
  String get rolesMatrixIfGranted => 'Solo se concesso';

  @override
  String get rolesMatrixOwnerOnly => 'Solo proprietario';

  @override
  String get rolesMatrixOwnerOrSupervisor => 'Proprietario o responsabile';

  @override
  String get rolesMatrixLoadFailed =>
      'Non poteva caricare la tabella dei permessi. Riprova.';

  @override
  String get extraRolesTitle => 'ruoli extra app';

  @override
  String get extraRoleMerchant => 'Venditore';

  @override
  String get extraRoleDriver => 'Corriere';

  @override
  String get extraRoleDelivery => 'Corriere di consegna';

  @override
  String get extraRoleProvider => 'Merchant (servizi)';

  @override
  String get extraRoleRemoveTitle => 'Rimuovere questo ruolo?';

  @override
  String get extraRoleRemoveBody =>
      'Il membro non sarà più in grado di passare a questa applicazione.';

  @override
  String get extraRoleAdded => 'Role aggiunto';

  @override
  String get extraRoleRemoved => 'Role rimosso';

  @override
  String get extraRoleRemoveConfirm => 'Rimuovi';

  @override
  String get permAdminCreateNotGranted =>
      'È necessario che il proprietario ti dia il permesso di creare amministratori prima.';

  @override
  String get capEditorOpen => 'Ruoli e capacità';

  @override
  String get capEditorTitle => 'Ruoli e capacità';

  @override
  String get capEditorRolesTitle => 'Ruoli';

  @override
  String get capEditorCapsTitle => 'Capacità';

  @override
  String get capEditorDefaultNote =>
      'Le capacità che vengono con il ruolo di amministratore per impostazione predefinita vengono mostrate come on e non possono essere disattivate qui.';

  @override
  String get capEditorNotAdmin =>
      'Questo membro non è ancora un amministratore. Rendere loro un amministratore prima, poi le capacità di concessione.';

  @override
  String get capEditorNoAccess =>
      'Non è possibile visualizzare le capacità di questo membro.';

  @override
  String get capEditorLoadFailedTitle => 'Non è possibile caricare le capacità';

  @override
  String get capEditorLoadFailedBody =>
      'Controlla la tua connessione e riprova.';

  @override
  String capEditorScopeArea(String area) {
    return 'Le modifiche si applicano a: $area';
  }

  @override
  String get capEditorScopeAll => 'Le modifiche si applicano ovunque';

  @override
  String capEditorSave(int count) {
    return 'Salvare le modifiche ($count)';
  }

  @override
  String get capEditorSaveNone => 'Nessun cambiamento';

  @override
  String get capEditorDiscard => 'Cartolina';

  @override
  String get capEditorSaved => 'Capacità aggiornate';

  @override
  String capEditorPartial(int failed, int total) {
    return '$failed di $total i cambiamenti sono stati rifiutati. Gli altri sono stati salvati.';
  }

  @override
  String capEditorPending(int count) {
    return '$count non saziato';
  }

  @override
  String get capEditorLeaveTitle => 'Lasciare senza salvare?';

  @override
  String get capEditorLeaveBody =>
      'I tuoi cambiamenti non salvati saranno persi.';

  @override
  String get capEditorLeaveYes => 'Lascia perdere.';

  @override
  String get capEditorStateDefault => 'Su per impostazione predefinita';

  @override
  String get storeShareTitle => 'Condividi il negozio';

  @override
  String get storeShareScan =>
      'Scansiona il codice per aprire il negozio Delwaqty';

  @override
  String get storeShareCopyLink => 'Copia il link';

  @override
  String get storeShareCopied => 'Link copiato';

  @override
  String get acceptDeliveries => 'Accettare le consegne';

  @override
  String get acceptingDeliveries => 'Accetti nuove consegne';

  @override
  String get notAcceptingDeliveries => 'Non accetti nuove consegne.';

  @override
  String get driverApplicationTitle => 'Applicazione del driver';

  @override
  String get plateOnRegistration => 'Piatto sulla registrazione';

  @override
  String get plateOnProfile => 'Piatto sul profilo';

  @override
  String get plateMismatch =>
      'La targa sul profilo non corrisponde alla foto di registrazione';

  @override
  String get duplicateIdentityBanner => 'Possibile corriere duplicato';

  @override
  String get duplicatePhoneMatches =>
      'Un altro corriere ha lo stesso numero di telefono';

  @override
  String get duplicateNationalIdMatches =>
      'Un altro corriere ha lo stesso ID nazionale';

  @override
  String get identityReviewTitle => 'Identità della recensione';

  @override
  String get nationalIdHint => '14 cifre, digitate dalla foto';

  @override
  String get nationalIdInvalid => 'L\'ID nazionale deve essere di 14 cifre';

  @override
  String get nationalIdRequired =>
      'Registrare il numero ID nazionale prima di approvare';

  @override
  String get identityDocumentMissing => 'Nessun documento di identità sul file';

  @override
  String get duplicateNationalId =>
      'Questo documento nazionale appartiene già ad un altro corriere';

  @override
  String get duplicateIdentity =>
      'Un altro corriere ha già questo telefono o ID nazionale';

  @override
  String get identityOnFile => 'Documento di identità';

  @override
  String get identityGraceUntil => 'Identità grazia fino a quando';

  @override
  String get identitySuspended =>
      'Le nuove offerte vengono interrotte fino all\'approvazione dell\'identità';

  @override
  String get backgroundCheckTitle => 'Controllo dello sfondo';

  @override
  String get backgroundCheckNotChecked => 'Non controllato';

  @override
  String get backgroundCheckInProgress => 'In corso';

  @override
  String get backgroundCheckClean => 'Controllato - chiaro';

  @override
  String get backgroundCheckNotClean => 'Controllato - non chiaro';

  @override
  String get backgroundCheckRecord => 'Controllo record di sfondo';

  @override
  String get backgroundCheckStatus => 'Risultato';

  @override
  String get backgroundCheckNote => 'Nota';

  @override
  String get backgroundNoteMissing =>
      'Una nota è richiesta per un controllo di sfondo';

  @override
  String get rejectReasonMissing => 'Un motivo è tenuto a rifiutare';

  @override
  String get insuranceExpires => 'Scade';

  @override
  String get insuranceExpired => 'Assicurazione scaduta';

  @override
  String get readyToApproveHint => 'La domanda manca documenti richiesti';

  @override
  String get activeVehicleRequired => 'È necessario un veicolo attivo';

  @override
  String get driverNotFound => 'Corriere non trovato';

  @override
  String get noPermission => 'Non hai il permesso per questo';

  @override
  String get backgroundStatusInvalid =>
      'Scegli un risultato di controllo di sfondo valido';

  @override
  String get notRecorded => 'Non registrato';

  @override
  String get rereviewRequired => 'Bisogno di ri-review';

  @override
  String get expiryRequired =>
      'Impostare la scadenza del documento prima dell\'approvazione';

  @override
  String get plateShared =>
      'Questo piatto è anche sul veicolo di un altro corriere';

  @override
  String get documentExpiryMissing => 'Nessun set di scadenza';

  @override
  String get offersOnHold =>
      'Aggiungere un numero di telefono o rinnovare il documento per attivare le offerte';

  @override
  String get addPhoneNumber => 'Aggiungi il numero di telefono';

  @override
  String get renewDocument => 'Nuovo documento';

  @override
  String get setExpiryDate => 'Impostazione della scadenza';

  @override
  String get missingDocuments => 'Documenti mancanti';

  @override
  String homeMoreCategories(int count) {
    return '+$count';
  }

  @override
  String get customerRefusedAction => 'Il cliente ha rifiutato la consegna';

  @override
  String get customerRefusedTitle => 'Il cliente ha rifiutato la consegna';

  @override
  String get customerRefusedBody =>
      'Il cliente non prenderà l\'ordine. La tassa di consegna rimane con loro, il resto è rimborsato, e la piattaforma ti paga la tassa di consegna.';

  @override
  String get customerRefusedNoteHint =>
      'Nota (opzionale, fino a 300 caratteri)';

  @override
  String get customerRefusedRecorded =>
      'Registrato. La tassa di consegna è contata per voi e la piattaforma lo paga.';

  @override
  String get customerRefusedAlready =>
      'Questo rifiuto è stato già segnalato. Non è stato fatto nient\'altro.';

  @override
  String get customerRefusedFeeHeld =>
      'Segnalato. La vostra tassa di consegna è tenuto in attesa di una decisione, quindi non è ancora contato per voi.';

  @override
  String get customerRefusedDeliveryProven =>
      'Il cliente ha scansionato il codice di consegna, in modo che l\'ordine contenga come consegnato. Un rifiuto non può essere segnalato.';

  @override
  String get customerRefusedFailed =>
      'Non poteva registrare il rifiuto. Riprova.';

  @override
  String get insInsuranceIsStoppedRightNow =>
      'L\'assicurazione e\' fermata in questo momento.';

  @override
  String get insTheAmountIsNotValid => 'L\'importo non è valido.';

  @override
  String get insAddTheTransferScreenshotFirst =>
      'Aggiungi prima lo screenshot del trasferimento.';

  @override
  String get insTheTransferImageWasNot =>
      'L\'immagine di trasferimento non è stata accettata. Caricalo di nuovo.';

  @override
  String get insTheAmountIsBelowThe =>
      'L\'importo è inferiore all\'assicurazione minima.';

  @override
  String get insYouHaveTooManyTop =>
      'Hai troppe richieste top-up ancora sotto controllo. Aspetta che finiscano.';

  @override
  String get insThereIsNoFreeBalance =>
      'Non c\'è equilibrio libero da risolvere.';

  @override
  String get insYouAlreadyHaveASettlement =>
      'Hai già una richiesta di liquidazione in esame.';

  @override
  String get insEnterTheAccountNumberThe =>
      'Inserisci il numero di account in cui i soldi dovrebbero andare.';

  @override
  String get insTheTimeYouPickedHas =>
      'Il tempo che hai scelto e\' gia\' passato.';

  @override
  String get insTheHalfHourForEditing =>
      'La mezz\'ora per l\'editing e\' finita.';

  @override
  String get insThisOrderHasNoCaptain =>
      'Questo ordine non ha ancora un corriere.';

  @override
  String get insThisOrderIsInsideA =>
      'Questo ordine è all\'interno di un lotto. Accettalo dalla schermata batch.';

  @override
  String get insNotAMerchant => 'Questo account non è un mercante.';

  @override
  String get insNotACaptain => 'Questo account non e\' un corriere.';

  @override
  String get insTheOrderChangedRefreshThe =>
      'L\'ordine e\' cambiato. Rinfresca lo schermo.';

  @override
  String get insSomethingWentWrongTryAgain =>
      'Qualcosa e\' andato storto. Riprova.';

  @override
  String get insCaptain => 'Corriere.';

  @override
  String get insMerchant => 'Venditore';

  @override
  String get insCancel => 'Annulla';

  @override
  String get insConfirm => 'Conferma';

  @override
  String get insInsuranceManagement => 'Gestione delle assicurazioni';

  @override
  String get insTryAgain => 'Prova di nuovo';

  @override
  String get insInsuranceIsOn => 'L\'assicurazione è attiva';

  @override
  String get insStoppedBalancesStillOut =>
      'L\'assicurazione è sospesa (i saldi possono ancora essere ritirati tramite liquidazione)';

  @override
  String insCaptainsMoneyEgpMerchantsMoney(String p1, String p2) {
    return 'Soldi dei corrieri: $p1 EGP · I soldi dei commercianti: $p2 EGP';
  }

  @override
  String get insTopUpRequests => 'Richieste top-up';

  @override
  String get insOnlyTheOwnerCanApprove =>
      'Solo il proprietario può approvare top-up.';

  @override
  String insPartyLine(String p1, String p2, String p3) {
    return '$p1: $p2 · $p3 EGP';
  }

  @override
  String insReferenceNumber(String p1) {
    return 'Numero di riferimento: $p1';
  }

  @override
  String get insTopUpApproved => 'Approvato al top.';

  @override
  String get insRejectTopUp => 'Rifiutare il top-up';

  @override
  String get insReason => 'Motivazione';

  @override
  String get insTopUpRejected => 'Top-up respinta.';

  @override
  String get insSettlementRequests => 'Richieste di liquidazione';

  @override
  String insAccountRequestedTime(String p1, String p2) {
    return 'Account: $p1\nTempo richiesto: $p2';
  }

  @override
  String get insApproveSettlement => 'Approva liquidazione';

  @override
  String get insTransferTimeForExampleToday =>
      'Tempo di trasferimento (ad esempio: oggi dopo la preghiera pomeridiana)';

  @override
  String get insSettlementApproved => 'Liquidazione approvata.';

  @override
  String get insPostponeSettlement => 'Rinvia liquidazione';

  @override
  String get insReasonForPostponing => 'Motivo per l\'invio';

  @override
  String get insSettlementPostponed => 'Liquidazione rinviata.';

  @override
  String get insTransfersWaiting => 'Trasferimenti in attesa';

  @override
  String insAccountPromisedTime(String p1, String p2) {
    return 'Account: $p1\nTempo previsto: $p2';
  }

  @override
  String get insTransferRecorded => 'Trasferimento registrato.';

  @override
  String get insRejectTransfer => 'Rifiutare il trasferimento';

  @override
  String get insTransferRejected => 'Trasferimento respinto.';

  @override
  String get insOrdersWithoutFullCover14 =>
      'Ordini senza copertura completa (14 giorni)';

  @override
  String insOrdersShortByEgp(String p1, String p2) {
    return '$p1 ordini · breve da $p2 EGP';
  }

  @override
  String get insCaptainInsurance => 'Assicurazione corriere';

  @override
  String get insShopInsurance => 'Assicurazione negozio';

  @override
  String get insInsurance => 'Assicurazione';

  @override
  String insBalanceEgp(String p1) {
    return 'Bilancio $p1 EGP';
  }

  @override
  String insStoppedYourBalanceIsEgp(String p1) {
    return 'Fermata. Il tuo equilibrio $p1 EGP e si può ritirare';
  }

  @override
  String insMoneyEgp(String p1) {
    return '$p1 EGP';
  }

  @override
  String get insTopUp => 'Ricarica';

  @override
  String get insWithdrawal => 'Prelievo';

  @override
  String get insHeldForAnOrder => 'Tenuto per un ordine';

  @override
  String get insHoldReleased => 'Hold rilasciato';

  @override
  String get insGuaranteePaidToTheMerchant => 'Garanzia pagata al mercante';

  @override
  String get insRefundToACustomer => 'Rimborso a un cliente';

  @override
  String get insSettlement => 'Liquidazione';

  @override
  String get insUnderReview => 'In rassegna';

  @override
  String get insApproved => 'Approvato';

  @override
  String get insRejected => 'Rifiutato';

  @override
  String get insTransferred => 'Trasferito';

  @override
  String get insPostponed => 'Postponi';

  @override
  String get insEnterAValidAmount => 'Inserisci un importo valido.';

  @override
  String get insAttachTheTransferImageFirst =>
      'Collegare prima l\'immagine di trasferimento.';

  @override
  String get insTheTopUpRequestWas =>
      'La richiesta top-up è stata inviata. Dopo aver esaminato l\'equilibrio va in su.';

  @override
  String get insSettlementRequestTitle => 'Richiesta di liquidazione';

  @override
  String insAmountLine(String p1) {
    return 'Importo: $p1';
  }

  @override
  String get insAccountNumberForTheTransfer =>
      'Numero di account per il trasferimento';

  @override
  String get insNow => 'Ora.';

  @override
  String get insTomorrow => 'Domani';

  @override
  String get insAnotherDay => 'Un altro giorno';

  @override
  String get insContinue => 'Continua';

  @override
  String get insConfirmTheNumber => 'Confermare il numero';

  @override
  String insTheMoneyWillBeSent(String p1) {
    return 'Il denaro sarà inviato esattamente a questo numero:\n$p1\nE\' corretto?';
  }

  @override
  String get insFinalConfirmation => 'Conferma finale';

  @override
  String insYouAreAskingToSettle(String p1) {
    return 'Stai chiedendo la liquidazione di $p1. Dopo il trasferimento hai un periodo di grazia per ricaricare, altrimenti l’account si ferma.';
  }

  @override
  String get insTheSettlementRequestWasSent =>
      'La richiesta di liquidazione è stata inviata. Puoi modificare il numero entro mezz\'ora.';

  @override
  String get insNo => 'No.';

  @override
  String get insYes => 'Sì.';

  @override
  String get insEditAccountNumber => 'Modifica del numero dell\'account';

  @override
  String get insSave => 'Salva';

  @override
  String get insTheNumberWasUpdated => 'Il numero è stato aggiornato.';

  @override
  String get insThisServiceIsNotAvailable =>
      'Questo servizio non è disponibile in questo momento.';

  @override
  String get insStoppedBanner =>
      'L\'assicurazione e\' fermata in questo momento. I vostri soldi sono al sicuro e potete richiedere un accordo per ritirarlo. Non c\'è top-up o nuova copertura fino a quando non corre di nuovo.';

  @override
  String get insInsuranceBalance => 'Bilancia assicurativa';

  @override
  String insHeldForActiveOrders(String p1) {
    return 'Tenuto per ordini attivi: $p1';
  }

  @override
  String insFreeForNewOrders(String p1) {
    return 'Gratis per nuovi ordini: $p1';
  }

  @override
  String insMinimum(String p1) {
    return 'Minimo: $p1';
  }

  @override
  String get insBelowMinimumCaptain =>
      'Il tuo saldo è al di sotto del minimo. In cima a prendere ordini in contanti.';

  @override
  String get insBelowMinimumMerchant =>
      'Il tuo saldo è al di sotto del minimo. In alto per mantenere l\'assicurazione in esecuzione.';

  @override
  String get insAfterTheLastSettlementThe =>
      'Dopo l\'ultima liquidazione il periodo di grazia per la ricarica è scaduto. Ricarica fino al minimo.';

  @override
  String get insTopUpInsurance => 'Assicurazione top up';

  @override
  String get insInstapay => 'InstaPay';

  @override
  String get insVodafoneCash => 'Vodafone Cash';

  @override
  String get insSendTheAmountToOne =>
      'Invia l\'importo a uno di questi account e carica lo screenshot del trasferimento. L\'equilibrio va in su dopo che il proprietario lo esamina.';

  @override
  String get insAmountEgp => 'Importo (EGP)';

  @override
  String get insReferenceNumberOptional => 'Numero di riferimento (opzionale)';

  @override
  String get insAddTheTransferScreenshot =>
      'Aggiungi lo screenshot del trasferimento';

  @override
  String insScreenshotAdded(String p1) {
    return 'Screenshot aggiunto: $p1';
  }

  @override
  String get insSendTheTopUpRequest => 'Invia la richiesta top-up';

  @override
  String get insWithdrawBalance => 'Bilancia di prelievo';

  @override
  String get insYouCanRequestASettlement =>
      'Puoi richiedere la liquidazione del tuo saldo libero. Il proprietario la esamina e imposta l’orario del trasferimento.';

  @override
  String get insRequestASettlement => 'Richiedi una liquidazione';

  @override
  String insSettlementRequestAmount(String p1) {
    return 'Richiesta di liquidazione $p1';
  }

  @override
  String get insEditTheNumber => 'Modificare il numero';

  @override
  String get insTransfers => 'Transfer';

  @override
  String get insOrdersDeliveredToYouWithout =>
      'Ordini consegnati senza copertura completa';

  @override
  String insShortBy(String p1) {
    return 'A breve da $p1';
  }

  @override
  String insFromGoodsValue(String p1, String p2) {
    return 'Da $p1 · $p2';
  }

  @override
  String get insActivity => 'Attività';

  @override
  String get insNoActivityYet => 'Ancora nessuna attività.';

  @override
  String get insAcceptedTheShortfallIsOn =>
      'Accettato. La caduta è su di te se il corriere consegna meno.';

  @override
  String get insCaptainCoverIncomplete =>
      'L\'assicurazione del corriere non copre l\'intero ordine';

  @override
  String insCoverLine(String p1, String p2, String p3) {
    return 'Coperte $p1 di $p2 EGP. A breve da $p3 EGP.';
  }

  @override
  String get insYouAcceptedThisDifference => 'Hai accettato questa differenza.';

  @override
  String get insAcceptAndCarryTheDifference =>
      'Accettare e portare la differenza';

  @override
  String pswitchTurnOnQuestion(String p1) {
    return 'Accendere $p1?';
  }

  @override
  String pswitchStopQuestion(String p1) {
    return 'Fermati. $p1?';
  }

  @override
  String get pswitchReasonRequired => 'Motivo (richiesto)';

  @override
  String get pswitchTurnOnAction => 'Accendere';

  @override
  String get pswitchStopAction => 'Fermati.';

  @override
  String pswitchCaptainsHoldEgp(String p1, String p2) {
    return '$p1 corrieri in attesa $p2 EGP';
  }

  @override
  String pswitchMerchantsHoldEgp(String p1, String p2) {
    return '$p1 commercianti tenere $p2 EGP';
  }

  @override
  String get pswitchPeopleStillHoldMoneyInside =>
      'La gente tiene ancora i soldi dentro questo servizio';

  @override
  String pswitchIfYouStopItTheir(String p1) {
    return '$p1\n\nSe lo fermi: il loro portafoglio scompare dalla loro app e non c\'è ricarica né nuova copertura. I loro soldi non vengono toccati e ognuno di loro può ancora aprire il proprio portafoglio, richiedere una liquidazione e ritirare il proprio saldo.\n\nContinuare a fermarlo?';
  }

  @override
  String get pswitchNoKeepItRunning => 'No, continua a correre.';

  @override
  String pswitchStopNamed(String p1) {
    return 'Fermati. $p1';
  }

  @override
  String pswitchTurnedOnDone(String p1) {
    return '$p1 girato';
  }

  @override
  String pswitchStoppedDone(String p1) {
    return '$p1 fermato';
  }

  @override
  String get pswitchNothingChangedTryAgain =>
      'Non e\' cambiato niente. Riprova.';

  @override
  String pswitchLastChange(String p1, String p2) {
    return 'Ultimo cambiamento: $p1, $p2';
  }

  @override
  String get pswitchPlatformSwitches => 'Interruttori della piattaforma';

  @override
  String get pswitchRefresh => 'Aggiorna';

  @override
  String get pswitchCouldNotLoadTheSwitches =>
      'Non è possibile caricare gli interruttori';

  @override
  String get pswitchOn => 'Su';

  @override
  String get pswitchStopped => 'Fermata';

  @override
  String pswitchWhenOn(String p1) {
    return 'Quando: $p1';
  }

  @override
  String pswitchWhenStopped(String p1) {
    return 'Quando si è fermato: $p1';
  }

  @override
  String pswitchMoneyHeldRightNowEgp(String p1, String p2) {
    return 'Soldi detenuti in questo momento: $p1 EGP su $p2 account';
  }

  @override
  String get denialCardTitle => 'Denied autorizzazioni';

  @override
  String get denialCardEmpty =>
      'Nessun permesso è negato a questo amministratore.';

  @override
  String get denialDeny => 'Deny un permesso';

  @override
  String get denialDenyTitle => 'Deny un permesso';

  @override
  String get denialDenied => 'Permesso negato.';

  @override
  String get denialLift => 'Sollevamento';

  @override
  String get denialLiftTitle => 'Sollevare una negazione';

  @override
  String denialLiftBody(String permission) {
    return 'La negazione di $permission per questo amministratore sarà sollevato. Continuare?';
  }

  @override
  String get denialLifted => 'La negazione e\' stata revocata.';

  @override
  String get denialReasonLabel => 'Motivazione';

  @override
  String get denialReasonHelper =>
      'Scrivi perché, così la decisione può essere compresa più tardi';

  @override
  String get denialPermissionLabel => 'Permesso';

  @override
  String get denialReplaced =>
      'Una nuova negazione esiste per lo stesso permesso. Rivedere e sollevare di nuovo.';

  @override
  String get denialNotIdentified =>
      'La negazione che state sollevando non è identificata. Apri di nuovo lo schermo.';

  @override
  String get denialOwnerCannotBeDenied =>
      'Un permesso non può essere negato al proprietario.';

  @override
  String get denialUnknownPermission => 'Questo permesso non esiste.';

  @override
  String get appointmentCardTitle => 'Diritti di nomina';

  @override
  String get appointmentCardEmpty =>
      'Questo amministratore non detiene diritti di nomina.';

  @override
  String get appointmentGrant => 'Concedere un diritto';

  @override
  String get appointmentGrantTitle => 'Concedere un appuntamento giusto';

  @override
  String get appointmentGranted => 'D\'accordo.';

  @override
  String get appointmentRevokePathMissing =>
      'Questo server non può ancora prendere un appuntamento subito, così la concessione di uno sarebbe irreversibile. Aggiorna prima il server.';

  @override
  String get appointmentRevoke => 'Revoca';

  @override
  String get appointmentRevokeTitle => 'Rivolgere un appuntamento';

  @override
  String appointmentRevokeBody(String permission, String region) {
    return 'Il diritto di $permission per $region sarà revocato da questo amministratore. Continuare?';
  }

  @override
  String get appointmentRevoked => 'Destro revocato.';

  @override
  String get appointmentAllRegions => 'Ogni regione';

  @override
  String get appointmentUnknownRegion => 'Regioni sconosciute';

  @override
  String get appointmentGrantChanged =>
      'La sovvenzione e\' stata sostituita da quando l\'hai aperta. L\'elenco è stato aggiornato; controllalo prima di richiamare di nuovo.';

  @override
  String get ownerCheckFailed =>
      'Non poteva controllare se questo è l\'account proprietario.';

  @override
  String get appointmentChooseRegion => 'Scegli una regione';

  @override
  String get appointmentRightLabel => 'Giusto.';

  @override
  String get appointmentNoSuchRight => 'Quel diritto e\' gia\' andato.';

  @override
  String get posCustomersTitle => 'Clienti e debiti';

  @override
  String get posCustomersEmpty =>
      'Ancora nessun cliente. Aggiungi il primo qui sotto.';

  @override
  String get posCustomersSearchHint => 'Cerca per nome o per telefono';

  @override
  String get posCustomerNew => 'Nuovo cliente';

  @override
  String get posCustomerSaved => 'Cliente salvato';

  @override
  String get posCustomerOwes => 'Gufi';

  @override
  String get posCustomerTotalOutstanding => 'Totale eccezionale';

  @override
  String get posDebtLedgerTitle => 'Attività contabile';

  @override
  String get posDebtEmpty => 'Nessuna attività su questo account ancora';

  @override
  String get posDebtCharge => 'Su credito';

  @override
  String get posDebtPayment => 'Pagamento';

  @override
  String get posDebtReversal => 'Inversione';

  @override
  String get posCustomerErrorGeneric =>
      'Non poteva caricare i clienti. Riprova.';

  @override
  String get posCustomerErrorSave => 'Non poteva salvare il cliente. Riprova.';

  @override
  String get posCustomerErrorNoShop =>
      'Nessun negozio è collegato al tuo account.';

  @override
  String get posCustomerErrorForbidden =>
      'Lo schermo dei clienti e dei debiti è per il proprietario del negozio.';

  @override
  String payoutErrorOverRequestLimit(String amount) {
    return 'Una richiesta di pagamento può essere al massimo $amount.';
  }

  @override
  String payoutErrorOverDailyLimit(String limit, String remaining) {
    return 'I pagamenti di oggi passerebbero $limit. Tu hai $remaining Se n\'e\' andata oggi.';
  }

  @override
  String adminPayoutCapsLine(String perRequest, String perDay) {
    return 'Limite: $perRequest a richiesta, $perDay al giorno.';
  }

  @override
  String get supplyReceiptsTotalLabel => 'Totale ricevuto';

  @override
  String get supplyReceiptsTotalNote =>
      'Effettuato dalle ricevute al momento della lettura — non un saldo memorizzato';

  @override
  String get supplyReceiptsRangeToday => 'Oggi';

  @override
  String get supplyReceiptsRangeMonth => 'Questo mese';

  @override
  String get supplyReceiptsRangeAll => 'Tutti';

  @override
  String get supplyReceiptsFresh => 'Fino ad oggi';

  @override
  String get supplyReceiptsStale => 'Fuori data';

  @override
  String supplyReceiptsLastSync(String when) {
    return 'Ultima sincronizzazione: $when';
  }

  @override
  String get supplyReceiptsSection => 'Ricevimenti';

  @override
  String supplyReceiptsCount(int count) {
    return '$count ricevute';
  }

  @override
  String get supplyReceiptsEmptyTitle => 'Nessuna ricezione in questo periodo';

  @override
  String get supplyReceiptsEmptyBody =>
      'Nessun denaro ricevuto in questo periodo ancora. Questo non significa che non ci siano vendite — solo che non è stata ancora registrata alcuna ricevuta qui.';

  @override
  String supplyReceiptsOrderRef(String ref) {
    return 'Ordine!$ref';
  }

  @override
  String supplyReceiptsInvoiceRef(String ref) {
    return 'Fatturato$ref';
  }

  @override
  String get supplyReceiptsNoReference => 'Nessun riferimento';

  @override
  String supplyReceiptsReference(String ref) {
    return 'Riferimento: $ref';
  }

  @override
  String get supplyReceiptsWithCaptain => 'Ancora con il corriere';

  @override
  String get supplyReceiptsCaptainTotal => 'Ancora con il corriere';

  @override
  String get supplyReceiptsWithCaptainNote =>
      'Spese di consegna non ancora pagate al corriere. Confermate una volta che li pagate.';

  @override
  String get supplyReceiptsDriverHeading =>
      'Le spese di consegna sono ancora a causa tua';

  @override
  String get supplyReceiptsDriverNote =>
      'Le spese di consegna non sono state ancora pagate dal negozio. Confermare una volta che li ricevete.';

  @override
  String get supplyReceiptsMethodVodafoneCash => 'Vodafone Cash';

  @override
  String get supplyReceiptsTotalMixed =>
      'Questo periodo ha più di una moneta, quindi non c\'è un totale unico.';

  @override
  String get supplyReceiptsRangeFailed =>
      'Non poteva leggere le ricevute di questo periodo. Questo non è lo stesso di nessuno che arriva.';

  @override
  String get supplyReceiptsRefreshFailed =>
      'L\'ultimo aggiornamento è fallito. Quello che vedi è l\'ultima lettura di successo.';

  @override
  String get supplyReceiptsAmountUnspecified => 'Non specificato';

  @override
  String get supplyReceiptsPayerCounter => 'Cassa';

  @override
  String supplyReceiptsCaptainName(String name) {
    return 'Corriere. $name';
  }

  @override
  String get adminPayoutCapsUnknown =>
      'Il limite di pagamento non poteva essere letto, quindi il limite su questa approvazione è sconosciuto.';

  @override
  String get reversalReasonRequired => 'Motivo inversale (richiesto)';

  @override
  String get reversalReasonHint =>
      'Che cosa è cambiato dal rifiuto? Questo viene registrato nell\'audit.';

  @override
  String get remittanceExtNoPendingRequest =>
      'Non vi è alcuna richiesta di proroga in sospeso su questo obbligo. Mostrando l\'ultimo stato.';

  @override
  String get remittanceExtOverdueRefusal =>
      'La scadenza è già passata, quindi un\'estensione non è più possibile. Consegna i soldi al negozio il prima possibile.';

  @override
  String get remittanceExtAlreadyRequestedToday =>
      'Hai gia\' chiesto un\'estensione oggi. Una richiesta al giorno.';

  @override
  String get remittanceExtNotFound =>
      'Questo obbligo non è stato trovato o non è tuo. Mostrando l\'ultimo stato.';

  @override
  String get remittanceExtInvalidState =>
      'Tale obbligo è chiuso o già cambiato. Mostrando l\'ultimo stato.';

  @override
  String get remittanceExtNotMerchant =>
      'Solo l\'account proprietario del negozio può concedere l\'estensione.';

  @override
  String get remittanceExtNotDriver =>
      'Solo l’account del corriere può richiedere l\'estensione.';

  @override
  String get remittanceExtUnauthenticated => 'Firma di nuovo e riprova.';

  @override
  String get remittanceExtFailed =>
      'Qualcosa è andato storto e la richiesta non è stata effettuata. Retry.';

  @override
  String remittanceDueOverdue(String due) {
    return 'Rischi dovuti $due ed è in ritardo';
  }

  @override
  String remittanceDueBy(String due) {
    return 'Passami la mano. $due';
  }

  @override
  String remittanceDueByMinutes(String due, int minutes) {
    return 'Passami la mano. $due · $minutes minuti a sinistra';
  }

  @override
  String get remittanceExtGrantConfirmTitle => 'Concedi un\'altra ora?';

  @override
  String get remittanceExtRequestConfirmTitle =>
      'Chiedete al negozio per un\'altra ora?';

  @override
  String get remittanceExtGrantConfirmBody =>
      'Il corriere ottiene un\'ora in più sul termine di consegna in contanti. La nuova scadenza verrà mostrata qui dopo la concessione.';

  @override
  String get remittanceExtRequestConfirmBody =>
      'Il negozio decide, e la scadenza non si muove senza la sua approvazione. Una richiesta al giorno, e solo prima della scadenza passa.';

  @override
  String get remittanceExtGranted =>
      'Esteso entro un\'ora. La nuova scadenza è qui sotto.';

  @override
  String get remittanceExtRequestSent =>
      'Richiesta inviata al negozio. La scadenza rimane così com\'è fino a quando non approva.';

  @override
  String get remittanceObligationsLoadFailed =>
      'Non poteva caricare gli obblighi di consegna in contanti.';

  @override
  String get remittanceCashWithCaptain => 'Contanti ancora con il corriere';

  @override
  String get remittanceCashToHandShop =>
      'Contanti a portata di mano al negozio';

  @override
  String get remittanceCashMerchantHint =>
      'Il corriere consegna i soldi entro due ore. Se chiede ancora un\'ora, lo concedi qui prima che la scadenza passi.';

  @override
  String get remittanceCashDriverHint =>
      'Consegnare il negozio in contanti entro due ore. Se avete bisogno di un\'altra ora, chiedere al negozio prima che il termine passa.';

  @override
  String remittanceCaptainName(String name) {
    return 'Corriere: $name';
  }

  @override
  String remittanceShopName(String name) {
    return 'Negozio: $name';
  }

  @override
  String get remittanceOverdueMerchant =>
      'La scadenza è passata, quindi nessuna estensione è possibile. Il corriere non ottiene nessun nuovo lavoro finché non consegna i soldi.';

  @override
  String get remittanceOverdueDriver =>
      'La scadenza è passata, quindi nessuna estensione è possibile. Consegna i soldi al negozio per riprendere il lavoro.';

  @override
  String get remittanceExtNotRequested =>
      'Il corriere non ha chiesto un\'estensione a questo obbligo.';

  @override
  String get remittanceExtWaitingShop =>
      'Estensione richiesta; in attesa del negozio. La scadenza rimane così com\'è fino a quando non approva.';

  @override
  String get remittanceExtCaptainAsked =>
      'Il corriere ha chiesto ancora un\'ora per questa scadenza.';

  @override
  String get remittanceExtGrantButton => 'Concedi un\'altra ora';

  @override
  String get remittanceExtRequestButton =>
      'Chiedi al negozio per un\'altra ora';

  @override
  String get remittanceQrTitle => 'Mano in contanti al commerciante';

  @override
  String get remittanceScanHint =>
      'Scansiona il QR che il commerciante mostra dopo aver conteggiato il denaro, o digita il codice. Questa scansione è ciò che chiude il vostro obbligo.';

  @override
  String get remittanceEnterCode => 'Codice di remittanza';

  @override
  String get remittanceSuccess => 'Contanti consegnati e l\'obbligo è chiuso.';

  @override
  String get remittanceTokenInvalid =>
      'Quel codice non e\' valido. Chiedi al commerciante di mostrare un nuovo QR.';

  @override
  String get remittanceTokenExpired =>
      'Quel QR è scaduto. Chiedi al mercante di mostrarne uno nuovo.';

  @override
  String get remittanceNoObligations =>
      'Non c\'è alcun obbligo in contanti aperto di stabilirsi in questo momento.';

  @override
  String get remittanceAmountTooHigh =>
      'L\'importo è più che l\'obbligo aperto. Ricontra con il mercante.';

  @override
  String get remittanceNotDriver =>
      'Questo account non e\' un account del corriere.';

  @override
  String get remittanceMerchantTitle => 'Ricevere denaro dal corriere';

  @override
  String get remittanceAmountHint =>
      'Contare i soldi che il corriere ha consegnato, inserire l\'importo reale, quindi mostrare il QR per lui a scansione.';

  @override
  String get remittanceCreateQr => 'Creare remittanza QR';

  @override
  String get remittanceQrValidHint =>
      'Il QR è valido per 10 minuti e un uso singolo.';

  @override
  String get pickupQrTitle => 'Pickup QR per il negozio';

  @override
  String get pickupQrShow => 'Mostra il QR di ritiro al negozio';

  @override
  String get pickupQrCreate => 'Creare il pick-up QR';

  @override
  String get pickupQrHint =>
      'Mostra questo QR al negozio. Il cassiere, o il commerciante dall\'app commerciante, la scandisce e la consegna inizia.';

  @override
  String get pickupQrValidHint =>
      'Il QR è valido per 5 minuti e un uso singolo.';

  @override
  String get pickupQrNotReady =>
      'L\'ordine non è ancora pronto per il pick-up.';

  @override
  String get pickupQrNotYours => 'Questa consegna non ti viene assegnata.';

  @override
  String get pickupQrNoRide =>
      'Non c\'è consegna attiva per iniziare in questo momento.';

  @override
  String get pickupQrSuspended =>
      'Il tuo account è sospeso in questo momento, quindi questa consegna non può iniziare.';

  @override
  String get pickupQrUseCashierScan =>
      'In questo negozio la consegna inizia quando il negozio esegue la scansione del vostro pick-up QR, al cassiere o dal commerciante app. Mostra il QR al negozio.';

  @override
  String get pickupQrOrderNotFound =>
      'L\'ordine di questa consegna non è stato trovato.';

  @override
  String pickupQrExpiresIn(String time) {
    return 'Il QR scade in $time';
  }

  @override
  String get pickupQrExpired =>
      'Questo QR è scaduto. Crearne uno nuovo e mostralo al negozio.';

  @override
  String get pickupQrStarted => 'La consegna è iniziata.';

  @override
  String get merchantScanCaptainQr => 'Scansiona il QR del corriere';

  @override
  String get merchantScanCaptainQrTitle => 'Scansiona il pick-up del corriere';

  @override
  String get merchantScanCaptainQrAim =>
      'Puntare la fotocamera al QR sul telefono del corriere';

  @override
  String get merchantScanCaptainQrManual => 'Codice sotto il QR del corriere';

  @override
  String get merchantPickupStarted =>
      'La consegna è iniziata. L\'ordine è fuori per la consegna.';

  @override
  String get merchantPickupNotFound =>
      'Questo ordine non è uno degli ordini del tuo negozio. Aggiorna la lista e riprova.';

  @override
  String get merchantPickupNotAllowed =>
      'Questo account non può consegnare ordini ai corrieri in questo negozio.';

  @override
  String get merchantPickupTokenInvalid =>
      'Questo QR non è valido. Chiedi al corriere di mostrare un nuovo QR e scansionalo di nuovo.';

  @override
  String get merchantPickupTokenUsed =>
      'Questo QR era già usato. Aggiorna la lista per vedere lo stato dell\'ordine.';

  @override
  String get merchantPickupTokenExpired =>
      'Questo QR è scaduto. Chiedete al corriere di mostrarne uno nuovo e controllatelo subito.';

  @override
  String get merchantPickupTokenOrderMismatch =>
      'Questo QR è per un altro ordine. Aprire l\'ordine giusto e scansionare il QR del suo corriere.';

  @override
  String get merchantPickupCaptainMismatch =>
      'Il corriere che mostra questo QR non è il corriere assegnato a questo ordine.';

  @override
  String get merchantPickupRideNotReady =>
      'Il viaggio del corriere non può iniziare in questo momento. Aspetta che il corriere sia arrivato, poi ricontrolla.';

  @override
  String get merchantPickupOrderNotReady =>
      'L\'ordine non è ancora pronto a partire. Iniziare a prepararlo prima, poi scansionare il QR del corriere.';

  @override
  String get merchantPickupPriceNotAgreed =>
      'Il corriere non ha ancora accettato il prezzo di consegna. Attendere l\'accettazione, poi la scansione.';

  @override
  String get merchantPickupCaptainSuspended =>
      'L’account del corriere e\' sospeso, quindi la consegna non puo\' iniziare. L\'ordine resta con te.';

  @override
  String get merchantPickupUseCashier =>
      'Questo negozio inizia le consegne al cassiere. Scansiona invece il QR del corriere sul programma di cassa.';

  @override
  String get pharmacyLicenseTitle => 'Patente di farmacia';

  @override
  String get pharmacyLicenseOpen => 'Patente di farmacia';

  @override
  String get pharmacyLicenseIntro =>
      'Solo una farmacia con una licenza autorizzata può vendere medicina o utilizzare il cassiere per esso. Invia la tua prova di licenza qui; l\'approvazione apre il cancello, e un rifiuto ti dice perché.';

  @override
  String get pharmacyLicenseStatusNone => 'Nessuna prova presentata ancora';

  @override
  String get pharmacyLicenseStatusSubmitted => 'In rassegna';

  @override
  String get pharmacyLicenseStatusApproved => 'Approvazione';

  @override
  String get pharmacyLicenseStatusRevoked => 'Votazioni';

  @override
  String get pharmacyLicenseStatusRejected =>
      'Rifiuto — presentare una nuova prova';

  @override
  String get pharmacyLicenseStatusExpired =>
      'Scadenza — presentare una nuova prova';

  @override
  String get pharmacyLicenseStatusInactive =>
      'L\'approvazione non è in vigore in questo momento — presentare una nuova prova';

  @override
  String get pharmacyLicenseNumber => 'Numero di licenza';

  @override
  String pharmacyLicenseNumberValue(String number) {
    return 'Numero di licenza: $number';
  }

  @override
  String pharmacyLicenseExpiresOn(String date) {
    return 'Scade il $date';
  }

  @override
  String pharmacyLicenseReason(String reason) {
    return 'Motivo: $reason';
  }

  @override
  String get pharmacyLicensePickProof =>
      'Scegliere il file di prova della licenza';

  @override
  String get pharmacyLicensePickProofFirst =>
      'Inserisci il numero di licenza e scegli il file di prova prima';

  @override
  String get pharmacyLicenseSubmit => 'Inviare per recensione';

  @override
  String get pharmacyLicenseSubmitted => 'Prova presentata per la revisione';

  @override
  String get pharmacyLicenseSubmitConfirmTitle => 'Recensione prima di inviare';

  @override
  String pharmacyLicenseSubmitConfirmFile(String file) {
    return 'File: $file';
  }

  @override
  String get pharmacyLicenseSubmitConfirmBody =>
      'Essi saranno inviati per la revisione. Sicuro?';

  @override
  String get pharmacyLicenseViewProof => 'Visualizza la prova';

  @override
  String get pharmacyLicenseInvalidNumber =>
      'Il numero di licenza è troppo breve';

  @override
  String get pharmacyLicenseInvalidDocument =>
      'Il file di prova non poteva essere accettato';

  @override
  String get pharmacyLicenseProofTypeNotAllowed =>
      'Questo file non è accettato — la prova deve essere un PDF o un\'immagine (JPG, PNG o WebP)';

  @override
  String get pharmacyLicenseProofTooBig =>
      'Il file è più grande di 10 MB — scegliere un file più piccolo';

  @override
  String get pharmacyLicenseNotAllowed =>
      'Solo il proprietario del negozio può presentare la prova';

  @override
  String get pharmacyLicenseFailed =>
      'Qualcosa e\' andato storto. Prova di nuovo';

  @override
  String get pharmacyLicenseAdminTitle => 'Licenze di farmacia';

  @override
  String get pharmacyLicenseAdminNone => 'Niente in questa coda';

  @override
  String get pharmacyLicenseAdminApprove => 'Approvo';

  @override
  String get pharmacyLicenseAdminReject => 'Rifiuta';

  @override
  String get pharmacyLicenseAdminRevoke => 'Revoca';

  @override
  String get pharmacyLicenseAdminReason => 'Motivazione';

  @override
  String get pharmacyLicenseAdminReasonOptional => 'Motivo (opzionale)';

  @override
  String get pharmacyLicenseAdminExpiryOptional =>
      'Data di scadenza (opzionale)';

  @override
  String get pharmacyLicenseAdminDone => 'Fatto';

  @override
  String get pharmacyLicenseAdminNotAllowed =>
      'Non si può decidere la prova di questo negozio';

  @override
  String get pharmacyLicenseAdminReasonRequired => 'Una ragione è necessaria';

  @override
  String get pharmacyLicenseAdminInvalidExpiry =>
      'La data di scadenza è già passata';

  @override
  String get pharmacyLicenseAdminAlreadyDecided =>
      'Questa prova è già stata decisa';

  @override
  String get pharmacyLicenseAdminNotSubmitted =>
      'Nessuna prova sta aspettando questo negozio';

  @override
  String get pharmacyLicenseAdminNotApproved =>
      'Questa licenza non è approvata';

  @override
  String get pharmacyLicenseAdminFailed =>
      'Qualcosa e\' andato storto. Prova di nuovo';

  @override
  String get pharmacyLicenseAdminVersionChanged =>
      'La prova è cambiata dopo che l\'hai visto — rivederlo di nuovo prima di decidere';

  @override
  String get typePharmacy => 'Farmacia';

  @override
  String get typeJuiceShop => 'Negozio di succhi';

  @override
  String get typeFood => 'Cibo preparato';

  @override
  String get typeGeneral => 'Negozio generale';

  @override
  String get shopTypeRequestsTitle => 'Richiesta tipo di negozio';

  @override
  String get shopTypeRequestsSubtitle =>
      'Venditori che hanno scritto la loro attività a mano, in attesa di una decisione tipo';

  @override
  String get shopTypeCurrentType => 'Tipo attuale:';

  @override
  String get shopTypeRequestedActivity => 'Attività richiesta';

  @override
  String shopTypeRequestedNameValue(String name) {
    return 'Attività richiesta: $name';
  }

  @override
  String shopTypeSubmittedAt(String date) {
    return 'Inviato $date';
  }

  @override
  String shopTypeReviewedAt(String date) {
    return 'Recensione $date';
  }

  @override
  String shopTypeApprovedType(String type) {
    return 'Tipo approvato: $type';
  }

  @override
  String shopTypeReviewNote(String note) {
    return 'Nota: $note';
  }

  @override
  String get shopTypeApproveTitle => 'Tipo di negozio di ricerca';

  @override
  String get shopTypeRejectTitle => 'Rifiuta la richiesta';

  @override
  String get shopTypeSearchType => 'Tipologia di negozio di ricerca';

  @override
  String get shopTypeNoTypeMatches =>
      'Nessun tipo di negozio corrisponde alla tua ricerca';

  @override
  String get shopTypeNoteOptional => 'Nota (opzionale)';

  @override
  String get shopTypePickTypeRequired =>
      'Scegli un tipo di negozio per continuare';

  @override
  String get shopTypeConfirmApprove => 'Confermare l\'approvazione';

  @override
  String get shopTypeConfirmReject => 'Confermare il rifiuto';

  @override
  String get shopTypeApprovedDone => 'Richiesta approvata';

  @override
  String get shopTypeRejectedDone => 'Richiesta respinta';

  @override
  String get shopTypeEmptyPending =>
      'Nessuna richiesta di tipo di negozio in sospeso';

  @override
  String get shopTypeEmptyApproved =>
      'Nessuna richiesta di tipo di negozio approvato';

  @override
  String get shopTypeEmptyRejected =>
      'Nessuna richiesta di tipo di negozio rifiutata';

  @override
  String get shopTypeUnavailableTitle => 'Non ancora disponibile';

  @override
  String get shopTypeUnavailableBody =>
      'Le richieste del tipo di negozio non sono ancora accese. Riprova più tardi.';

  @override
  String get shopTypeLoadFailed =>
      'Non poteva caricare richieste di tipo negozio';

  @override
  String get shopTypeLoadMore => 'Caricamento di più';

  @override
  String get shopTypeNotCashierType =>
      'Questo tipo non può essere utilizzato con il cassiere. Scegli un altro tipo.';

  @override
  String get shopTypeAlreadyDecided =>
      'Questa richiesta è stata già decisa ed è stata rimossa dalla lista.';

  @override
  String get shopTypeNotFound =>
      'Questa richiesta non esiste più ed è stata rimossa dall\'elenco.';

  @override
  String get shopTypeMerchantNotFound =>
      'Il commerciante non esiste più, quindi questa richiesta è stata rimossa dalla lista.';

  @override
  String get shopTypeDecideFailed =>
      'Non poteva salvare la decisione. Riprova.';

  @override
  String get merchantPenaltiesTitle =>
      'Ammende di cancellazione corriere-arrivo';

  @override
  String get merchantPenaltiesSubtitle =>
      'Ammende per ordini annullati dopo l\'arrivo del corriere. Confermare o obiettare prima della scadenza.';

  @override
  String get merchantPenaltiesEntryHint =>
      'Rivedere le ammende e confermare o obiettare prima della scadenza';

  @override
  String get merchantPenaltiesEmpty => 'Niente multe';

  @override
  String get merchantPenaltiesEmptyHint =>
      'Non hai ammende di cancellazione corriere-arrivo.';

  @override
  String get mpStatePendingAck => 'Attendere la conferma';

  @override
  String get mpStateDisputed =>
      'La tua obiezione è sotto la recensione di admin';

  @override
  String get mpStateEscalated =>
      'Sotto la revisione di amministratore dopo la scadenza di conferma passata';

  @override
  String get mpStateOutstanding => 'Eccezionale — non ancora raccolto';

  @override
  String get mpStateExecuted => 'Esecuzione';

  @override
  String get mpStateCollected => 'Collezionato';

  @override
  String get mpStateRejected => 'Rifiutato';

  @override
  String get mpStateWaived => 'Condonato';

  @override
  String get mpAckButton => 'Confermare la multa';

  @override
  String get mpObjectButton => 'Oggetto';

  @override
  String get mpAckConfirmTitle => 'Conferma questo bene?';

  @override
  String get mpAckConfirmBody =>
      'La conferma esegue l\'ammenda dal portafoglio. Puoi obiettare invece se non sei d\'accordo.';

  @override
  String get mpObjectTitle => 'Oggetto a questo fine';

  @override
  String get mpObjectNoteHint =>
      'Perche\' obietti? (inviato alla recensione di admin)';

  @override
  String get mpObjectSubmit => 'Invia un\'obiezione';

  @override
  String mpDeadlineRemaining(Object hours, Object minutes) {
    return '${hours}h ${minutes}m sinistra per confermare o oggetto';
  }

  @override
  String get mpDeadlinePassed => 'La scadenza di conferma è passata';

  @override
  String mpOrderLabel(Object order) {
    return 'Ordinanza $order';
  }

  @override
  String get mpRecordedAt => 'Registrato';

  @override
  String get mpReasonLabel => 'Motivazione';

  @override
  String get mpCodeExecuted => 'La multa è stata eseguita';

  @override
  String get mpCodeDisputed =>
      'La tua obiezione è stata inviata a admin recensione';

  @override
  String get mpCodeEscalatedObjectionRecorded =>
      'La vostra obiezione è stata registrata e sarà riesaminata con l\'escalation';

  @override
  String get mpCodeInAdminReview =>
      'Questa ammenda è sotto la recensione di admin';

  @override
  String get mpCodeNotPending =>
      'L\'ammenda non sta aspettando una decisione ora';

  @override
  String get mpCodeGenericError =>
      'Qualcosa e\' andato storto. Si prega di riprovare';

  @override
  String get adminMerchantPenaltiesTitle => 'Recensione fine Merchant';

  @override
  String get adminMpFilterDisputed => 'Obiezioni';

  @override
  String get adminMpFilterEscalated => 'Escalation';

  @override
  String get adminMpFilterAll => 'Tutti';

  @override
  String get adminMpEmpty => 'Nulla da rivedere';

  @override
  String get adminMpEmptyHint =>
      'Nessuna multa venditorile corrisponde a questo filtro.';

  @override
  String get adminMpAccept => 'Rispondete bene';

  @override
  String get adminMpReject => 'Rifiutare fine';

  @override
  String get adminMpDecisionNoteHint => 'Nota di decisione (facoltativo)';

  @override
  String get adminMpDecisionDone => 'Decisione salvata';

  @override
  String get adminMpDecisionFailed => 'La decisione non può essere salvata';

  @override
  String get adminMpTotalAmount => 'Totale parziale';

  @override
  String get adminMpCaptainShare => 'Quota del corriere';

  @override
  String get adminMpPlatformShare => 'Quota della piattaforma';

  @override
  String get adminMpObjectionNote => 'Nota sull\'obiezione';

  @override
  String get adminMpEscalationEvidence => 'Escalation delle prove';

  @override
  String get adminMpAckDeadline => 'Termine per la presentazione';

  @override
  String get adminMpObjectedAt => 'Contestato il';

  @override
  String get adminMpEscalatedAt => 'Escalation a';

  @override
  String get adminMpAckTimeoutLabel => 'Termine di conferma Merchant (ore)';

  @override
  String adminMpAckTimeoutCurrent(Object hours) {
    return 'Termine ultimo per la presentazione: $hours ore';
  }

  @override
  String get adminMpAckTimeoutUnknown => 'La scadenza attuale non è fissata';

  @override
  String get adminMpAckTimeoutHint => 'Ore, per esempio. 48';

  @override
  String get adminMpAckTimeoutSave => 'Termine per la presentazione';

  @override
  String adminMpAckTimeoutSaved(Object hours) {
    return 'Scadenza salvata: $hours ore';
  }

  @override
  String get adminMpAckTimeoutInvalid => 'Inserisci un numero di ore valido';

  @override
  String get captainCompensationsTitle => 'Risarcimenti di cancellazione';

  @override
  String get captainCompensationsEmpty =>
      'Ancora nessun compenso. Quando un commerciante cancella dopo l\'arrivo, il vostro compenso appare qui.';

  @override
  String get capStatePendingAck => 'In attesa di conferma del commerciante';

  @override
  String get capStateDisputed => 'Sotto la recensione di admin';

  @override
  String get capStateEscalated =>
      'In revisione di amministratore dopo la scadenza del commerciante superato';

  @override
  String get capStateOutstanding => 'Confermato — in attesa di raccolta';

  @override
  String get capStateExecuted => 'Esecuzione';

  @override
  String get capStateRejected => 'Rifiutato';

  @override
  String get capStateWaived => 'Merchant rinunciato';

  @override
  String get adminMpMerchant => 'Venditore';

  @override
  String get adminMpAcceptedDistance => 'Distanza accettata';

  @override
  String get adminMpArrivalDistance => 'Distanza di arrivo alla cancellazione';

  @override
  String get adminMpEvidenceOrder => 'Ordinanza';

  @override
  String get adminMpEvidenceAmount => 'Totale della penalità';

  @override
  String get adminMpEvidenceCaptainShare => 'Quota del corriere';

  @override
  String get adminMpEvidencePlatformShare => 'Quota della piattaforma';

  @override
  String get adminMpEvidenceReason => 'Motivo di cancellazione';

  @override
  String get adminMpEvidenceCreatedAt => 'Penalità registrata';

  @override
  String get adminMpEvidenceDeadline => 'Termine per la presentazione';

  @override
  String get adminMpEvidenceReminderAt => 'Mittente inviato a';

  @override
  String get adminMpEvidenceEscalatedAt => 'Escalation a';

  @override
  String get adminMpEvidenceNotifications => 'Notifiche inviate al mercante';

  @override
  String adminMpEvidenceDistanceKm(String value) {
    return '$value km';
  }

  @override
  String adminMpEvidenceDistanceM(String value) {
    return '$value m';
  }

  @override
  String get adminHandoffFollowups => 'Seguito del Handoff';

  @override
  String get handoffFollowupsEmpty => 'Niente ha bisogno di un follow-up';

  @override
  String get handoffFollowupsEmptyBody =>
      'Un reclamo, o un handoff un lato confermato e l\'altro sinistro per più di 24 ore, si presenta qui.';

  @override
  String get handoffFollowupOrder => 'Ordinanza';

  @override
  String get handoffFollowupResolve => 'Chiudi il follow-up';

  @override
  String get handoffFollowupResolveHint => 'Nota (opzionale)';

  @override
  String get handoffFollowupResolved => 'Di seguito chiuso';

  @override
  String get handoffStatePending => 'In attesa di entrambi i lati';

  @override
  String get handoffStateMerchantConfirmed =>
      'Negozio confermato, in attesa del corriere';

  @override
  String get handoffStateDriverConfirmed =>
      'Il corriere ha confermato, in attesa del negozio';

  @override
  String get handoffStateComplaint => 'Un reclamo è depositato';

  @override
  String get handoffComplaintFromDriver => 'Lamentela presentata dal corriere';

  @override
  String get handoffComplaintFromMerchant =>
      'La denuncia presentata dal negozio';

  @override
  String get handoffStateBothConfirmed => 'Entrambi confermati';

  @override
  String get handoffStateResolved => 'Chiuso';

  @override
  String get languagePhoneOption => 'Lingua del telefono';

  @override
  String get languageFirstRunTitle => 'Scegli la tua lingua';

  @override
  String get authSignInCancelled => 'L\'iscrizione e\' stata cancellata.';

  @override
  String get locationLatitudeLabel => 'Posizione (Lat)';

  @override
  String get locationLongitudeLabel => 'Posizione (Lng)';

  @override
  String get unitKilo => 'Chilo';

  @override
  String unitKilos(int count) {
    return '$count chilogrammi';
  }

  @override
  String get unitKiloAndQuarter => 'Kilo e un quarto';

  @override
  String get unitKiloAndHalf => 'Kilo e mezzo';

  @override
  String get unitThreeQuarterKilo => 'Tre quarti di un chilo';

  @override
  String unitGrams(int count) {
    return '$count grammi';
  }

  @override
  String unitForAmount(String amount) {
    return 'Per $amount EGP';
  }

  @override
  String get unitBundle => 'Fascio';

  @override
  String get unitOnePiece => 'Un pezzo';

  @override
  String unitPack(int count) {
    return 'Confezione di $count';
  }

  @override
  String get unitCarton => 'Scatola';

  @override
  String get unitLiter => 'Litro';

  @override
  String unitLiters(String count) {
    return '$count litri';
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
