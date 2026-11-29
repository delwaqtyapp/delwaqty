import 'package:delwaqty/l10n/app_localizations.dart';

/// Account types a customer can ask to become.
enum WorkAccountType { driver, merchant, provider }

extension WorkAccountTypeX on WorkAccountType {
  String get code => switch (this) {
    WorkAccountType.driver => 'driver',
    WorkAccountType.merchant => 'merchant',
    WorkAccountType.provider => 'provider',
  };

  /// National ID photo is mandatory for captains and merchants only.
  bool get needsIdCard => this != WorkAccountType.provider;

  String label(AppLocalizations l) => switch (this) {
    WorkAccountType.driver => l.workRequestTypeDriver,
    WorkAccountType.merchant => l.workRequestTypeMerchant,
    WorkAccountType.provider => l.workRequestTypeProvider,
  };
}

/// Service codes accepted by submit_work_request (migration 474).
List<String> workServicesFor(WorkAccountType t) => switch (t) {
  WorkAccountType.driver => const ['motorcycle', 'tuk_tuk', 'tricycle', 'car'],
  WorkAccountType.merchant => const [
    'restaurant',
    'cafe',
    'bakery',
    'sweets',
    'grocery',
    'supermarket',
    'fashion',
    'electronics',
    'advertising',
    'general',
  ],
  WorkAccountType.provider => const [
    'plumbing',
    'electrical',
    'cleaning',
    'handyman',
    'carpentry',
    'ac_maintenance',
    'painting',
    'pest_control',
    'appliance_repair',
    'doctor',
    'clinic',
    'home_services',
    'other',
  ],
};

String workServiceLabel(AppLocalizations l, String code) => switch (code) {
  'motorcycle' => l.workSvcMotorcycle,
  'tuk_tuk' => l.workSvcTukTuk,
  'tricycle' => l.workSvcTricycle,
  'car' => l.workSvcCar,
  'restaurant' => l.workSvcRestaurant,
  'cafe' => l.workSvcCafe,
  'bakery' => l.workSvcBakery,
  'sweets' => l.workSvcSweets,
  'grocery' => l.workSvcGrocery,
  'supermarket' => l.workSvcSupermarket,
  'fashion' => l.workSvcFashion,
  'electronics' => l.workSvcElectronics,
  'general' => l.workSvcGeneral,
  'advertising' => l.workSvcAdvertising,
  'plumbing' => l.workSvcPlumbing,
  'electrical' => l.workSvcElectrical,
  'cleaning' => l.workSvcCleaning,
  'handyman' => l.workSvcHandyman,
  'carpentry' => l.workSvcCarpentry,
  'ac_maintenance' => l.workSvcAcMaintenance,
  'painting' => l.workSvcPainting,
  'pest_control' => l.workSvcPestControl,
  'appliance_repair' => l.workSvcApplianceRepair,
  'doctor' => l.workSvcDoctor,
  'clinic' => l.workSvcClinic,
  'home_services' => l.workSvcHomeServices,
  _ => l.workSvcOther,
};
