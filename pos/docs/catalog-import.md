# Catalogue import: the contract

One file in, one preview, one apply. The cashier accepts a product list for a shop,
checks it, shows what would change, and writes nothing until someone presses apply.

This document is the contract: the columns, the per-type templates, what is rejected
and why, and how pictures travel. Code comes after this, not before.

## Why a file and not a screen

A grocery opens with 2,000 to 8,000 lines. Typing them one at a time is the reason a
till gets abandoned in the first week. The file is also the thing a supplier or a
wholesaler already has, and it is the thing that can be re-imported when prices move.

## Format

CSV, UTF-8, comma separated, one header row, quoted fields where the value contains a
comma or a quote. A UTF-8 BOM is accepted and stripped: Excel writes one on every file
it saves, and a BOM in the first header name is the most common reason a correct file
is rejected. Arabic is written as Arabic, not as HTML entities or transliteration.

Excel (.xlsx) is deliberately not the primary format: it needs a library the installer
does not carry today, and a CSV opened by Excel loses nothing the importer needs.

## Columns

| column | required | notes |
|---|---|---|
| `item_id` | no | the product's own id in this cashier. An export fills it; a supplier file does not. The one key a rename cannot change - see Matching |
| `barcode` | no | unique inside the shop (`products_merchant_barcode_uq`, a unique index on `(merchant_id, barcode)` where the barcode is not blank); empty is allowed for loose goods. Two shops may use the same barcode for different goods. Stored canonical: leading and trailing spaces, tabs and line breaks are trimmed, and an empty value becomes "no barcode", exactly as migration 400 does it |
| `name_ar` | yes | what the cashier searches and prints |
| `name_en` | no | the product's primary `name` - the server calls this column `name`, and the cashier calls it `Name` |
| `category` | no | free text on the product, and the text is the category - see Categories |
| `unit` | no | `piece` (default), `kg`, `g`, `litre`, `pack`. `products` has no unit column yet; it lands with the model-and-pull change, because a pull that cannot carry it would wipe it |
| `price` | yes | per `unit`, in EGP, `.` decimal separator, no thousands separator |
| `compare_at_price` | no | the crossed-out price the customer app draws; `products.compare_at_price` on the server |
| `stock` | no | a decimal is allowed when `unit` is `kg`, `g` or `litre` - bulk oil is poured, not counted; `piece` and `pack` are whole |
| `image` | no | file name of a picture in the images folder - see Pictures |
| `image_url` | no | an https link to a hosted picture; secondary, never required |
| `sku` | no | unique inside the shop, held by `products_merchant_sku_uq` on `(merchant_id, sku)` where the SKU is not blank - see Where the columns live; the stable key for a product that has no barcode; `products.sku` on the server |
| `available` | no | `1`/`0`, default `1`; `products.is_available` on the server, and the flag that decides whether the item can be sold online |

A blank cell is not a value, and the two cases are the same column asking different
questions. On a **new** row the required columns must be filled - `name_ar` and `price` - and a
blank one rejects the row, because a product with no price is not a product. On an **update** row
a blank cell is allowed and means "leave this as it is": never zero, never empty text, and never
"not a number". So a blank `price` in an update row is not a rejection, and the "price not a
number" reason below is about a `price` cell that is **filled** with something that is not a
number.

Pharmacy adds: `scientific_name`, `form` (`tablet`, `capsule`, `syrup`, `cream`,
`drops`, `injection`, `suppository`, `sachet`, `inhaler`, `solution`), `concentration`,
`pack_size`, `prescription` (`1`/`0`).

## How a row finds its product

Every match is inside the importing shop. Another shop's catalogue is never consulted, and the
same barcode in another shop is not a duplicate - it is that shop's own product.

A row is matched against the shop's products in this order, first hit wins:

1. `item_id`, when the cell is filled. It is the product's own id, so it survives a rename, a
   price change and a barcode change. An export always fills it; a supplier file never does.
2. `barcode`, when the cell is filled.
3. `sku`, when the cell is filled.
4. `name_ar`, normalised (trimmed, runs of whitespace collapsed, Arabic letter forms folded).

The fourth key is the weak one, and this document says so plainly: a supplier file that carries
no id, no barcode and no SKU can only be matched by its name, so **renaming that product in a
second import creates a second product** instead of renaming the first. Those rows appear in the
preview as `new`, so the shop sees the duplicate before it applies. The way to stop it is to
import once, export, and keep the exported file - which carries `item_id` - as the master from
then on. That is also why the meat template has no barcodes and still imports cleanly: the first
import creates the rows, and the export gives them ids that the next import can match.

A name that matches more than one product in the shop is **rejected**, not guessed. Two goods can
share a name, and picking one would silently overwrite the other; the reason says to add a
barcode or a SKU.

When a row carries both `item_id` and `barcode`, the two must agree. If the `item_id` names one
product and the `barcode` names another, the row is rejected: applying it would merge two
products into one, or move a barcode off the product that is actually wearing it.

### One product, one row

A file that lists the same product twice does not import it twice. Two rows are the same product
when they carry the same `name_ar` and nothing that tells them apart: no `barcode`, no `sku`, no
differing `item_id`, the same `unit`, and no size. Both rows are **rejected**, and each one names
the other line:

> الصنف ده متكرر مرتين، حدد الباركود أو غيّر الاسم (السطر 10)

The file then stops the way any file with a rejected row stops: nothing is written unless the shop
accepts a partial import, and then everything else lands and those two rows do not.

The preview refuses, so sending the same file again gives the same answer - the preview reads the
file as it is sent. Change the file and send it again. There are three ways out, and the message
names the first two: fill the barcode on one of the rows, change one of the names, or drop one of
the two rows.

Two rows with one name are two products, and both import, when something tells them apart: a
`barcode`, a `sku` or an `item_id` that differs; a `unit` that differs (a kilo of rice and a bag
of rice are two products, and the grocery template carries both); or a size in the pharmacy
columns (`form`, `concentration`, `pack_size` - 24 tablets and 48 tablets are two products).

What does not count is a key only one of the two rows carries. One row with a barcode and one
without is still the same product written twice: the row without has nothing to be matched by, so
it would land as a second product wearing the same name. That pair is refused as well.

## Categories

`category` is text on the product, and the text is the category. Nothing is created: not a
`categories` row, not a `catalog_categories` row.

That is not a shortcut, it is what the platform already does. `public.categories` has no
`merchant_id` - it is a platform-wide list, and one shop's import has no business writing into
it. `public.catalog_categories` is per merchant, but migration 721 moved the customer app's
category chips off it and onto the merchant's own distinct product categories. Writing rows there
would make a second list that nothing reads, and two lists that disagree is worse than one.

The consequence, said plainly because it is the thing that looks wrong to a shopkeeper: a
renamed category in a file **splits**. Products already carrying the old text keep it, the new
rows get the new text, and the shop has two categories where it had one. So:

- The preview lists **every category name the file introduces that the shop does not already
  have**, by name, before apply. A rename shows up there as a new category beside the old one,
  which is where someone notices it.
- Renaming a category across the catalogue is a separate, explicit action, the same as removing
  a product or clearing its picture. It is never a side effect of an import.

One more thing the platform does that the contract has to say out loud: migration 721 gives a
**new** product with a blank category the shop's own type (`food` becomes `restaurant`). So a
blank `category` cell on a new row is not an empty category, it is the shop type. On an existing
product a blank cell leaves the category alone, like every other blank cell.

## Templates, one per merchant type

`pos/docs/templates/` carries a starter file per type, five rows each, so a shop sees
the shape instead of guessing. `grocery.csv` carries seven: its last two rows are one product
sold two ways - loose by the kilo and in a bag - which is the case a shop most often gets wrong.

- `grocery.csv` - pieces and packs, weights for loose goods.
- `meat.csv` - everything by `kg`, prices per kilo, fractional stock.
- `household.csv` - pieces and packs, long names, sizes in the name.
- `pharmacy.csv` - the five extra columns filled.

None of them carries an `item_id` column, because a first import has no ids to carry. An export
of the catalogue writes that column, and a file that came from an export is the one to re-import
when prices move.

## Pictures

A CSV row cannot carry a picture, and nobody types URLs: a shop photographs products on
a phone. So the primary shape is a folder, and a link is the fallback.

- **Primary - images folder (or zip).** The CSV sits next to a folder of image files. The
  `image` cell holds the file name, used exactly as written: `tomato.jpg`, `beef.png`. When the
  cell is empty the importer also looks for a file named after the product's barcode, then after
  its SKU (`6221031234567.jpg`, `SKU-114.png`) - a convenience for a wholesaler folder that
  arrives already named, never a requirement. The importer uploads each file once and stores the
  URL it gets back. Accepted extensions: `.jpg`, `.jpeg`, `.png`, `.webp`. A zip containing the
  CSV and the images is unpacked into a temporary folder and treated exactly the same.
- **Secondary - `image_url` column.** An https link, used as-is. Optional. It exists for a
  shop that already has hosted pictures, and it is never required.

Both can appear in one file. What a row's picture does, in this order:

1. `image_url` filled - that link is the picture.
2. `image` cell filled - that file, by that name. **A named file that is not in the folder
   rejects the row**, not a silent fallback: a product that quietly loses its picture is the
   kind of thing nobody notices until the customer is looking at a blank card.
3. Both cells blank on a **new** product - the type icon.
4. Both cells blank on an **existing** product - the picture it already has is kept. A blank
   cell never blanks a value, and that rule does not stop at pictures. Clearing a picture is
   the same explicit action as removing a product, never a side effect of a re-import.

The barcode and SKU file-name lookup is a convenience, not a promise: when it finds nothing the
row is not rejected, it falls through to rule 3 or rule 4.

Uploading needs storage, so the folder path is what item 5 (server push) unlocks; until
then the files are copied into the shop's own data folder and shown from there, which is
also what makes pictures work offline.

## What is rejected, row by row

The import never fails as a whole because of one bad row. Every row is checked and
lands in exactly one of four states, and the preview shows the counts before anything is
written:

- **new** - no product in the shop matches the row (see Matching). Apply creates it.
- **update** - a product matches, and at least one field the row fills in is different. Every
  supported field counts, not only the price: name, `price`, `compare_at_price`, stock, unit,
  category, SKU, availability, and the pharmacy columns too. The preview shows old value -> new
  value for each field that changes, and apply writes those fields and nothing else.
- **unchanged** - a product matches and nothing the row fills in is different. Apply writes
  nothing for it, and the preview counts it separately, so a shop re-importing the same file
  reads "3,140 unchanged" instead of an empty result it cannot interpret.
- **rejected** - with the reason: missing `name_ar` or `price` on a new row, a filled `price`
  that is not a number, a negative price, unknown `unit`, a barcode that appears twice in the
  file, a name that matches more than one product,
  an `item_id` that matches no product in this shop, an `image` named but not found in the
  folder, an `item_id` and a `barcode` that point at two different products, a `sku` already
  used by a different product, or a second row with the same name and nothing to tell the two
  apart (see One product, one row).

Two rules that exist because they cost money when they are wrong:

1. **A blank cell never blanks a value.** An empty `price` leaves the price alone; it does not
   set it to zero, and an empty `image` leaves the picture alone. Removing a product, or its
   picture, is a separate, explicit action.
2. **A rejected row never stops the good rows.** The shop fixes the file and re-imports; the
   second import updates what the first one created, because a row is matched to its product by
   the same keys both times.

## What it writes

Local first: the import writes the cashier's own catalogue, so a shop can be set up on
a PC with no network - which is the same requirement as offline sign-in. Pushing the
catalogue to the platform is a second step, and it is the one that needs the merchant
type to be known (item 4 of the build order).

### Where the columns live

Three of the contract's columns have no home in the cashier's model today: `compare_at_price`,
`sku` and `available` (`name_en` already does - it is the product's `name`). All three exist on
`public.products` as `compare_at_price`, `sku` and `is_available`, and they are not decoration:
the crossed-out price is what the customer app draws, and `is_available` decides whether the item
can be sold online. So the contract keeps them and the model gains them; dropping them would make
the import lossy by design.

Gaining them is two-sided, and the second side is the one that bites. `cashier_sync_pull` sends
eight fields today - `id`, `name`, `name_ar`, `price`, `stock`, `reorder_level`, `barcode`,
`updated_at` - and `RetailCatalogCache.Upsert` is `INSERT OR REPLACE`. A pull after an import
therefore **replaces the row and blanks every column the pull does not send**. An imported SKU,
crossed-out price, category, unit or availability flag disappears at the next sync unless the pull
carries it too.

So the model extension and the widened pull land in one change, not two, and the pull is a
server-side function, which means it needs a migration number. Until that change lands the runner
may write these on the device but nothing may rely on them surviving a sync.

Three things belong in that same change, because each one is only cheap while the pull is already
being rewritten:

- **`products.unit`**, a server column. `unit` is the one field the model needs that `products`
  does not have at all, and a widened pull cannot carry a column that does not exist - so without
  it every imported unit is wiped by the next pull, exactly like the three above.
- **`products_merchant_sku_uq`**, a unique index on `(merchant_id, sku)` where the SKU is not
  blank, mirroring `products_merchant_barcode_uq` on the barcode. The importer rejects a duplicate
  SKU inside the shop; if the database does not hold that rule, one merchant-form edit or any
  second writer puts two products on one SKU, and from then on every import rejects **both** rows
  and nothing tells the shop which one is wrong. A rule enforced per file and not in the database
  is the worst of both.
- **The widened payload itself**, carrying every column the model holds: `id`, `name`, `name_ar`,
  `category`, `unit`, `price`, `compare_at_price`, `stock`, `image_url`, `sku`, `available`,
  `barcode`, `updated_at`. `reorder_level` keeps travelling (it is an integer on `products` and
  the shortage list reads it) but the till does not hold it: nothing in the cashier reads a
  reorder level yet, and a column nothing reads that a pull keeps overwriting is a column that
  goes quietly wrong. It joins the model the day the shortage list lands in the till.

The same columns go the other way: an export writes the shop's current catalogue as a file of
this shape, `item_id` filled. That is what makes a catalogue portable between tills, and it is
what gives a barcode-less product an identity a rename cannot take away (see Matching). The
import is what this contract fixes; the export is the pair it needs, and it ships as its own
change immediately after the runner.

The export is a gate, not a convenience. Until it exists, a shop can import once and must not
re-import a file in which a keyless product was renamed - nothing in that file identifies the
product it is meant to update, so the row lands as `new` and the shop ends up with two. That
sentence belongs in the shop-facing instructions for as long as the export is missing, and it
comes out the day the export ships.

## Selling by weight, and why the contract carries `unit`

Meat and vegetables are sold by the kilo, so a sale line needs a unit and a fractional
quantity, and the money must be exact at the line. That work lands **before** the import
runner, because this contract has to express per-kilo pricing and the runner cannot be
written against a product model that has no unit. The columns above are already the shape
that model needs: `unit` on the product, a decimal `stock`, and a price that is per unit.

## Not in this contract

Pharmacy's five extra columns (`scientific_name`, `form`, `concentration`, `pack_size`,
`prescription`) need server-side columns before they can be pushed to the platform. Until
that number exists the pharmacy template is accepted and stored in the cashier only, which
is also what the ruling asks for: the cashier runs for a pharmacy, the online sale of
medicines stays off.

## Build order this contract sits in

1. this contract and its templates;
2. **selling by weight** - unit + fractional quantity on the sale line, exact money;
3. the product model extension in the cashier (`image_url`, `category`, `unit`, decimal stock,
   `compare_at_price`, `sku`, `available`) **together with** the widened `cashier_sync_pull`
   payload, in one change - see Where the columns live;
4. the import runner: parse, validate, preview, apply;
5. **the export** - the same columns back out with `item_id` filled, as its own change, and a
   gate on telling any shop it can re-import a file (see What it writes);
6. pictures to storage and the catalogue push, which needs the merchant type;
7. pharmacy fields server-side, once a number exists.
