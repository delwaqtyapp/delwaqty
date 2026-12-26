import 'package:delwaqty/l10n/app_localizations.dart';

/// Account types a customer can ask to become. The order is the order the page
/// draws them in, and the owner asked for the area-admin option to come LAST,
/// after merchant and captain, so it stays at the end of this enum.
enum WorkAccountType { driver, merchant, provider, areaAdmin }

extension WorkAccountTypeX on WorkAccountType {
  String get code => switch (this) {
    WorkAccountType.driver => 'driver',
    WorkAccountType.merchant => 'merchant',
    WorkAccountType.provider => 'provider',
    WorkAccountType.areaAdmin => 'area_admin',
  };

  /// National ID photo is mandatory for captains, merchants and area admins.
  bool get needsIdCard => this != WorkAccountType.provider;

  /// Area admin is a region, not a service: submit_area_admin_request hardcodes
  /// service to 'area_admin' and takes the region instead.
  bool get needsService => this != WorkAccountType.areaAdmin;

  String label(AppLocalizations l) => switch (this) {
    WorkAccountType.driver => l.workRequestTypeDriver,
    WorkAccountType.merchant => l.workRequestTypeMerchant,
    WorkAccountType.provider => l.workRequestTypeProvider,
    WorkAccountType.areaAdmin => l.workRequestTypeAreaAdmin,
  };
}

/// Service codes accepted by submit_work_request (migration 474). Area admin has
/// none: its service column is filled by the database, not chosen here.
List<String> workServicesFor(WorkAccountType t) => switch (t) {
  WorkAccountType.areaAdmin => const [],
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
