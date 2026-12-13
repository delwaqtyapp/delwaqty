import 'package:delwaqty/l10n/app_localizations.dart';

/// Account types a customer can ask to become.
///
/// The order here is the order the doors are shown in, and `areaAdmin` is last
/// on purpose: the founder asked for the admin option after merchant and
/// captain, so it reads as the fourth door rather than the first.
enum WorkAccountType { driver, merchant, provider, areaAdmin }

extension WorkAccountTypeX on WorkAccountType {
  String get code => switch (this) {
    WorkAccountType.driver => 'driver',
    WorkAccountType.merchant => 'merchant',
    WorkAccountType.provider => 'provider',
    WorkAccountType.areaAdmin => 'area_admin',
  };

  /// National ID photo is mandatory for every door except services (525:183).
  bool get needsIdCard => switch (this) {
    WorkAccountType.provider => false,
    WorkAccountType.driver => true,
    WorkAccountType.merchant => true,
    WorkAccountType.areaAdmin => true,
  };

  String label(AppLocalizations l) => switch (this) {
    WorkAccountType.driver => l.workRequestTypeDriver,
    WorkAccountType.merchant => l.workRequestTypeMerchant,
    WorkAccountType.provider => l.workRequestTypeProvider,
    WorkAccountType.areaAdmin => l.workRequestTypeAreaAdmin,
  };
}

/// Service codes accepted by submit_work_request (migration 474).
///
/// Area admin takes none: 525:213 fixes `service = 'area_admin'` server-side and
/// submit_area_admin_request has no service argument.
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
