import 'dart:io';

import 'package:delwaqty/features/customer/home_services/domain/entities/pharmacy.dart';
import 'package:flutter_test/flutter_test.dart';

/// The founder's rule, written as a fact about the data (2026-12-19,
/// Telegram 185794803): a pharmacy in the customer app is a directory entry -
/// a name, an address, a map point and a phone to call. What the customer pays
/// and how the order is placed happen with the pharmacy, off the platform.
///
/// The vocabulary guard catches a catalogue that uses the words. This test
/// catches one that does not: a field added to the model is the catalogue,
/// whatever it is called. If this fails, the change is a product decision and
/// needs the founder's word, not a re-pin.
void main() {
  const modelPath =
      'lib/features/customer/home_services/domain/entities/pharmacy.dart';

  /// The source with comments stripped: prose may explain the rule, only code
  /// can break it.
  String code() {
    final raw = File(modelPath).readAsStringSync();
    return raw
        .split('\n')
        .map((line) => line.replaceFirst(RegExp(r'\s*//.*$'), ''))
        .join('\n');
  }

  group('Pharmacy is a directory entry, not a catalogue', () {
    test('the declared fields are exactly the directory entry', () {
      final declared = RegExp(
        r'^\s+final\s+[\w<>?]+\s+(\w+);',
        multiLine: true,
      ).allMatches(code()).map((m) => m.group(1)!).toSet();
      expect(
        declared,
        <String>{
          'id',
          'name',
          'address',
          'latitude',
          'longitude',
          'phone',
          'isOpen',
        },
        reason:
            'a field beyond the directory entry is a catalogue growing back',
      );
    });

    test('no commerce identifier appears in the model', () {
      final forbidden = RegExp(
        r'\b(price|prices|unitPrice|subtotal|total|cart|stock|quantity'
        r'|product|productId|productName|catalog|catalogue|checkout'
        r'|payment|paymentMethod|orderId|orderItems)\b',
      );
      final hits = forbidden.allMatches(code()).map((m) => m.group(0)!).toSet();
      expect(
        hits,
        isEmpty,
        reason: 'a pharmacy entry must not carry commerce fields: $hits',
      );
    });

    test('a server row carrying commerce columns does not surface them', () {
      final plain = Pharmacy.fromJson(<String, dynamic>{
        'id': 'p1',
        'name': 'صيدلية النور',
        'address': '١ شارع النيل',
        'latitude': 30.04,
        'longitude': 31.23,
        'phone': '01100000000',
        'is_open': true,
      });
      final withExtras = Pharmacy.fromJson(<String, dynamic>{
        'id': 'p1',
        'name': 'صيدلية النور',
        'address': '١ شارع النيل',
        'latitude': 30.04,
        'longitude': 31.23,
        'phone': '01100000000',
        'is_open': true,
        'price': 12.5,
        'product_id': 'x',
        'stock': 4,
        'cart': <dynamic>[],
      });

      expect(withExtras.id, plain.id);
      expect(withExtras.name, plain.name);
      expect(withExtras.phone, plain.phone);
      expect(withExtras.isOpen, plain.isOpen);
      // There is no accessor for the extra keys, by construction: the type is
      // the contract, and this line is what a future field would have to
      // change.
      expect(withExtras.latitude, plain.latitude);
    });

    test('a pharmacy without coordinates still parses, and says so', () {
      final noPin = Pharmacy.fromJson(<String, dynamic>{
        'id': 'p2',
        'name': 'صيدلية بلا إحداثيات',
        'phone': '01100000001',
        'is_open': false,
      });
      expect(noPin.hasLocation, isFalse);
      expect(noPin.phone, '01100000001');
      expect(noPin.isOpen, isFalse);

      final pinned = Pharmacy.fromJson(<String, dynamic>{
        'id': 'p3',
        'name': 'صيدلية',
        'latitude': 30.1,
        'longitude': 31.2,
      });
      expect(pinned.hasLocation, isTrue);
    });
  });
}
