# Delivery pricing model — PR documentation for 1383

Owner decisions implemented (2026-12-12): F2 stored-fee semantics
(16:35), 15 binding in every offer including direct payment (16:36),
admin-panel-only pricing with merchant pricing authority removed
server-side (16:38), scoped admin pricing or Google automatic pricing
with a one-button mode toggle (16:40).

Decision Team decisions implemented (2026-12-12, comment 7657983148):
the road distance is fetched by the server itself and any client-sent
distance is ignored; the checkout fee is final and the price
agreement never raises the order total above the checkout total; the
safety window carries tolerances; the final automatic fee rounds to
a whole pound; the rules list is an admin read list.

## The one resolver

Every commerce delivery fee comes from
`resolve_delivery_fee(merchant, destination_lat, destination_lng)`.
`create_order` charges it, dispatch pays the stored fee (F2) with the
resolver only as the no-fee fallback, the merchant–captain price
agreement proposes it (manual) or finalizes the automatic price,
direct-payment quotes must equal it, and `merchants_public` displays
the per-shop base price from the same machinery. `merchants.delivery_fee`
is a mirror rewritten on every write; nothing prices from it.

## Manual mode — scoped rules and precedence

The traffic admin writes rules in `delivery_pricing_rules`:

- scope `shop`: one merchant.
- scope `region`: one `regions` row — governorate, markaz (center),
  city, district, village, area, new city. "Several centers / several
  governorates / several shops" is several rows.

One active rule per shop and per region. Precedence, most specific
first:

1. shop rule
2. deepest region rule on the destination chain
   (village/area > markaz/city/district > governorate)
3. admin default price (`platform_settings.manual_delivery_price_egp`)

Region scopes key on the **delivery destination** coordinates by
containment: the deepest boundary the destination is actually in,
then the parent walk. Lane decision, presented to the Decision Team:
the fee prices the trip to that place. Keying on the shop's place
instead is a one-function change (`_delivery_scoped_fee`).
`geo_region_for_point` is deliberately not used for pricing: it snaps
a point in a governorate gap to the nearest markaz and village (region
naming for assignment), which would price a destination outside that
markaz at the markaz rule. A destination in no boundary, or with
missing coordinates, takes the default price, never a nearest-region
price.

Every resolved fee is raised to a **minimum of 15 EGP** server-side,
including a rule written below 15. A missing default price raises
`DELIVERY_FEE_MISSING`; nothing records a silent zero.

## Automatic mode — server-fetched road distance, final checkout fee

```
fee = round(GREATEST(15, minimum_fee, base_fee + per_km * km))
```

- `base_fee`, `per_km`, `minimum_fee` come from the admin-edited
  `delivery_pricing` row `food_delivery` (admin RPC
  `admin_set_delivery_auto_rate` pins `minimum_fee` to 15 and refuses
  a negative `base_fee`/`per_km`). The final fee rounds to the
  nearest whole pound.
- `km` is the Google road distance the **server fetches itself**
  (`_google_road_km_state`, shop coordinates to destination): a
  24-hour cache (`delivery_distance_cache`, coordinates rounded to 5
  decimals, definer-only), a 15-minute negative cache for definitive
  failures, pending-response recovery, then a Distance Matrix call
  via `pg_net` using the Vault secret `google_maps_server_key`.
- **The confirmed fee is the ceiling.** Checkout quotes through
  `quote_delivery_fee`, which resolves the fee without sleeping for
  Google (a cold route enqueues the fetch and reports
  `is_final = false`; the client re-quotes until the distance
  settles), stores the quote for 10 minutes bound to customer +
  merchant + destination, and rate-limits per user (60 quotes and
  20 cold fetches per 5 minutes). `create_order` charges through
  `_delivery_charge_fee`: the lesser of the freshly resolved fee
  and the customer's live quote. A road response that lands
  between quote and order therefore can never raise the charged
  total above the confirmed one; a price drop between quote and
  order still reaches the customer. The raw resolver is not
  client-executable — preview goes through the bounded quote RPC
  only, so preview abuse can neither spend Google quota without
  bound nor hold database connections. A quote lives 10 minutes,
  so checkout re-quotes at the place-order tap: the fresh quote
  caps the charge at once, and if its fee moved, nothing is placed
  until the customer confirms the new total on screen.
- The server value is bounded by a safety window with tolerances:
  accepted when `road_km >= haversine - max(0.05 km, 1% of
  haversine)` and `road_km <= max(3 × haversine, haversine + 2 km)`;
  `haversine = 0` prices at the floored base. Outside the window the
  rejection is logged (`OUT_OF_WINDOW`) and the straight-line
  distance prices the trip.
- **Outage behavior:** if Google is unavailable at pricing time (no
  key, vault fault, HTTP failure or timeout, no route), the failure
  is written to `delivery_distance_failures` and the order is priced
  on the straight-line distance. An external outage never blocks a
  placed order, and the fallback is never silent. `pg_net` queue
  rows become visible to its worker only after the calling
  transaction commits, so a synchronous wait inside checkout can
  time out even when Google answers a moment later; the request id
  stays in the cache as pending and the next call for the same route
  recovers the completed response into the cache.
- The merchant–captain agreement confirms the checkout fee:
  `delivery_price_propose(order, p_price, p_road_km)` **ignores
  `p_price` and `p_road_km`** (kept in the signature for client
  compatibility), recomputes the server fee, and proposes the lesser
  of that fee and the stored checkout fee. `delivery_price_accept`
  caps the agreed fee at the stored checkout fee for every order
  stored at 15 or more. Neither step can raise the order total above
  the checkout total. Pre-1383 orders stored under 15 keep the legacy
  agreement path on the computed fee (F2). The `DISTANCE_REQUIRED` /
  `DISTANCE_OUT_OF_RANGE` refusal reasons are retired: there is no
  client distance left to refuse.
- Missing pricing row or missing coordinates raise
  `PRICING_UNAVAILABLE` on the charge path and write no order.
- **Operations step (owner):** automatic pricing needs the Google
  Maps server key in Supabase Vault under the name
  `google_maps_server_key`. The owner places the key in Vault by his
  own hand — never in chat, never in a file. Until the key is
  placed, automatic mode prices on the straight-line distance and
  logs `NO_KEY` per route; manual mode is unaffected.
- Tests drive checkout pricing through the `app.test_road_km` seam,
  honored only for `postgres`/`service_role` sessions; merchant and
  customer sessions cannot reach it. The seam forms are `<km>`
  (settled), `pending:<km>` (cold route: first call pending, next
  call recovers) and `zero` (definitive ZERO_RESULTS with negative
  caching), so the quote-then-charge pending-recovery path is
  proven in CI, not assumed.

The mode toggle is `admin_set_delivery_pricing` (706), surfaced as one
button on the admin delivery-pricing page. The manual default can no
longer be set under 15.

## Display semantics

`merchants_public.delivery_fee` shows the shop's base price: manual —
the scoped fee at the shop's own coordinates; automatic — the
distance-zero base `round(GREATEST(15, minimum_fee, base_fee))`. The
display path never calls Google; the road distance is settled at
checkout, where the exact final fee is charged.
Destination-scoped differences and the 673 multi-store +5 are known
only at checkout, where `create_order` charges the exact resolved fee.
A pricing-configuration fault degrades the display to the 15 floor
instead of breaking listings; charging still fails loud.

## F2 and the 15 minimum

An order priced before 1383 pays its captain the fee stored on the
order (a stored 10 pays 10). The 15 minimum binds every **new** offer:
checkout, price agreement, and direct-payment quotes (a quote must
equal the resolved fee; stored direct limits are bound to 15/15 and
cannot be set under 15).

## Merchant authority

Removed server-side, not hidden: the 673 guard trigger refuses direct
client writes of `merchants.delivery_fee`; the mirror trigger rewrites
the column on every write; `admin_save_merchant_delivery_policy`,
`admin_update_merchant_delivery_policy` and `update_my_storefront`
refuse a fee distinct from the resolved base price
(`DELIVERY_FEE_FIXED` / 42501); pricing rules are writable only
through admin RPCs gated by `SETTINGS_EDIT` at platform scope (RLS on,
no client policy), and the `food_delivery` row of `delivery_pricing`
— the automatic rate's charge source — refuses direct client writes
behind the same gate (guard trigger; server writes pass, other
service rows keep their editing path). The merchant also has no
distance authority: the
road distance comes from the server's own Google fetch, and the
distance cache and failure log are definer-only. Reading the rules
list (`admin_list_delivery_pricing_rules`) and the pricing config is
gated by `is_admin()`; writing stays behind the `SETTINGS_EDIT`
platform gate.
