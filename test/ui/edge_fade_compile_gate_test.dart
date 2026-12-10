// Compile gate: importing these files makes `flutter test` compile every file the
// #1577/#1578/#1580 change touches, which is the only analyzer substitute available
// in this environment.
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/_shared/regions/presentation/widgets/region_browser.dart';
import 'package:delwaqty/features/admin/financial/presentation/pages/admin_payout_requests_page.dart';
import 'package:delwaqty/features/admin/financial/presentation/pages/admin_topup_requests_page.dart';
import 'package:delwaqty/features/admin/financial/presentation/pages/admin_withdrawal_requests_page.dart';
import 'package:delwaqty/features/admin/member_management/presentation/pages/member_operations_center.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_deliveries_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_orders_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_regions_management_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/platform_intelligence_dashboard.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/checkout_page.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/commerce_discovery_page.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/merchant_detail_page.dart';
import 'package:delwaqty/features/customer/home/presentation/pages/home_page.dart';
import 'package:delwaqty/features/customer/home_services/presentation/pages/service_booking_page.dart';
import 'package:delwaqty/features/customer/home_services/presentation/pages/service_providers_page.dart';
import 'package:delwaqty/features/customer/profile/presentation/pages/app_invitations_page.dart';
import 'package:delwaqty/features/customer/restaurant/presentation/pages/restaurant_detail_page.dart';
import 'package:delwaqty/features/customer/restaurant/presentation/pages/restaurant_menu_page.dart';
import 'package:delwaqty/features/customer/restaurant/presentation/pages/restaurant_offers_page.dart';
import 'package:delwaqty/features/customer/restaurant/presentation/pages/restaurant_reservation_page.dart';
import 'package:delwaqty/features/provider/merchant/presentation/pages/merchant_offers_page.dart';
import 'package:delwaqty/features/provider/merchant/presentation/pages/merchant_orders_page.dart';
import 'package:delwaqty/features/provider/merchant/presentation/pages/merchant_reservations_page.dart';
import 'package:delwaqty/shared/widgets/edge_fade.dart';
import 'package:delwaqty/shared/widgets/product_image_gallery.dart';
import 'package:delwaqty/core/utils/percent_format.dart';

void main() {
  test('the touched files compile', () {
    expect(EdgeFade, isNotNull);
    expect(formatPercent(0.25), '25%');
  });
}
