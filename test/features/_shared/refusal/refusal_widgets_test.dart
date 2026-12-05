import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/_shared/refusal/refusal_widgets.dart';

void main() {
  test('server codes become human sentences, never the raw code', () {
    for (final code in [
      'BUCKET_NOT_DECIDED',
      'WINDOW_NOT_DECIDED',
      'ARRIVAL_NOT_RECORDED',
      'DOOR_PHOTO_REQUIRED',
      'ABSENT_TOO_EARLY',
      'CALL_ATTEMPT_NOT_LOGGED',
      'TOO_FAR',
      'LOCATION_STALE',
      'ORDER_RETURNING',
      'UNAUTHENTICATED',
      'SOMETHING_NEW',
    ]) {
      final text = refusalErrorText(Exception('rpc failed: $code'));
      expect(text.contains(code), isFalse, reason: code);
      expect(text.isNotEmpty, isTrue);
    }
  });
}
