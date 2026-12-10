# Resending a refused sync operation

Status: design note. Nothing in here is built except where it says so.

## 1. The state today, from the code

- A refusal marks the outbox row: `MarkRejected` writes `rejected_at`, `rejected_reason`,
  `rejected_seq` and `rejected_kind` (`Delwaqty.Pos.Core/Sync/OutboxStore.cs:384-418`).
- Every flush filters the row out: `Pending()` is `WHERE synced = 0 AND rejected_at IS NULL`
  (`OutboxStore.cs:174`), and the same filter sits in the backlog count (`:373`) and in the
  check the close path uses (`:230`).
- Nothing clears the mark. There is no `ClearRejection`, no resend, and the only statement
  anywhere that deletes a rejected row is in a test (`PushRejectionTests.cs:177`). A refused
  sale is a one-way door: it cannot land, cannot be retried, cannot be deleted, and cannot be
  cleared. The cashier's only route is to retype the invoice, which is a new op id, which is
  exactly the duplicate-sale path the idempotency-first fix closed.
- The close does not look at refused ops before it closes. `CloseShift_Click`
  (`Delwaqty.Pos.Wpf/MainWindow.xaml.cs:843-878`) computes the close from the local records,
  enqueues it, and only afterwards appends a count line to the result text. The local total
  counts sales the server never received; `cashier_daily_close` sums only server sales. So the
  till prints a total the server does not have and says so in one line under it.

## 2. The fact that decides the shape

The till cannot observe a server rollback. A rollback changes the server and sends the till
nothing, so the next push of the same op is answered exactly as before: a server that was
rolled back and a server that was not look identical from the till.

An automatic resend therefore has only two policies, and both are bad:

- guess that the server changed - a timer, a retry count, a new deploy - and resend then: the
  till would be asserting a fact it cannot see;
- resend regardless: which turns one stuck sale into a duplicate-booking machine with a clock
  on it, because the refusal that stopped it is the only thing that stopped it.

So the resend is manual, per operation, pressed by the cashier, and it makes one promise:
"try this one again now". It cannot promise "the cause is gone", because the till cannot know
that.

## 3. What the cashier is asserting, and what sits beside it

The button asserts what the cashier knows, not what the till cannot: he fixed the cause and
wants this operation tried again. Next to it the panel shows the cause from the refusal
record - the code, the line it named, and when it was refused - so the assertion and the
evidence are read together.

Two promises, and the panel must say which it is making:

- "resend after the server was rolled back" implies the till detected the rollback. It cannot.
  Do not ship this wording.
- "resend this operation" is what the mechanism does: same op id, one attempt, the answer shown
  to the cashier. Ship this one.

The refusal record stays visible after a resend attempt, with the new outcome appended, so the
history of what was tried is not erased by trying again.

## 4. Why a resend is safe at all

Because the op id does not change. A resend re-queues the same row, so the server sees the same
idempotency key, and a sale that already landed is answered duplicate with its `sale_id` and
books nothing. That is the whole safety argument, and it rests on the idempotency check running
before any line is judged. Without that ordering a resend of a sale carrying a refused line
would be refused again; with it, the replay is answered as booked and the queue clears.

The proof shape is a double resend: same operation id, sent twice, the second returns
already-booked, nothing is booked twice, stock moves once and money moves once. The proof has
to assert those counts, not only the response, because a second row is the failure the response
hides.

### What a replay does not carry back

The idempotency check sits above the line guards (1080), and when it finds the sale it answers
`ok, duplicate, sale_id` and nothing else. The booking answer carries more than that: `total`,
`repriced`, `client_priced` and `commission_missing`. The till reads every one of those only
when it is present, so a replay that replaces a lost booking answer leaves all four unread:

- the server's approved total, so `AdjustedTotals` never fires and the journal keeps the till's
  figure where the server clamped a discount or repriced a line;
- the repriced and client-priced counts, so the cashier is not told the server changed a price;
- `commission_missing`, so a sale the server booked without a commission rule stays invisible.

A replay happens exactly when the first answer was lost, which is exactly when those numbers are
the only chance the till has to learn them. So the replay is safe for the ledger - nothing is
booked twice - and it is not yet a reconciliation: the queue clears and the journal does not
follow the server.

Two shapes fix it, and the choice is not this note's:

- the duplicate answer carries the same four fields as the booking answer, which is a change to
  1080 and belongs with that file;
- the till treats a duplicate without a `total` as "booked, figures unknown" and says so on the
  sale rather than assuming the two agree, which is a local change and leaves the server as it
  is.

What must not happen is the third thing: reading the duplicate as agreement.

Two consequences that belong with that paragraph rather than after it.

**The duplicate answer is judged first, so every payload check is a first-send check.** A replay
is answered at the duplicate lookup, before any line is judged, before the foreign-product scan
and before anything is written. That is deliberate - the sale is on the server, and re-judging a
booked sale would refuse something that already exists. It also means a guard that reads the
payload judges the payload the till sent the first time, and a replayed op carrying something a
guard would now refuse is answered booked and never sees the guard. Anyone reading a payload
guard as a promise about every op has read it wrong.

**A refusal the till has no code for is a retry loop, and one of those is live today.** A payment
row whose method is not one of the five the table allows (`cash`, `instapay`, `vodafone_cash`,
`card`, `deferred`) is rejected by `pos_sale_payments`' CHECK constraint inside the push, so the
answer is a raw Postgres error with no `reason` code. The till classifies that as an unclassified
failure and retries it forever, silently. The sale is not booked, the cashier is not told, and
the op never leaves the queue. Naming that case in the server's own refusal vocabulary is not a
tidy-up: it is the difference between a shop that cannot sell a sale with an odd payment method
and a shop that knows why.

## 5. What the fixture does not cover, so what this note does not claim

The fixture stands in for `auth.users`, `cashier_licenses`, `_cashier_actor`,
`_is_merchant_owner_only`, `cashier_license_check`, `_price_order_line`, the commission
helpers, `auth.uid()` and RLS, and it exercises one op type: sale.

So a green on the resend path proves the sale op's duplicate answer and the queue arithmetic
around it. It says nothing about:

- `rpc:daily_close`, whose refusal is classified unconfirmed rather than refused, because a
  close the server already applied and a close for a shift that was never open give the same
  answer. Offering resend there would turn "I cannot tell whether this landed" into "try
  again", which is the same lie in a different place. The resend is disabled for unconfirmed
  kinds, and the code comment beside that disabled state says why.
- `sale_void` and the return path, where a resend meets the returns trigger and a second answer
  means something different.
- `shift_open` and customer ops, which resolve by `client_op_id` and have their own duplicate
  behaviour.

## 6. The window is the shift, not a day count

A resend after the shift closed would change the totals of a shift the owner has already been
told about. So a resend is allowed only while the owning shift is still open, and the row shows
its age so the cashier can see what he is looking at. A refused op whose shift has closed goes
to the repair path, not to resend.

That only means something if the close itself holds the window open, so the close refuses to
close while any operation belonging to that shift is refused, and offers the resend there. A
cashier at 11pm with three refusals and a cause he cannot fix needs an exit, so the close also
carries an explicit override that names what is being left behind: the count, the op ids and
both totals, written onto the close record and printed on it. The default is to refuse; the
override leaves a mark. A recorded decision, not a silent one.

## 7. Both totals, always

The local total and the server total can differ for sales that were never refused at all, just
not yet synced. So the close prints both numbers every time, with the difference named, not
only when refused ops exist. Two numbers that can differ and only one printed is how a
disagreement becomes invisible.

## 8. A selection is N pushes, not a batch

A bad deploy can leave forty refused ops in one shift, and forty single taps is not a workflow.
A selection resend runs one push per op id and records each answer against its own row: nothing
to match, nothing to mis-attribute. It is capped at 25 per press so one press cannot hold the
window, and the panel shows per-op outcomes with a summary count rather than one blended
result.

The thing this deliberately is not is a batch: one request carrying many ops, answered by one
array that has to be matched back by id, is what produced the mis-attribution in the first
place.

## 9. What gets cut, and in what order

1. `OutboxStore.ClearRejection(opId)`: clears `rejected_at`, keeps the reason history, and a
   cleared op returns to `Pending()`. A second clear is a no-op.
2. `SyncEngine`: a single-op resend that re-queues one row and pushes it once, with the answer
   recorded against that op. Not a batch flush.
3. The close gate and the panel: the close refuses while refused ops belong to the shift, the
   resend sits beside the cause and is disabled for unconfirmed kinds, both totals are printed
   always, and the override writes what it leaves behind onto the close record.
4. The double-resend proof, asserted on counts.

No auto-void, no auto-repost, no timer.

## 10. Open dependency

The sale insert takes `shift_id` straight from the payload with no check that the shift exists
or is open, so the server currently cannot tell an open shift from a closed one on that path.
The closed-shift repair path cannot mean anything until it can, and that is tracked as its own
defect rather than folded in here.
