# Untranslated-English probe: word list and accepted loanwords

This file exists so the next pass subtracts the same things and the counts stay
comparable. It is the method behind the "140 keys" figure - 141 before Wallet was
accepted as German, since the same probe no longer counts that key - not a permission
slip: a word left out of the probe is a word nobody counted.

## Probe

47 English UI words, matched as whole words inside an otherwise translated string:

Login, Password, Home, Cart, Photo, Wrong, Settings, Search, Profile, Cancel, Save,
Delete, Submit, Back, Next, Done, Skip, Close, Edit, Share, Notification, Account,
Order, Orders, Address, Name, Email, Phone, City, Street, Total, Price, Payment, Card,
Shop, Store, Menu, Rating, Review, Track, Tracking, History, Wallet, Balance, Coupon,
Offer, Status.

Placeholders (`{...}`) are stripped before matching. Keys whose value contains an
email address, the map credits (GeoNames, OCHA), or ICU plural syntax are skipped,
because a Latin word there is data rather than an untranslated label.

## Accepted loanwords, per language

Words below are treated as normal in that language and are not counted. Everything
else from the probe list counts.

- de: Name, Shop, Status, Menu, Coupon, Chat, Team, Bonus, App, Live, Premium, Online,
  Offline, Filter, Partner, Service, Design, System, Version, Test, Code, Link,
  Tracking, Card, Start, Job, Wallet (fixed by docs/l10n/GLOSSARY.md, not a loanword call)
- it: Email, Password, Account, Menu, Coupon, Chat, Team, Bonus, App, Live, Premium,
  Online, Offline, Filter, Partner, Service, Design, System, Version, Test, Code, Link,
  Shopping, Delivery, Home, Store
- pl: Email, Status, Menu, Bonus, Online, Offline, Filter, Partner, Service, Design,
  System, Version, Test, Code, Link, Chat, Team, App, Account, Trend
- ru, uk, ar: Email, Online, Offline, QR

The German list is the one to argue with. Profil and Bewertung are certainly right for
Profile and Review; Card, Link and Tracking are on the accepted list because German
product copy uses them, and a native reader may disagree case by case.

## Re-running it

Read `lib/l10n/app_en.arb` and the target locale, apply the probe with the accepted
list above, and count. The result is a floor: it only sees the 47 words, so "0
remaining" means none of these 47 survive, not that no English survives.
