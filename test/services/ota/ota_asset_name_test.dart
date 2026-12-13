import 'package:delwaqty/services/ota/ota_update_manager.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the names the publisher writes are accepted', () {
    expect(isSafeOtaAssetName('delwaqty-customer-1234.apk'), isTrue);
    expect(isSafeOtaAssetName('delwaqty-provider-9.apk'), isTrue);
  });

  test('a name that could leave the cache directory is refused', () {
    expect(isSafeOtaAssetName('../shared_prefs/x.apk'), isFalse);
    expect(isSafeOtaAssetName('a/b.apk'), isFalse);
    expect(isSafeOtaAssetName('..apk'), isFalse);
    expect(isSafeOtaAssetName('x..y.apk'), isFalse);
  });

  test('empty, non-apk or query-carrying names are refused', () {
    expect(isSafeOtaAssetName(''), isFalse);
    expect(isSafeOtaAssetName('app.zip'), isFalse);
    expect(isSafeOtaAssetName('app.apk?x=1'), isFalse);
  });
}
