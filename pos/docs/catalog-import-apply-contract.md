# Catalogue import: what apply may assume

The runner (`pos/docs/catalog-import.md`, engine in #1390) shows a preview and then applies it. Between those two presses the catalogue can change, and the preview cannot know it. This document is the contract between the preview and the thing that writes: it says what apply re-reads, what it does when the catalogue moved, and what it must never do.

Two lanes asked for it independently, from opposite directions: the security review of #1390 asked what stops apply trusting a preview a client produced, and the till work asked what a second till or a second import does to a plan already on screen. The answer has to be one answer, and it belongs in writing before the sink that implements it.

## The preview is a snapshot, not a promise

Everything below follows from one sentence: **the plan is the merchant's intent, the catalogue is the truth.**

A preview is computed from the shop's catalogue at one instant. Between that instant and apply:

- a second till creates, renames or deletes a product;
- the merchant edits the same product in the merchant form;
- a sync pull lands rows the preview never saw (or removes rows it did);
- a second import runs, on the same shop, from another device;
- the merchant fixes one bad row in the file and re-previews, while an older plan is still open on another screen.

None of that is a fault. A till is offline-first and a shop is more than one person, so two writers is the normal case and apply has to be written for it.

## Apply re-reads

Apply re-reads every row's product from the catalogue at the moment it writes, by the same keys the preview matched on, in the same order: `item_id`, then `barcode`, then `sku`, then normalised `name_ar`.

It does not trust the preview's row state, its matched product id, or its old values. It trusts the preview's **intent**: which rows the merchant was shown, which fields each row fills in, and which rows were rejected.

The re-read is bounded by the shop, not by the file: loading the shop's products once per apply is expected, and a shop of a few thousand products is not a memory problem on the machine that holds the whole catalogue anyway.

## What each row can end as

The apply result uses these words, and only these. Every row of the file ends in exactly one of them.

| outcome | when |
|---|---|
| `created` | the preview said new, and no product matches the row's keys now. |
| `adopted` | the preview said new, but a product matches the row's keys **now**. Nothing is created. The row's filled fields are written to that product, and the result says it was adopted rather than created, so the shop is not told a product exists twice. |
| `updated` | the preview said update, the product is there, and the row's fields differ from it. |
| `updated_over_change` | as `updated`, but at least one of the row's fields had a value different from what the preview showed. The row still wins (it is the merchant's instruction), and the result names each field that moved and both values, so a change that happened in between is visible rather than silently overwritten. |
| `unchanged` | the product is there and nothing the row fills in differs from it now - including a row the preview called update whose change has already been made by someone else. |
| `skipped_deleted` | the preview said update, and the product is **gone**. Nothing is created in its place: the merchant asked to change a product, not to recreate it, and a recreated product loses the id the export depends on. |
| `skipped_rejected` | the row failed validation in the preview. |
| `skipped_not_accepted` | the file had a rejected row and the shop did not accept a partial import, so nothing was written. |

Two of these exist only because of the gap between preview and apply: `adopted` and `skipped_deleted`. They are the two ways a plan can name a product that is not the product it was written about, and both are reported rather than resolved.

## Rules apply must keep

1. **Never a weaker key.** If the preview matched a row by `item_id` and that product no longer carries the row's barcode, the row is `skipped_deleted`, not re-matched by name. Matching by a weaker key after a stronger one failed is how a row lands on a different product - the same defect the contract rejects at preview time when a name matches two products.
2. **Never a field the row did not fill.** A blank cell is not a value at apply time either. This does not change because the catalogue moved.
3. **One transaction, owned by the sink.** Either every row apply decided to write is written, or none is. A crash, a full disk or a dead battery leaves the catalogue as it was, and the shop re-runs the plan. Apply does not do half a plan and call it a result.
4. **Idempotent.** Applying the same plan twice ends in the same catalogue. The second run reports `unchanged` for everything it wrote the first time, and `updated_over_change` for anything a concurrent writer moved in between.
5. **No retry inside apply.** A failed apply is reported, not retried. A retry loop over a partial write is how a shop gets a product twice.
6. **Rejections still stop the write.** A plan with a rejected row writes nothing unless the shop accepted a partial import - and then the result names every skipped line and why. This is a preview decision the merchant made; apply does not re-litigate it.
7. **Pictures are copied before the rows are written.** A file copy that fails fails the whole apply. A row whose picture failed to copy is not a row with a different picture.

## What this contract does not cover

- **Two applies at once.** Two devices applying at the same instant can still interleave; the contract makes each apply atomic and re-reading, which narrows the window to the transaction, and says nothing about ordering between two applies. If that becomes real, it needs a per-shop apply lock, and that is its own change.
- **The push to the platform.** Local first, then the publish sweep for a created row: a product the import creates carries a `local-` id, which is the mark the sweep (`LocalDataAdoption.UnpublishedProducts`, run on every merchant launch) creates on the platform under the shop with every field the till holds, and the mark a full pull leaves alone until then. What the sweep cannot carry exactly - a fractional stock, a unit this build does not know - it refuses, and the row stays local and retries; it never publishes a guess. Publishing is what clears the created row's import override. An update to a product the platform already holds is still local-only: it records the fields it filled in as the row's import override, a pull re-applies those fields over the server's older values and keeps the row when the server does not return it or tombstones it, and pushing it (price/stock through the outbox ops that already exist) is the remaining step, with the same gap to answer for; that push is what clears the update's override. Until then the screens say which part is still on this device only.
- **The merchant's undo.** There is none. A plan applied twice with a changed file is two changes to the catalogue, and the record of what happened is the apply result.

## Where this is implemented

The engine in #1390 already separates preview from apply, and its `Apply` writes what the preview named. It becomes an implementation of this contract in the sink change, which is also where the local catalogue sink and its tests land: the tests are written against the outcomes above, not against the cache's shape.

That rework is deliberately **not** pushed onto #1390's branch while a verdict is in flight there. The engine's structure does not change; what changes is that `Apply` reads through the sink before it writes, and that its result speaks the vocabulary above.
