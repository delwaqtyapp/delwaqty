# FIX-NOTES — cashier item 3: reconcile_sheet button label

## What I was asked to fix
Row "أرز مصري ١ كجم": "إجمالي الكاشير ٣٠" and "المخزن القديم ٠". The filled
button read "الرقم الصح ٠" — a judgment, not an effect. Both numbers are
already on the row, so the shape is a correction entry. Missing: the label
must declare its EFFECT — it writes a correction entry carrying BOTH numbers
(the rejected one and the chosen one), with who and when, and does NOT write
over the ledger (append-only).

## What changed (the fix only)
The filled button on all three rows now has two lines:
- main line (kept): "الرقم الصح ٠" / "الرقم الصح ٣٠" / "الرقم الصح ١٢"
- sub-line (new): "قيد تصحيح بالرقمين · باسمك ووقته · مش فوق الليدجر"

That states all four elements: correction entry, both numbers, who and when,
not over the ledger. The outline button "إجمالي الكاشير صح" stretches to the
same height (flex stretch) so the pair stays even. Row numbers unchanged:
30/0, 12/30, 2/12. Nothing else on the screen changed.

## Verification (from the render's own pixels)
- Render: `reconcile-fixed.png`, 780x2170 px (390x1085 dp @2x), Chrome
  headless, 2026-12-09 21:43 EET. sha256
  `4dd85aa9eead07facf4db314a39c5398b65d7ab802226918b61b584771234425`.
- Crop `verify-row1-buttons.png`: the rice-row label reads "الرقم الصح ٠"
  with the full sub-line legible on two lines; chips read "إجمالي الكاشير ٣٠"
  and "المخزن القديم ٠" — unchanged.
- Measured button height ~61 dp (reference ~36 dp); rows ~166 dp apart
  (reference ~118 dp). The taller button is the fix itself, not a defect.
- All Arabic-Indic digits render as numbers (no tofu) — Cairo system font.

## Fidelity notes (honest deltas vs the reference)
- The render is +241 dp taller than the reference (1085 vs 844 dp):
  ~75 dp is the fix (taller buttons), the rest is rebuild spacing —
  sheet top 456 dp vs 378 dp, explanation 3 lines vs 2, rows looser.
  The sheet is scrollable in the real app, so the extra height is
  legitimate; it is recorded here, not hidden.
- The reference purple measures deeper (~#5030B0–#6040C0) than the
  #5B3DF0 used on the sale screen, so the filled buttons, header button,
  avatar and active tab here use a deeper gradient (#6B42D0 → #5433B8).
- Source: the original cashier2 HTML mockup is not in the workspace.
  `reconcile.html` is a faithful rebuild from the reference PNG, not the
  original file. Same layout, text, colors, Cairo font; the fix only.

## Screens passed (glyph/label rule only): 1 of 1
- reconcile_sheet: fixed and re-rendered.

## What needs the project owner
- The outline button "إجمالي الكاشير صح" has the same judgment-only
  shape: choosing it also implies a correction (the old stock number is
  the rejected one), but its effect is equally undeclared. The brief
  covered "الرقم الصح" only, so I did NOT change it. If the owner wants
  the same treatment there, it is a one-line follow-up.
- This is an HTML mockup, not Flutter proof. The label wording still
  needs the owner's eye: "باسمك ووقته" assumes the entry records the
  cashier and the time — if the app records something else (e.g. device
  or shift), the sub-line needs one word changed.

## Not touched
مكرونة (item 4 — next, in order); board/desktop_board (item 2 — closed,
no defect); receive, ledger, reconcile_banner, picker_move,
picker_expired (accepted); sale, product (item 1 — done). No repo,
branch, PR or merge touched.
