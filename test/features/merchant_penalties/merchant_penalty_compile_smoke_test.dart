import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/admin/sanctions/presentation/pages/admin_sanctions_page.dart';
import 'package:delwaqty/features/provider/financial/financial_module.dart';
import 'package:delwaqty/features/provider/financial/presentation/pages/financial_center_page.dart';

/// Compile smoke: the host files edited to wire the fine surfaces must
/// build with the new routes/entry points. Behaviour lives in
/// merchant_penalty_widgets_test.dart.
///
/// `admin_module.dart` and `driver_earnings_page.dart` are not imported
/// here: the admin module graph is too large to compile in the shared
/// VM, and the earnings page needs build_runner output that only CI
/// generates. Their edits are additive lines mirroring adjacent code;
/// CI compiles both.
void main() {
  test('fine wiring host files compile', () {
    expect(const FinancialCenterPage(), isNotNull);
    expect(const AdminSanctionsPage(), isNotNull);
    expect(FinancialModule().id, 'provider-financial');
  });
}
