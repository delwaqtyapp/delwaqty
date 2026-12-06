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
| `barcode` | no | unique inside the shop (`400_pos_barcode_uniqueness`); empty is allowed for loose goods |
| `name_ar` | yes | what the cashier searches and prints |
| `name_en` | no | |
| `category` | no | free text; creates the category on first use |
| `unit` | no | `piece` (default), `kg`, `g`, `litre`, `pack` |
| `price` | yes | per `unit`, in EGP, `.` decimal separator, no thousands separator |
| `compare_at_price` | no | the crossed-out price |
| `stock` | no | a decimal is allowed when `unit` is `kg` or `g` |
| `image` | no | file name of a picture in the images folder, named by barcode or SKU - see Pictures |
| `image_url` | no | an https link to a hosted picture; secondary, never required |
| `sku` | no | |
| `available` | no | `1`/`0`, default `1` |

Pharmacy adds: `scientific_name`, `form` (`tablet`, `capsule`, `syrup`, `cream`,
`drops`, `injection`, `suppository`, `sachet`), `concentration`, `pack_size`,
`prescription` (`1`/`0`).

## Templates, one per merchant type

`pos/docs/templates/` carries a starter file per type, five rows each, so a shop sees
the shape instead of guessing:

- `grocery.csv` - pieces and packs, weights for loose goods.
- `meat.csv` - everything by `kg`, prices per kilo, fractional stock.
- `household.csv` - pieces and packs, long names, sizes in the name.
- `pharmacy.csv` - the five extra columns filled.

## Pictures

A CSV row cannot carry a picture, and nobody types URLs: a shop photographs products on
a phone. So the primary shape is a folder, and a link is the fallback.

- **Primary - images folder (or zip).** The CSV sits next to a folder of image files named
  by the product's barcode, or by its SKU when it has no barcode: `6221031234567.jpg`,
  `SKU-114.png`. The importer matches by name, uploads each file once, and stores the URL
  it gets back. Accepted extensions: `.jpg`, `.jpeg`, `.png`, `.webp`. A zip containing
  the CSV and the images is unpacked into a temporary folder and treated exactly the same.
- **Secondary - `image_url` column.** An https link, used as-is. Optional. It exists for a
  shop that already has hosted pictures, and it is never required.

Both can appear in one file: a row with an `image_url` uses it, a row with an `image`
file name uses the folder, a row with neither gets the type icon. A named file that is not
in the folder is a **rejected** row, not a silent fallback: a product that quietly loses its
picture is the kind of thing nobody notices until the customer is looking at a blank card.

Uploading needs storage, so the folder path is what item 5 (server push) unlocks; until
then the files are copied into the shop's own data folder and shown from there, which is
also what makes pictures work offline.

## What is rejected, row by row

The import never fails as a whole because of one bad row. Every row is checked and
lands in one of three states, and the preview shows the counts before anything is
written:

- **new** - the barcode (or the `name_ar` when there is no barcode) does not exist.
- **update** - it exists; the row would change the price, the name, the stock or the
  picture. The preview shows old value -> new value for each changed field.
- **rejected** - with the reason: missing `name_ar`, price not a number, negative
  price, unknown `unit`, duplicate barcode inside the file, image named but not found
  in the folder, or a barcode that belongs to a different shop.

Two rules that exist because they cost money when they are wrong:

1. **A blank cell never blanks a value.** An empty `price` leaves the price alone; it
   does not set it to zero. Removing a product is a separate, explicit action.
2. **A rejected row never stops the good rows.** The shop fixes the file and re-imports;
   the second import updates what the first one created, because matching is by barcode.

## What it writes

Local first: the import writes the cashier's own catalogue, so a shop can be set up on
a PC with no network - which is the same requirement as offline sign-in. Pushing the
catalogue to the platform is a second step, and it is the one that needs the merchant
type to be known (item 4 of the build order).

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
3. the product model extension in the cashier (`image_url`, `category`, `unit`, decimal stock);
4. the import runner: parse, validate, preview, apply;
5. pictures to storage and the catalogue push, which needs the merchant type;
6. pharmacy fields server-side, once a number exists.
