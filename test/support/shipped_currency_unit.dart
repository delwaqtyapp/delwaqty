/// The Arabic currency unit the app ships, written out here on purpose.
///
/// This is a literal in the tests, not a lookup of the app's own localization.
/// An expectation read from the same source as the value under test cannot be
/// wrong about the unit: `localizedCurrency()` would print whatever the arb
/// says, the assertion would read the same arb, and a wrong unit would pass.
/// So every test that has to name the unit in Arabic builds its string from
/// this constant, and a unit change is one edit here that every assertion
/// still compares against a string it can disagree with.
const String shippedArabicCurrencyUnit = 'جنيه';
