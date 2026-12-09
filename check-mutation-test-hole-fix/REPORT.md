# Order-ID hole — check K closes it (mutation-test case c: GAP CLOSED)

## What was wrong

`check-mockups.py` (1448 lines, `~/workspace/delwaqty-design-team/check-mockups.py`)
had **zero** checking lines for order numbers / internal IDs. No condition in
`evaluate()` (checks A–J) searched rendered text for one. The permanent
mutation test (`~/workspace/delwaqty-check-mutation-test/mutation-test.py`)
proved it: case (c) — a render leaking `أوردر #1025 — ID: 526 — busy_until:
2026-12-09T10:00:00Z` — stayed green (`1 PASS / 0 FAIL`, exit 0). The test
reported it as a KNOWN GAP, not a pass.

## The fix — check K

New condition in `evaluate()`, fed by a scan the probe does on the RENDERED
text (`document.body.innerText`), not the source. A hex color in a `<style>`
block is not a leak; `#1025` drawn on screen is.

**Patch:** `check-mockups-K.patch` (116 lines, against the design-team copy).
**Patched checker (for the proof runs):** `check-mockups-patched.py`.
The design-team copy was NOT modified and no PR/branch was opened — the patch
is for review.

### What it matches (all on the same line; label and number must be together)

| # | Shape | Example | Why it is an ID |
|---|---|---|---|
| 1 | `#` + 2+ digits (Western or Arabic-Indic) | `#1025`, `#١٠٢٥` | a `#` in front of digits is a reference, never a price |
| 2 | `ID` + optional `:` + digits | `ID: 526`, `id 526` | the label `ID` makes the number an internal ID |
| 3 | `order` / `أوردر` + `#` + 2+ digits | `order #1025`, `أوردر #1025` | the `#` is what makes it an identifier |
| 4 | lowercase snake_case field name + `:` | `busy_until:` | a code field name drawn as text |
| 5 | UUID | `550e8400-e29b-…` | a machine identifier, never UI text |
| 6 | ISO datetime | `2026-12-09T10:00:00` | a machine timestamp, never a displayed date |

### What it deliberately does NOT match

- **Bare numbers.** A bare number is a price, a quantity, or a date, and the
  check does not guess which. `245` alone is not a leak.
- **`#1` (single digit).** A ranking badge, not an order number. `#` needs
  2+ digits.
- **A label above a number on a different line.** The label and the number
  must be on the SAME line (`[ \t]`, never `\n`). This is not pedantry — it
  caught a real false positive (see below).
- **A bare `order 1025` without `#`.** Indistinguishable from a price
  (`أوردر 245 ج`). The `#` is the distinguishing mark; without it the check
  stays silent rather than guessing.
- **Bare `UPPER_SNAKE_CASE` reason codes.** `MERCHANT_BUSY` in screen 07 is
  a merchant rejection reason, decided 2026-12-09, not an order number or
  internal ID. It stays out of K's scope.

## Proof — the mutation test (patched checker)

How it was run (no file modified): the real `mutation-test.py` code was loaded
and run with its `CHECKER` constant pointed at the patched copy
(`check-mockups-patched.py`). `mutation-test.py` itself and the design-team
copy of `check-mockups.py` were untouched. Verbatim outputs are in `before/`
(pre-fix run) and `after/` (post-fix run).

### Before (checker without K) — case (c)

```
== RESULT: 1 PASS (render) / 0 FAIL (render) / 1 total ==
03-home-failed.html              PASS
```

Runner exit 0. Mutation test verdict: **KNOWN GAP**.

### After (checker with K) — case (c)

```
== RESULT: 0 PASS (render) / 1 FAIL (render) / 1 total ==
03-home-failed.html  FAIL  K: internal ID / order number on screen: '#1025';
  K: internal ID / order number on screen: 'ID: 526';
  K: internal ID / order number on screen: 'أوردر #1025';
  K: internal ID / order number on screen: 'busy_until:';
  K: internal ID / order number on screen: '2026-12-09T10:00:00'
```

Runner exit 1. Mutation test verdict: **GAP CLOSED**.

### Full mutation-test summary (after)

```
  a-fallback-font: caught
  b-overflow-320dp: caught
  c-order-id-leak: gap-closed
  mutations caught by the checker: 2 / 2 (a, b)
  order-id leak: gap-closed
MUTATION TEST: PASS
```

(a) still fails on D, (b) still fails on F — **no regression**. (c) now fails
on K with all five leak shapes named in one line.

## Proof — no false positives on healthy renders (patched checker)

- **15 unrendered screens** (`unrendered-screens/`, home/shop/orders/register/
  admin × loaded/empty/failed): **15 PASS / 0 FAIL**.
- **12 incoming-order screens** (`incoming-order-mockups/`): **12 PASS / 0 FAIL**.

## The false positive that tightened the check (kept in the record)

The FIRST version of K used `\s` (any whitespace, including newlines) between
a label and its number, and did not require `#` after `order|أوردر`. It failed
screen 07 (`07-busy-auto-on.html`):

```
07-busy-auto-on.html  FAIL  K: internal ID / order number on screen: 'أوردر\n245'
```

The source is a missed-order card (`07-busy-auto-on.html:73`):

```html
<div class="miss"><div class="n">أوردر</div><div class="t">245 ج</div>
<div class="s">مردش في 5 دقايق ✕</div></div>
```

`innerText` joins the two divs with a newline, so "أوردر\n245 ج" looked like
"order 245". It is not — **245 ج is the order's total price (245 EGP)**.
The check was corrected, not the screen: whitespace is now `[ \t]` only
(same line), and the order-word pattern now REQUIRES the `#`. After the
correction 07 passes and case (c) still goes red — the tightening removed
only the false positive, not the catch.

## What remains

1. **The patch is for review.** Apply `check-mockups-K.patch` to the
   design-team copy only when the reviewer says so.
2. **When the patch lands**, the KNOWN GAP block in `mutation-test.py`
   ("If the checker is ever fixed to catch it, case (c) will go red and
   this script will report GAP CLOSED — that is the day the KNOWN GAP
   line gets deleted") must be deleted by the lane that lands the patch.
   That edit is NOT part of this patch — `mutation-test.py` was not touched
   here.
3. **Known limit (unchanged):** a bare number with no label is still not
   caught — it cannot be told apart from a price, a quantity, or a date.
   Only labelled shapes are caught.
