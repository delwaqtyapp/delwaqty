# Delwaqty localization glossary (dynamic languages)

Founder order 2026-12-17: the app language is dynamic from the phone
language; there is no announced default. Languages: Arabic (ar),
English (en), Russian (ru), German (de), Ukrainian (uk), Italian
(it), Polish (pl). This glossary fixes the terms every translation
must use, so money and role words never drift between screens.

## Fixed terms

| Concept | ar | en | ru | de | uk | it | pl |
|---|---|---|---|---|---|---|---|
| Captain (courier) | كابتن | Captain | курьер | Kurier | кур'єр | corriere | kurier |
| Merchant | تاجر | Merchant | продавец | Händler | продавець | venditore | sprzedawca |
| Wallet | محفظة | Wallet | кошелёк | Wallet | гаманець | portafoglio | portfel |
| Commission | عمولة | Commission | комиссия | Provision | комісія | commissione | prowizja |
| Settlement | تسوية | Settlement | расчёт | Abrechnung | розрахунок | liquidazione | rozliczenie |
| Delivery fee | أجرة التوصيل | Delivery fee | стоимость доставки | Liefergebühr | вартість доставки | costo di consegna | opłata za dostawę |
| Cash on delivery | الدفع عند الاستلام | Cash on delivery | оплата при получении | Barzahlung bei Lieferung | оплата готівкою при отриманні | pagamento alla consegna | płatność przy odbiorze |
| Top-up | شحن | Top-up | пополнение | Aufladung | поповнення | ricarica | doładowanie |
| Order | طلب | Order | заказ | Bestellung | замовлення | ordine | zamówienie |

Rules that follow from the table:

- "Captain" is the courier role. Translations use the courier word,
  never a military or ship captain word.
- "Order" is a customer order (ru заказ, never приказ).
- Commission is a fee (de Provision, pl prowizja), never a committee
  (de Kommission / pl komisja are forbidden for this concept).
- The brand stays **Delwaqty** in every language, including inside
  app names (Delwaqty Merchant, Delwaqty Delivery, Delwaqty Admin).
  The Arabic app name دلوقتي stays Arabic-script only in Arabic.
- Currency is the ISO code **EGP** in every new language, in the
  currency symbol and in amount formats (`For {amount} EGP`). Full
  sentences may spell the pound out through normal translation, but
  the code itself never changes.
- Selling-unit labels use short measure abbreviations where grammar
  would otherwise need plural agreement the message does not carry:
  kg / г / л style forms (`{count} кг`, `{count} г`, `{count} л`).
  A bundle (ربطة) is a bunch: ru/uk пучок, de Bündel, it fascio,
  pl pęczek.

## Plural paradigms (CLDR)

The eight ICU plural messages carry these categories:

- ru, uk, pl: `one`, `few`, `many`, `other` (plus `=0`/`=1` where
  the English source has them).
- de, it: `one`, `other`.
- ar: `zero`, `one`, `two`, `few`, `many`, `other`.
- en: `one`, `other`.

## How the translations were produced

Locally only: Argos Translate models (en->ru/de/uk/it/pl) ran on the
build machine; repository text never left the device. Placeholders
and ICU structure were protected from the model and restored after.
Core UI vocabulary and the terms above were then fixed by hand, and
every file passed the independent QA checker (key completeness,
placeholder match, plural categories, script/English leaks) before
commit. Machine translation is a draft, not a native review: the
sensitive money/auth keys are listed in
`docs/l10n/SENSITIVE-KEYS-REVIEW.md` for human review before any
general launch decision.
