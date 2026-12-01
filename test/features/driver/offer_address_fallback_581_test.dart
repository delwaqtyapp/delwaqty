import 'dart:convert';
import 'dart:io';

import 'package:delwaqty/features/driver/presentation/pages/driver_delivery_hub_page.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('an empty or blank masked address shows the fallback label', () {
    expect(offerAddressText('', 'F'), 'F');
    expect(offerAddressText('  ', 'F'), 'F');
    expect(offerAddressText('Maadi, Cairo', 'F'), 'Maadi, Cairo');
  });

  test('the fallback label exists in Arabic (primary) and English', () {
    final ar = jsonDecode(
      File('lib/l10n/app_ar.arb').readAsStringSync(),
    ) as Map<String, dynamic>;
    final en = jsonDecode(
      File('lib/l10n/app_en.arb').readAsStringSync(),
    ) as Map<String, dynamic>;
    expect(ar['offerAddressAfterAccept'], 'العنوان بيظهر بعد القبول');
    expect(en['offerAddressAfterAccept'], 'Address shown after you accept');
  });
}
