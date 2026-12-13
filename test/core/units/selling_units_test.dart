// Tests for lib/core/units/selling_units.dart (batch 0).
// Pure Dart — no Flutter, no app imports. Run: flutter test test/core/units/selling_units_test.dart
// The numbers below come straight from the market study:
//   - tomato example: 200 EGP/kg -> 10 EGP buys 50 g.
//   - cumin example: 5 EGP buys "a few grams" at a high per-kilo price.
//   - weight ladder rungs: 50/100/125/250/500/750/1000/1250/1500/2000/3000/5000 g.
//   - money ladder: 5/10/15/20/25/50/100 EGP.
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/units/selling_units.dart';

void main() {
  group('roundGramsToNearest10', () {
    test('rounds to nearest 10', () {
      expect(roundGramsToNearest10(47), 50);
      expect(roundGramsToNearest10(44), 40);
      expect(roundGramsToNearest10(55), 60);
    });
    test('never below 10 g', () {
      expect(roundGramsToNearest10(3), 10);
      expect(roundGramsToNearest10(0), 10);
    });
  });

  group('moneyToGrams', () {
    test('study example: 10 EGP at 200 EGP/kg is 50 g', () {
      expect(moneyToGrams(10, 200), 50);
    });
    test('5 EGP at 200 EGP/kg is 25 g -> rounds to 30 g', () {
      // 5 / 200 * 1000 = 25 g; nearest 10 g is 30 g (rounds up: 25 -> 30).
      expect(moneyToGrams(5, 200), 30);
    });
    test('zero price or zero amount gives 0', () {
      expect(moneyToGrams(10, 0), 0);
      expect(moneyToGrams(0, 200), 0);
    });
  });

  group('unitPrice', () {
    test('weight: half kilo at 200 EGP/kg is 100 EGP', () {
      const unit = SellingUnitConfig(
        id: 'u1',
        kind: SellingUnitKind.weight,
        grams: 500,
      );
      expect(unitPrice(unit: unit, pricePerBaseUnit: 200), 100);
    });
    test('weight: kilo-and-a-quarter at 80 EGP/kg is 100 EGP', () {
      const unit = SellingUnitConfig(
        id: 'u1',
        kind: SellingUnitKind.weight,
        grams: 1250,
      );
      expect(unitPrice(unit: unit, pricePerBaseUnit: 80), 100);
    });
    test('money: 10 EGP at 200 EGP/kg prices at ~10 EGP (50 g x 200)', () {
      const unit = SellingUnitConfig(
        id: 'u1',
        kind: SellingUnitKind.money,
        amountEgp: 10,
      );
      expect(unitPrice(unit: unit, pricePerBaseUnit: 200), 10);
    });
    test('money: 5 EGP at 200 EGP/kg prices at 6 EGP (30 g x 200)', () {
      // 5 EGP converts to 30 g (rounding); 30 g at 200 EGP/kg = 6 EGP.
      // The customer sees the 6 EGP price before confirming — never a
      // surprise at checkout.
      const unit = SellingUnitConfig(
        id: 'u1',
        kind: SellingUnitKind.money,
        amountEgp: 5,
      );
      expect(unitPrice(unit: unit, pricePerBaseUnit: 200), 6);
    });
    test('bundle: merchant price wins', () {
      const unit = SellingUnitConfig(
        id: 'u1',
        kind: SellingUnitKind.bundle,
        fixedPriceEgp: 7,
      );
      expect(unitPrice(unit: unit, pricePerBaseUnit: 200), 7);
    });
    test('piece: falls back to the base price', () {
      const unit = SellingUnitConfig(id: 'u1', kind: SellingUnitKind.piece);
      expect(unitPrice(unit: unit, pricePerBaseUnit: 45), 45);
    });
    test('liter: 1 liter at 90 EGP/liter is 90 EGP', () {
      const unit = SellingUnitConfig(
        id: 'u1',
        kind: SellingUnitKind.liter,
        liters: 1,
      );
      expect(unitPrice(unit: unit, pricePerBaseUnit: 90), 90);
    });
    test('carton: merchant price wins, else base price', () {
      const unit = SellingUnitConfig(
        id: 'u1',
        kind: SellingUnitKind.carton,
        itemCount: 30,
        fixedPriceEgp: 160,
      );
      expect(unitPrice(unit: unit, pricePerBaseUnit: 160), 160);
    });
  });

  group('totalPrice', () {
    test('3 x half kilo at 200 EGP/kg is 300 EGP', () {
      const unit = SellingUnitConfig(
        id: 'u1',
        kind: SellingUnitKind.weight,
        grams: 500,
      );
      expect(totalPrice(unit: unit, pricePerBaseUnit: 200, quantity: 3), 300);
    });
  });

  group('gramsPerUnit', () {
    test('weight returns its grams', () {
      const unit = SellingUnitConfig(
        id: 'u1',
        kind: SellingUnitKind.weight,
        grams: 250,
      );
      expect(gramsPerUnit(unit: unit, pricePerBaseUnit: 200), 250);
    });
    test('money returns converted grams', () {
      const unit = SellingUnitConfig(
        id: 'u1',
        kind: SellingUnitKind.money,
        amountEgp: 10,
      );
      expect(gramsPerUnit(unit: unit, pricePerBaseUnit: 200), 50);
    });
    test('count units return 0 (they use stock_quantity)', () {
      const unit = SellingUnitConfig(
        id: 'u1',
        kind: SellingUnitKind.bundle,
        fixedPriceEgp: 7,
      );
      expect(gramsPerUnit(unit: unit, pricePerBaseUnit: 200), 0);
    });
  });

  group('validateUnit', () {
    test('weight off the ladder is invalid', () {
      const unit = SellingUnitConfig(
        id: 'u1',
        kind: SellingUnitKind.weight,
        grams: 300,
      );
      expect(validateUnit(unit), isNotNull);
    });
    test('weight on the ladder is valid', () {
      const unit = SellingUnitConfig(
        id: 'u1',
        kind: SellingUnitKind.weight,
        grams: 1250,
      );
      expect(validateUnit(unit), isNull);
    });
    test('money off the ladder is invalid', () {
      const unit = SellingUnitConfig(
        id: 'u1',
        kind: SellingUnitKind.money,
        amountEgp: 7,
      );
      expect(validateUnit(unit), isNotNull);
    });
    test('bundle without a price is invalid', () {
      const unit = SellingUnitConfig(id: 'u1', kind: SellingUnitKind.bundle);
      expect(validateUnit(unit), isNotNull);
    });
    test('carton must be 30', () {
      const unit = SellingUnitConfig(
        id: 'u1',
        kind: SellingUnitKind.carton,
        itemCount: 12,
      );
      expect(validateUnit(unit), isNotNull);
    });
  });

  group('isUnitValidForBase', () {
    test('money only on weight-base products', () {
      expect(isUnitValidForBase(SellingUnitKind.money, 'weight'), isTrue);
      expect(isUnitValidForBase(SellingUnitKind.money, 'piece'), isFalse);
      expect(isUnitValidForBase(SellingUnitKind.money, 'liter'), isFalse);
    });
    test('liter only on liter-base products', () {
      expect(isUnitValidForBase(SellingUnitKind.liter, 'liter'), isTrue);
      expect(isUnitValidForBase(SellingUnitKind.liter, 'weight'), isFalse);
    });
  });

  group('defaultUnitLabelAr', () {
    test('1000 g is كيلو, 1250 g is كيلو وربع, 1500 g is كيلو ونص', () {
      expect(
        defaultUnitLabelAr(
          const SellingUnitConfig(
            id: 'u',
            kind: SellingUnitKind.weight,
            grams: 1000,
          ),
        ),
        'كيلو',
      );
      expect(
        defaultUnitLabelAr(
          const SellingUnitConfig(
            id: 'u',
            kind: SellingUnitKind.weight,
            grams: 1250,
          ),
        ),
        'كيلو وربع',
      );
      expect(
        defaultUnitLabelAr(
          const SellingUnitConfig(
            id: 'u',
            kind: SellingUnitKind.weight,
            grams: 1500,
          ),
        ),
        'كيلو ونص',
      );
    });
    test('money shows the amount', () {
      // Ruling 17:21 (his voice note) and 17:25 (per amount over uniform
      // decimals): a whole amount prints with no decimal point, an amount with
      // any fraction prints exactly two. This expectation encoded the padding
      // that ruling repeals, so it now asserts the whole form.
      expect(
        defaultUnitLabelAr(
          const SellingUnitConfig(
            id: 'u',
            kind: SellingUnitKind.money,
            amountEgp: 10,
          ),
        ),
        'بـ 10 جنيه',
      );
    });
    test('liters print without a trailing .0', () {
      expect(
        defaultUnitLabelAr(
          const SellingUnitConfig(
            id: 'u',
            kind: SellingUnitKind.liter,
            liters: 2,
          ),
        ),
        '2 لتر',
      );
      expect(
        defaultUnitLabelAr(
          const SellingUnitConfig(
            id: 'u',
            kind: SellingUnitKind.liter,
            liters: 1.5,
          ),
        ),
        '1.5 لتر',
      );
    });
    test('custom label wins', () {
      expect(
        defaultUnitLabelAr(
          const SellingUnitConfig(
            id: 'u',
            kind: SellingUnitKind.bundle,
            fixedPriceEgp: 7,
            labelAr: 'ربطة كزبرة',
          ),
        ),
        'ربطة كزبرة',
      );
    });
  });

  group('moneyWeightPreviewAr', () {
    test('10 EGP at 200 EGP/kg is ≈ 50 جرام', () {
      expect(moneyWeightPreviewAr(10, 200), '≈ 50 جرام');
    });
  });

  group('roundEgp', () {
    // The server rounds `numeric` with round(x, 2), halves away from zero on
    // the exact decimal. `(value * 100).round() / 100` multiplied the binary
    // double first - 1.005 * 100 is 100.49999999999999 - and rounded these down
    // by a piastre against the figure the server charges.
    test('a half piastre rounds up, the way the server rounds it', () {
      expect(roundEgp(1.005), 1.01);
      expect(roundEgp(0.145), 0.15);
      expect(roundEgp(9.995), 10);
      expect(roundEgp(-1.005), -1.01);
      expect(roundEgp(0.004), 0.0);
      expect(roundEgp(12.5), 12.5);
    });

    test('a price computed from a half lands on the server figure', () {
      // 0.58 EGP/kg for 250 g is 0.145 EGP, and the server stores 0.15.
      const unit = SellingUnitConfig(
        id: 'u1',
        kind: SellingUnitKind.weight,
        grams: 250,
      );
      expect(unitPrice(unit: unit, pricePerBaseUnit: 0.58), 0.15);
    });
  });
}
