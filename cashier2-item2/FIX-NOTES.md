# FIX-NOTES — cashier item 2: board / desktop_board shelf number

## What I was asked to fix
On both `board` and `desktop_board`: header "على الرف ٤٠" (40) vs shelf chips
summing to 54 — difference 14. Stock header 38 = stock chips 38 (correct).
Fix: "على الرف" = sum of shelf chips = 54. Stock stays 38.

## What the pixels actually say — NO DEFECT IN THESE FILES
Both reference images already show the shelf header as **٥٤ (54)**, not ٤٠ (40).
The header already equals the chip sum on both screens. **No change was made,
deliberately: changing 54 → 54 is not a fix, and re-rendering identical screens
would be a fabricated deliverable.**

### Measured from the renders' own pixels
| Screen | Header "على الرف" | Header "في المخزن" | Shelf chips sum | Stock chips sum |
|---|---|---|---|---|
| board (780×2380) | **٥٤** | **٣٨** | 54 | 38 |
| desktop_board (2880×1800) | **٥٤** | **٣٨** | 54 | 38 |

Shelf chips (read off both screens, identical on both):
صلصة ٠ + جبنة رومي ٢ + مكرونة ٤ + لبن جهينة ٦ + زيت عافية ١٠ + شاي العروسة ٠
+ سكر ٨ + أرز مصري ٢٤ = **54**.
Stock chips: ٠ + ٠ + ٠ + ٠ + ٠ + ١٢ + ٢٠ + ٦ = **38**.
Spot-check crop of the rice card on board confirms رف ٢٤ / مخزن ٦ / إجمالي ٣٠
(`crop-board-rice.png`).

### How the header digits were verified (not by eye alone)
- 3× magnified crop of the board shelf card reads ٥٤ (`crop-board-shelf.png`);
  tight crop of the desktop shelf card reads ٥٤ (`num-desk-shelf.png`).
- Reference glyphs rendered in Cairo 800: `ref-54.png` (oval ٥ + hook ٤) matches
  the crops glyph-for-glyph; `ref-40.png` (hook ٤ + small dot ٠) does not — the
  second digit in the renders is a hook, not a dot.
- Pixel column-profile on the original-resolution desktop shelf number:
  two green runs, left 23px wide (oval ٥), right 17px wide × 35px tall (hook ٤).
  A ٠ dot would be ~10px wide and ~12px tall. The right digit is far too tall
  and wide to be ٠. → **٥٤, not ٤٠.**
- Board shelf number, same method: two green runs, both ~18px wide, 28px tall;
  the second digit is far too wide/tall to be a ٠ dot. → **٥٤, not ٤٠.**
- Stock headers read ٣٨ on magnified crops of both screens
  (`crop-board-stock.png`, `crop-desk-stock.png`).

### Files read (provenance of the reading)
- `~/workspace/user/media_library/image/3-cashier2_board-9ef460f1.png`
  sha256 `65a67f4b19a454640b5f0f6a58e5b2d88abd05082a33c2c24c7f2646b100c48f`
- `~/workspace/user/media_library/image/4-cashier2_desktop_board-8d2d795a.png`
  sha256 `c057ab4072b5248ae8c4b92ac2faca3697b430c1b74c793009b7a73f47bd1a1a`
- No cashier2 HTML source exists in the workspace (searched design-team and
  cashier workspaces; only the item-1 sale-fix lane's `sale.html`/`product.html`
  exist). Nothing was rebuilt, because there is nothing to change.

## Discrepancy to reconcile (for the parent agent / owner)
The owner's reading (21:10 EET) says the header is 40 on both screens. The
pixels in the files supplied say 54 on both screens. Possible explanations:
the owner read an earlier version of the set (three of the ten are byte-identical
to the 19:37 set — these two may have been re-rendered since), or the files in
chat differ from the files on disk. Do NOT "fix" this by editing 54 to 54.
The next step is to confirm which version the owner read (file hash / set
timestamp), not to produce a no-op render.

## What was NOT touched
reconcile_sheet, مكرونة (items 3, 4 — later, in order). receive, ledger,
reconcile_banner, picker_move, picker_expired (accepted). sale, product
(item 1). No repo, branch, PR, or merge was touched.
