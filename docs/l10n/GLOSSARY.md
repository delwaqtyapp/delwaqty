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

## Register

The app addresses the customer in the formal voice. This is a property of
the locale, not a choice each translator makes. Every count below was taken
over that locale's whole ARB file, `lib/l10n/app_<locale>.arb`, which holds
all 4413 keys for the language. The ARB is the only source: the generated
`lib/l10n/app_localizations_<locale>.dart` beside it is derived from it, so a
count taken over the ARB is a count over the language.

- ru, uk: the formal plural, in `app_ru.arb` and `app_uk.arb`. `ты` and
  `ти` appear zero times as whole words, against 67 `вы` and 74 `ви`. Whole
  words is the claim that holds: as substrings they return 188 and 1500,
  because Ukrainian infinitives end in -ти.
- de: `Sie`, in `app_de.arb`. 937 occurrences, against 11 of `du`.
- pl: the formal register `app_pl.arb` already uses - `Twój` 40 times,
  `ty` once. Treat that one `ty` as a defect to fix, not a precedent.
- it: mixed, and split by context rather than by a rule. Dialog and action
  buttons are the imperative singular - `Conferma`, `Annulla`, `Salva`,
  `Elimina`, `Rifiuta`, `Chiudi`, `Modifica`, `Invia`, `Riprova`,
  `Condividi`, `Verifica`, `Accetta` - while screen and settings actions
  are often the infinitive (`Attivare`, `Sospendere`, `Creare`,
  `Sostituire`, `Uscire`, `Aprire`, about two dozen keys). A new Italian
  button follows the class it sits in. The address is separately open:
  the file has one `Lei` and one `tu`, too little to call.
- A button label takes the infinitive or the formal imperative, whichever
  the locale already uses for that verb: `Повторити`, `Ablehnen`.
- An error sentence addresses the user in the formal plural:
  `Щось пішло не так. Спробуйте ще раз.`
- A rewrite that changes vocabulary must not move the register. If a
  string can only be correct by changing voice, say so in the PR body.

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
