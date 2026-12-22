/// Flexible selling units — pure unit math, labels, and validation.
///
/// Source of truth: ~/workspace/delwaqty-selling-units/MARKET_STUDY.md.
/// Golden rule: every product has ONE base unit (usually price per kilo);
/// all other units convert from it. `products.price` is the price of ONE
/// base unit.
///
/// This file imports nothing but the pure-Dart money formatter (no Flutter,
/// no Riverpod, no Supabase) so it can be unit-tested anywhere, including on
/// CI without a device. UI and server code must call these helpers instead of
/// re-implementing the math — one implementation, one rounding rule.
///
/// Conventions:
/// - Money is [double] in EGP, rounded to 2 decimals for display/pricing.
/// - Weight is [int] grams. Money -> weight rounds to the nearest 10 g.
/// - [unitPrice] is the price of ONE unit of the given [SellingUnitConfig].
/// - [quantity] is the count of that unit (e.g. 2 x "نص كيلو").
library;

import 'package:delwaqty/core/utils/money_format.dart';

/// The kinds of selling unit a product can offer.
///
/// Mirrors the `unit_kind` values in migration 704 (`product_selling_units`).
enum SellingUnitKind {
  /// Base weight unit is the kilo; this row is one rung of the weight ladder
  /// (50 g .. 5 kg). `grams` is set, `pricePerBaseUnit` is per kilo.
  weight,

  /// Sold by a money amount (5 / 10 / 15 / 20 / 25 / 50 / 100 EGP).
  /// `amountEgp` is set; grams are derived from the per-kilo price.
  money,

  /// A bundle (ربطة): merchant sets a price, optionally an indicative
  /// weight. The app never computes bundle weight.
  bundle,

  /// One piece (وحدة واحدة). `fixedPriceEgp` may override the base price;
  /// `approxWeightGrams` is the declared weight for big items.
  piece,

  /// A pack of [itemCount] pieces (eggs: 6 / 10 / 30).
  pack,

  /// A carton (كرتونة بيض = 30 pieces). [itemCount] is 30.
  carton,

  /// A liter (oil / milk). Independent unit — no kilo conversion.
  /// `liters` is set, `pricePerBaseUnit` is per liter.
  liter,
}

/// One enabled selling-unit row for a product.
///
/// `id` is the `product_selling_units` row id (the only thing the client
/// sends to the server: `{"unit": {"unit_id": id}}` inside a create_order
/// item). Server validates the row belongs to the product.
class SellingUnitConfig {
  const SellingUnitConfig({
    required this.id,
    required this.kind,
    this.grams,
    this.amountEgp,
    this.itemCount,
    this.liters,
    this.fixedPriceEgp,
    this.approxWeightGrams,
    this.labelAr,
    this.isDefault = false,
  });

  final String id;
  final SellingUnitKind kind;

  /// Weight rows: grams in this unit (50 .. 5000).
  final int? grams;

  /// Money rows: the EGP amount of this unit (5 / 10 / 15 / 20 / 25 / 50 / 100).
  final double? amountEgp;

  /// Pack / carton rows: how many pieces this unit holds (6 / 10 / 30).
  final int? itemCount;

  /// Liter rows: how many liters this unit is (usually 1).
  final double? liters;

  /// Bundle / piece rows: merchant price for one unit. Null means "use the
  /// product's base price" (`products.price`).
  final double? fixedPriceEgp;

  /// Bundle / piece rows: indicative weight, for display only.
  /// Never used in pricing.
  final int? approxWeightGrams;

  /// Arabic label override (e.g. "ربطة كزبرة"). Null means the default
  /// label for the kind/value is used.
  final String? labelAr;

  /// The unit the picker selects by default for this product.
  final bool isDefault;
}

/// The weight ladder (grams), from the market study.
/// Includes 1250 g = "كيلو وربع" (the الوقية — open question 2, decided:
/// no separate "وقية" label, the ladder rung covers it).
const List<int> weightLadderGrams = <int>[
  50,
  100,
  125,
  250,
  500,
  750,
  1000,
  1250,
  1500,
  2000,
  3000,
  5000,
];

/// The money ladder (EGP), from the market study.
const List<double> moneyLadderEgp = <double>[5, 10, 15, 20, 25, 50, 100];

/// Default minimum money amount per product (EGP), from the study.
/// Merchant-changeable (`products.min_money_amount`).
const double defaultMinMoneyAmountEgp = 10;

/// The kinds that consume stock in grams (`products.stock_grams`).
const List<SellingUnitKind> gramStockKinds = <SellingUnitKind>[
  SellingUnitKind.weight,
  SellingUnitKind.money,
];

/// The kinds that consume stock in pieces (`products.stock_quantity`).
const List<SellingUnitKind> countStockKinds = <SellingUnitKind>[
  SellingUnitKind.bundle,
  SellingUnitKind.piece,
  SellingUnitKind.pack,
  SellingUnitKind.carton,
  SellingUnitKind.liter,
];

/// Round a money value to 2 decimals (EGP), half away from zero, on the
/// decimal it prints as. That is the rule the server's `round(numeric, 2)`
/// applies, so a price computed here and the price the server charges are the
/// same figure. `(value * 100).round() / 100` is not that rule: it multiplies
/// the binary double first, so `1.005 * 100` is `100.49999999999999` and 1.005
/// rounds down to 1.00 where the server rounds it up to 1.01.
double roundEgp(double value) => roundMoney(value);

/// Round a gram amount to the nearest 10 g (study rule for money -> weight).
/// Minimum 10 g — a money amount that converts to less than 10 g is still
/// 10 g (and the price is computed from those 10 g, so the customer never
/// pays less than the money amount for more weight than they bought).
int roundGramsToNearest10(double grams) {
  final int rounded = (grams / 10).round() * 10;
  return rounded < 10 ? 10 : rounded;
}

/// Convert a money amount into grams at a given price per kilo.
/// Example: 10 EGP at 200 EGP/kg -> 50 g.
int moneyToGrams(double amountEgp, double pricePerKilo) {
  if (pricePerKilo <= 0) return 0;
  if (amountEgp <= 0) return 0;
  return roundGramsToNearest10(amountEgp / pricePerKilo * 1000);
}

/// Price of one unit of [unit] at [pricePerBaseUnit] (the product's
/// `products.price` — price of ONE base unit).
///
/// - weight: price_per_kilo x grams / 1000.
/// - money: grams are derived first (see [moneyToGrams]), then priced as
///   weight — so the price is ≈ the amount (± rounding to the nearest
///   10 g, min 10 g floor); it can land slightly below or above the
///   amount in edge cases. The server (migration 705) is the pricing
///   authority.
/// - bundle / piece: merchant fixed price if set, else the base price.
/// - pack / carton: fixed price if set, else base price (the product's base
///   price IS the price of one pack/carton when the base unit is pack/carton).
/// - liter: price_per_liter x liters.
double unitPrice({
  required SellingUnitConfig unit,
  required double pricePerBaseUnit,
}) {
  switch (unit.kind) {
    case SellingUnitKind.weight:
      final int g = unit.grams ?? 0;
      return roundEgp(pricePerBaseUnit * g / 1000);
    case SellingUnitKind.money:
      final int g = moneyToGrams(unit.amountEgp ?? 0, pricePerBaseUnit);
      return roundEgp(pricePerBaseUnit * g / 1000);
    case SellingUnitKind.bundle:
    case SellingUnitKind.piece:
    case SellingUnitKind.pack:
    case SellingUnitKind.carton:
      return roundEgp(unit.fixedPriceEgp ?? pricePerBaseUnit);
    case SellingUnitKind.liter:
      return roundEgp(pricePerBaseUnit * (unit.liters ?? 1));
  }
}

/// Grams consumed from `stock_grams` by one unit of [unit].
/// Returns 0 for count-based units (they consume `stock_quantity`).
int gramsPerUnit({
  required SellingUnitConfig unit,
  required double pricePerBaseUnit,
}) {
  switch (unit.kind) {
    case SellingUnitKind.weight:
      return unit.grams ?? 0;
    case SellingUnitKind.money:
      return moneyToGrams(unit.amountEgp ?? 0, pricePerBaseUnit);
    case SellingUnitKind.bundle:
    case SellingUnitKind.piece:
    case SellingUnitKind.pack:
    case SellingUnitKind.carton:
    case SellingUnitKind.liter:
      return 0;
  }
}

/// Total price for [quantity] units of [unit].
double totalPrice({
  required SellingUnitConfig unit,
  required double pricePerBaseUnit,
  required int quantity,
}) => roundEgp(
  unitPrice(unit: unit, pricePerBaseUnit: pricePerBaseUnit) * quantity,
);

/// Whether [unit] is a valid row for a product whose base unit kind is
/// [baseUnitKind]. A money row is only valid on a weight-base product
/// (money converts to weight); a liter row only on a liter-base product.
bool isUnitValidForBase(SellingUnitKind unitKind, String baseUnitKind) {
  switch (baseUnitKind) {
    case 'weight':
      return unitKind == SellingUnitKind.weight ||
          unitKind == SellingUnitKind.money ||
          unitKind == SellingUnitKind.piece;
    case 'piece':
      return unitKind == SellingUnitKind.piece ||
          unitKind == SellingUnitKind.bundle ||
          unitKind == SellingUnitKind.pack;
    case 'liter':
      return unitKind == SellingUnitKind.liter;
    case 'carton':
      return unitKind == SellingUnitKind.carton ||
          unitKind == SellingUnitKind.pack ||
          unitKind == SellingUnitKind.piece;
    case 'bundle':
      return unitKind == SellingUnitKind.bundle ||
          unitKind == SellingUnitKind.piece;
    default:
      return false;
  }
}

/// Validate a [SellingUnitConfig] row. Returns an error string, or null if
/// the row is valid. Mirrors the 704 CHECK constraints so the client can
/// catch bad input before sending it.
String? validateUnit(SellingUnitConfig unit) {
  switch (unit.kind) {
    case SellingUnitKind.weight:
      if (unit.grams == null) return 'weight unit needs grams';
      if (!weightLadderGrams.contains(unit.grams)) {
        return 'grams must be one of the weight ladder rungs';
      }
      return null;
    case SellingUnitKind.money:
      if (unit.amountEgp == null) return 'money unit needs an amount';
      if (!moneyLadderEgp.contains(unit.amountEgp)) {
        return 'amount must be one of the money ladder values';
      }
      return null;
    case SellingUnitKind.bundle:
      if (unit.fixedPriceEgp == null || unit.fixedPriceEgp! <= 0) {
        return 'bundle needs a price';
      }
      return null;
    case SellingUnitKind.piece:
      return null;
    case SellingUnitKind.pack:
      if (unit.itemCount == null || unit.itemCount! <= 0) {
        return 'pack needs a piece count';
      }
      return null;
    case SellingUnitKind.carton:
      if (unit.itemCount != 30) return 'a carton is 30 eggs';
      return null;
    case SellingUnitKind.liter:
      if (unit.liters == null || unit.liters! <= 0) {
        return 'liter unit needs a volume';
      }
      return null;
  }
}

/// Display words for unit labels, supplied by the UI layer from the
/// app's localizations. This file stays pure Dart (no Flutter, no
/// l10n import), so the words arrive as data; [UnitLabelText.arabic]
/// carries the Arabic set the POS/server contexts already ship.
class UnitLabelText {
  const UnitLabelText({
    required this.kilo,
    required this.kilos,
    required this.kiloAndQuarter,
    required this.kiloAndHalf,
    required this.threeQuarterKilo,
    required this.grams,
    required this.forAmount,
    required this.bundle,
    required this.onePiece,
    required this.pack,
    required this.carton,
    required this.liter,
    required this.liters,
    required this.approxKilo,
    required this.approxGrams,
  });

  final String kilo;
  final String Function(int count) kilos;
  final String kiloAndQuarter;
  final String kiloAndHalf;
  final String threeQuarterKilo;
  final String Function(int count) grams;
  final String Function(String amount) forAmount;
  final String bundle;
  final String onePiece;
  final String Function(int count) pack;
  final String carton;
  final String liter;
  final String Function(String count) liters;
  final String Function(String count) approxKilo;
  final String Function(int count) approxGrams;

  static final UnitLabelText arabic = UnitLabelText(
    kilo: 'كيلو',
    kilos: (count) => '$count كيلو',
    kiloAndQuarter: 'كيلو وربع',
    kiloAndHalf: 'كيلو ونص',
    threeQuarterKilo: 'تلات أرباع كيلو',
    grams: (count) => '$count جرام',
    forAmount: (amount) => 'بـ $amount جنيه',
    bundle: 'ربطة',
    onePiece: 'وحدة واحدة',
    pack: (count) => 'عبوة $count',
    carton: 'كرتونة',
    liter: 'لتر',
    liters: (count) => '$count لتر',
    approxKilo: (count) => '≈ $count كيلو',
    approxGrams: (count) => '≈ $count جرام',
  );
}

/// Default label for a unit in the words of [text], used when
/// [SellingUnitConfig.labelAr] is not set. Display only — never used
/// in pricing or storage.
String defaultUnitLabel(SellingUnitConfig unit, UnitLabelText text) {
  final String? custom = unit.labelAr;
  if (custom != null && custom.isNotEmpty) return custom;
  switch (unit.kind) {
    case SellingUnitKind.weight:
      final int g = unit.grams ?? 0;
      if (g >= 1000 && g % 1000 == 0) {
        final int k = g ~/ 1000;
        return k == 1 ? text.kilo : text.kilos(k);
      }
      if (g == 1250) return text.kiloAndQuarter;
      if (g == 1500) return text.kiloAndHalf;
      if (g == 750) return text.threeQuarterKilo;
      return text.grams(g);
    case SellingUnitKind.money:
      return text.forAmount(formatMoney(unit.amountEgp));
    case SellingUnitKind.bundle:
      return text.bundle;
    case SellingUnitKind.piece:
      return text.onePiece;
    case SellingUnitKind.pack:
      return text.pack(unit.itemCount ?? 0);
    case SellingUnitKind.carton:
      return text.carton;
    case SellingUnitKind.liter:
      final double l = unit.liters ?? 1;
      return l == 1 ? text.liter : text.liters('$l');
  }
}

/// Default Arabic label for a unit, used when [SellingUnitConfig.labelAr]
/// is not set. Display only — never used in pricing or storage.
String defaultUnitLabelAr(SellingUnitConfig unit) =>
    defaultUnitLabel(unit, UnitLabelText.arabic);

/// Short weight display for a money conversion, e.g. "≈ 50 g" in the
/// words of [text]. Shown next to the money option before the customer
/// confirms.
String moneyWeightPreview(
  double amountEgp,
  double pricePerKilo,
  UnitLabelText text,
) {
  final int g = moneyToGrams(amountEgp, pricePerKilo);
  if (g >= 1000) {
    final double kg = g / 1000;
    return text.approxKilo(
      kg.toStringAsFixed(kg == kg.roundToDouble() ? 0 : 2),
    );
  }
  return text.approxGrams(g);
}

/// Short Arabic weight display for a money conversion, e.g. "≈ 50 جرام".
String moneyWeightPreviewAr(double amountEgp, double pricePerKilo) =>
    moneyWeightPreview(amountEgp, pricePerKilo, UnitLabelText.arabic);
