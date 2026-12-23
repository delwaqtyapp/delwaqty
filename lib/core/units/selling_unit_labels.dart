import 'package:delwaqty/core/units/selling_units.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The unit-label words of the current UI language, for
/// [defaultUnitLabel] and [moneyWeightPreview]. The pure unit math
/// stays language-free; this is the one place its display words are
/// bound to the app's localizations.
UnitLabelText unitLabelText(AppLocalizations l10n) {
  return UnitLabelText(
    kilo: l10n.unitKilo,
    kilos: (count) => l10n.unitKilos(count),
    kiloAndQuarter: l10n.unitKiloAndQuarter,
    kiloAndHalf: l10n.unitKiloAndHalf,
    threeQuarterKilo: l10n.unitThreeQuarterKilo,
    grams: (count) => l10n.unitGrams(count),
    forAmount: (amount) => l10n.unitForAmount(amount),
    bundle: l10n.unitBundle,
    onePiece: l10n.unitOnePiece,
    pack: (count) => l10n.unitPack(count),
    carton: l10n.unitCarton,
    liter: l10n.unitLiter,
    liters: (count) => l10n.unitLiters(count),
    approxKilo: (count) => l10n.unitApproxKilo(count),
    approxGrams: (count) => l10n.unitApproxGrams(count),
  );
}

/// Localized default label for a selling unit.
String sellingUnitLabel(AppLocalizations l10n, SellingUnitConfig unit) =>
    defaultUnitLabel(unit, unitLabelText(l10n));

/// Localized short weight display for a money conversion.
String sellingUnitMoneyPreview(
  AppLocalizations l10n,
  double amountEgp,
  double pricePerKilo,
) => moneyWeightPreview(amountEgp, pricePerKilo, unitLabelText(l10n));
