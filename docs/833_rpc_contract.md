<!-- The contract the captain card and the admin queue screen bind to. Lives here, in the repo,
     so that two teams cannot implement it twice. Frozen at v3.2.
     RENUMBERED 2026-12-08: the migration this contract describes was 833 and is 1174, because
     833 is below master high-water and could never run. The path keeps the old number so
     existing links resolve; the contract text is unchanged apart from the number. Part 3 of
     that series is the migration numbered 1174. -->

# 1174 — read-RPC contract v3.2 (frozen)

Two read RPCs, one state function, and a named write for every button. Nothing about state, time or
money is decided in Dart. v3 = v2 + section 3b (four conditions on `confirm_handoff`) + section 3c
(the commission is charged by settlement) + the wording changes the 3c ruling required.

## 1. The state function: SECURITY INVOKER, on purpose

```sql
-- 1174: the only place the remittance state is computed. INVOKER, not DEFINER: called from the two
-- DEFINER RPCs below it runs as their owner and sees everything; called directly by anyone else it
-- runs under their role, RLS applies, and it returns nothing.
CREATE OR REPLACE FUNCTION public._obligation_state(p_obligation_id uuid)
 RETURNS text LANGUAGE sql STABLE SECURITY INVOKER
 SET search_path TO 'public', 'pg_temp'
AS $$
  SELECT CASE
    WHEN o.status = 'disputed'                          THEN 'disputed'
    WHEN o.status IN ('settled','waived')               THEN 'confirmed'
    WHEN dh.merchant_confirmed_at IS NOT NULL           THEN 'confirmed'
    WHEN dh.driver_confirmed_at IS NOT NULL
         THEN CASE WHEN now() > o.due_at THEN 'overdue_merchant' ELSE 'awaiting_merchant' END
    ELSE      CASE WHEN now() > o.due_at THEN 'overdue_captain'  ELSE 'awaiting_handover'  END
  END
  FROM public.driver_obligations o
  LEFT JOIN public.direct_handoffs dh ON dh.order_id = o.order_id
  WHERE o.id = p_obligation_id;
$$;
REVOKE ALL ON FUNCTION public._obligation_state(uuid) FROM PUBLIC, anon, authenticated;
```

Stamps it reads: `driver_obligations.due_at`, `.status`, `.extension_requested_at` (added by 1174);
`direct_handoffs.driver_confirmed_at` (the captain marked the handover), `.merchant_confirmed_at`
(the shop confirmed receipt). All exist except `extension_requested_at`.

### The enum, exactly six values

| value | meaning | who is late |
|---|---|---|
| `awaiting_handover` | cash collected, the captain has not marked the handover, inside the window | nobody |
| `overdue_captain` | same, past `due_at` | the captain |
| `awaiting_merchant` | the captain marked the handover, the shop has not confirmed, inside the window | nobody |
| `overdue_merchant` | same, past `due_at` | the shop |
| `confirmed` | the shop confirmed receipt, or the row is settled/waived | nobody |
| `disputed` | under dispute | nobody until the owner resolves it |

No seventh value. Settled and waived rows never reach the screens (the RPCs return `open` and
`disputed` only), which is why they fold into `confirmed`.

`overdue_merchant` is the state that matters most: the captain did his part, the shop has not
confirmed. Nothing on either screen may word it as the captain's fault, and 830 stops the sweep from
punishing him for it.

## 2. Reads, and what already exists

Master already has `my_pending_handoffs()` (returns jsonb, both roles via a `role` key) and the
shared widget `lib/features/provider/merchant/presentation/widgets/pending_handoffs.dart`, mounted on
**both** the merchant wallet page and the captain's direct-orders page. Neither side needs a new
page: the two RPCs below add what that widget cannot show today (`due_at`, the computed state, the
obligation amount, the extension request) and both screens extend the existing widget.

`get_my_obligations()` exists on master and must not be reused or extended: it returns
`SETOF driver_obligations` and calls `_settlement_escalation_sweep()` plus the reminder pushes
**inside a read**. It cannot be re-shaped in place (a return-type change needs a DROP, which takes
its grants), so 1174 adds `captain_open_obligations()` and the old one joins the removal list with
its sweep call. Nothing in the app calls it today.

### 2a. `captain_open_obligations()`, the captain's card

```sql
CREATE OR REPLACE FUNCTION public.captain_open_obligations()
 RETURNS TABLE (
   obligation_id          uuid,
   order_id               uuid,
   order_ref              text,
   merchant_name          text,
   amount                 numeric,
   currency               text,
   kind                   text,
   owed_to                text,
   status                 text,
   state                  text,
   due_at                 timestamptz,
   minutes_until_due      integer,
   driver_confirmed_at    timestamptz,
   merchant_confirmed_at  timestamptz,
   extension_requested_at timestamptz
 )
 LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $$
  SELECT o.id, o.order_id,
         left(o.order_id::text, 8),
         m.name,
         o.amount, o.currency, o.kind, o.owed_to, o.status,
         public._obligation_state(o.id),
         o.due_at,
         (EXTRACT(EPOCH FROM (o.due_at - now())) / 60)::integer,
         dh.driver_confirmed_at, dh.merchant_confirmed_at, o.extension_requested_at
    FROM public.driver_obligations o
    JOIN public.drivers d               ON d.id = o.driver_id
    LEFT JOIN public.merchants m        ON m.id = o.merchant_id
    LEFT JOIN public.direct_handoffs dh ON dh.order_id = o.order_id
   WHERE d.user_id = auth.uid()
     AND o.status IN ('open','disputed')
   ORDER BY o.due_at;
$$;
REVOKE ALL ON FUNCTION public.captain_open_obligations() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.captain_open_obligations() TO authenticated;
```

Returns both kinds: `owed_to='merchant'` (cash for the shop) and `owed_to='platform'` (commission).
An empty result is normal and renders as an empty card, not an error.

### 2b. `merchant_list_open_obligations(p_merchant_id uuid DEFAULT NULL)`, the shop's list

Same shape, mirrored: `captain_name` instead of `merchant_name`, and only the shop's own money.

```sql
CREATE OR REPLACE FUNCTION public.merchant_list_open_obligations(p_merchant_id uuid DEFAULT NULL)
 RETURNS TABLE (
   obligation_id          uuid,
   order_id               uuid,
   order_ref              text,
   captain_name           text,
   amount                 numeric,
   currency               text,
   kind                   text,
   owed_to                text,
   status                 text,
   state                  text,
   due_at                 timestamptz,
   minutes_until_due      integer,
   driver_confirmed_at    timestamptz,
   merchant_confirmed_at  timestamptz,
   extension_requested_at timestamptz
 )
 LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $$
  SELECT o.id, o.order_id,
         left(o.order_id::text, 8),
         d.full_name,
         o.amount, o.currency, o.kind, o.owed_to, o.status,
         public._obligation_state(o.id),
         o.due_at,
         (EXTRACT(EPOCH FROM (o.due_at - now())) / 60)::integer,
         dh.driver_confirmed_at, dh.merchant_confirmed_at, o.extension_requested_at
    FROM public.driver_obligations o
    JOIN public.drivers d               ON d.id = o.driver_id
    LEFT JOIN public.direct_handoffs dh ON dh.order_id = o.order_id
   WHERE o.owed_to = 'merchant'
     AND o.status IN ('open','disputed')
     AND o.merchant_id = COALESCE(
           p_merchant_id,
           (SELECT id FROM public.merchants WHERE owner_user_id = auth.uid() LIMIT 1))
   ORDER BY o.due_at;
$$;
REVOKE ALL ON FUNCTION public.merchant_list_open_obligations(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_list_open_obligations(uuid) TO authenticated;
```

Auth rule: with no argument the function resolves the caller's own shop by
`merchants.owner_user_id = auth.uid()`; an explicit `p_merchant_id` is honoured only for the user's
own shop or for `users.role = 'owner'`. Any other explicit id raises `not_authorized`. It does not
return empty, because empty reads as "nothing owed".

## 3. Writes: every button, and whether it exists

`order_ref` is `left(order_id::text, 8)`, the same expression `my_pending_handoffs`, the wallet
ledger and the handoff-complaint notification already use, and the same string
`direct_payments_api.dart` reads as `order_ref`. No second format.

| screen | button | RPC | status |
|---|---|---|---|
| captain | "سلّمت الكاش للمحل" | `confirm_handoff(p_order_id)` | **exists** (533), wired in `direct_payments_api.confirmHandoff`, rendered by the shared widget |
| shop | "استلمت" | `confirm_handoff(p_order_id)` | **exists, and must be extended**: it stamps `merchant_confirmed_at` and settles nothing. See 3a, 3b, 3c |
| captain | "امسح كود المحل" | `captain_confirm_remittance_qr(p_token)` | **exists** (749). Settlement charges the commission; the QR is a convenience now, not the charging event. The driver app has no scanner today, so this button does not ship until one exists |
| shop | "طلب كود" | `merchant_create_remittance_token(p_actual_amount)` | **exists** (749) |
| captain | "طلب تمديد" | `driver_request_remittance_extension(p_obligation_id)` | **exists (749) and must be amended**: it grants itself 30 minutes with no approval. Becomes a request stamp plus a notification; the grant moves `due_at` in one-hour steps |
| shop | "مدّد ساعة" | `merchant_grant_remittance_extension(p_obligation_id)` | **new**: pairs with the amended request; merchant-only; one hour per tap; writes `due_at` and clears `extension_requested_at` |
| captain | "طلب كود" | `driver_request_remittance_code(p_obligation_id)` | **new**: a notification to the shop owner asking for a token |
| captain | "فتح شكوى" | `driver_file_handoff_complaint(p_order_id, p_reason)` | **exists** (533), and only before the captain confirms: its guard returns `INVALID_STATE` once `driver_confirmed_at` is set. So it is offered on `overdue_captain`, **not** on `overdue_merchant` |

### 3a. The trap in `confirm_handoff`

`confirm_handoff` stamps both sides and sets `direct_handoffs.state`, and that is all it does. It
never touches `driver_obligations`, so today a shop can tap "استلمت", see the row leave its pending
list, and the captain stays blocked with an open debt. The button looks finished and releases
nothing: the same defect as a block with no button, one layer down.

So 1174 extends `confirm_handoff`, guarded: when the caller is the merchant and the order carries an
open `owed_to='merchant'` obligation, after stamping it calls `_749_settle_obligation` and nothing
else. The commission is charged by settlement itself (see 3c), so 1174 inherits the charge without
having to remember it. One entry point, no second settlement RPC; idempotent by the obligation's own
`status = 'open'` guard, so a double tap settles once.

### 3b. The four conditions on extending `confirm_handoff`

1. **The merchant branch only.** `v_is_m` is the only path that settles. The captain's own confirm
   stamps `driver_confirmed_at` and discharges nothing: he is saying he handed the cash over, and
   the debt stays until the shop agrees. Edge case, decided here: a user who is both the shop owner
   and the order's captain (`v_is_m AND v_is_d`) takes the **captain** branch, no settle. If the
   role check ever cannot tell them apart, the function does not ship; the fallback is "no settle",
   never "settle anyway".
2. **One transaction, one function body.** Stamping and settling happen inside the same call, so the
   commit boundary is the function's. There is never a committed state where the row is confirmed and
   the debt open, or the debt settled and the stamps missing.
3. **Authorisation re-checked at the settle step.** `confirm_handoff` moves money after 1174, so the
   settle branch re-proves the caller is the owner of *that* order's merchant
   (`merchants.owner_user_id = auth.uid() AND h.merchant_id = o.merchant_id`) and that the
   obligation belongs to that order and that captain (`o.order_id = h.order_id AND
   o.driver_id = h.driver_id`). Not any merchant, not the captain's user id. This is a new security
   surface on an RPC that did not have one, and the security reviewer sees it before merge.
4. **One test that proves the chain, not the stamp.** `1174_confirm_handoff_settles_test.sql`: a
   merchant-owed obligation open and overdue, the merchant taps confirm, the obligation settles
   through 749's path (`settled_at` set, `status='settled'`, the commission posted once), then
   `captain_open_obligations()` no longer returns the row and the captain is not blocked, then a
   second tap settles once (`settled_at` unchanged, one commission row). A test that asserts only
   `merchant_confirmed_at` proves the bug, not the fix. A second case covers the negative-balance
   settlement in 3c.

### 3c. Where the commission is charged

The commission is charged inside `_749_settle_obligation`, the one primitive every settlement path
already calls: the QR scan, `merchant_stop_remittance`, `admin_settle_from_insurance`, and now
`confirm_handoff`. The route stops mattering: whichever call settles the obligation charges once, and
the ledger's unique key makes a second tap add nothing. The three explicit call sites of
`_749_post_remittance_commissions` stay exactly as they are (they cost nothing and feed the totals in the merchant's summary notification). `confirm_handoff` settles only through the primitive, never a raw UPDATE of `driver_obligations.status`. Tests assert the `merchant_commission_ledger` row, not the function's return value, which is the computed amount whether or not a row was written. 1174's `confirm_handoff` calls the
primitive and nothing more. Reason: on the real handover (two `confirm_handoff` taps, no scanner in
the driver app) nothing called the commission function, so the 7% would have been collected by
nobody. A charge that lives at a route needs every future route to remember it; a charge in the
primitive cannot be forgotten.

Two conditions on the move, for the money chain:

1. `_749_settle_obligation` also settles commission obligations, not only goods ones. The post must
   be guarded to the goods kind, or settling a commission obligation posts commission on commission.
2. The QR path may carry its own merchant-wallet debit today. If it keeps that debit while the
   primitive now also charges, the merchant pays twice unless both go through the same ledger key.
   Checked by the money chain (749:1918 goods guard, 749:1991 the only merchant debit, unique key, ON CONFLICT DO NOTHING): both conditions already hold.

One decision, not a check: with the QR path the merchant's wallet was pre-charged before the
handover. Through `confirm_handoff` there is no top-up first, so the debit at settlement can land on
a wallet with nothing in it. Ruling (Main confirmed, 8:03 PM): allow the balance to go negative up
to the existing merchant limit, and notify the merchant with the exact amount in the same breath as
the settlement. Blocking the settlement would leave a captain holding a debt for a shop that did
confirm, the failure this work exists to fix; a negative balance with a notice is recoverable, a
stuck captain is not.

## 4. Column notes: nullable and why

| column | null? | source / why |
|---|---|---|
| `obligation_id` | never | `driver_obligations.id` |
| `order_id` | **yes** | null on ride obligations (`ride_id` set instead); 1174 ships the order path only, so the screens render `order_ref` and never assume an order |
| `order_ref` | **yes** | `left(order_id::text, 8)`, identical to the existing convention; null when `order_id` is null |
| `merchant_name` | **yes** | null on `owed_to='platform'` rows; the captain's card then says "مستحق للمنصة" |
| `captain_name` | **yes** | `drivers.full_name`; render "كابتن" if null |
| `amount` | never | always > 0 by check |
| `currency` | never | default `'EGP'`; the app formats with its existing money helper |
| `kind` | never | `'goods'` or `'commission'`; wording branches on `owed_to`, not `kind` |
| `owed_to` | never | `'platform'` or `'merchant'`, check-constrained since baseline |
| `status` | never | `'open'` or `'disputed'` (the only two returned) |
| `state` | never | the six values above |
| `due_at` | never | `driver_obligations.due_at` |
| `minutes_until_due` | never | server clock, negative when late; the screens never compute this from the phone's clock, because a wrong phone clock would show a captain inside a window the server has closed |
| `driver_confirmed_at` | **yes** | null until the captain marks the handover |
| `merchant_confirmed_at` | **yes** | null until the shop confirms |
| `extension_requested_at` | **yes** | added by 1174; null until the captain asks. The grant moves `due_at`; there is no second timestamp |

Deliberately absent: the captain's phone (the shop reaches him from the order page, which has it),
any money the app computes, `region`, `created_at`.

## 5. What each screen does per state

Captain's card. `overdue_merchant` reads as the shop's delay and offers the captain his own way out:

| state | card | buttons |
|---|---|---|
| `awaiting_handover` | "معاك كاش ٩٠٠ جنيه — سلّمه للمحل" | "سلّمت الكاش للمحل" |
| `overdue_captain` | red, "فات الميعاد" | "سلّمت الكاش للمحل" · "طلب تمديد" · "فتح شكوى" |
| `awaiting_merchant` | "سلّمت — مستني تأكيد المحل" | "طلب كود" |
| `overdue_merchant` | "المحل لسه ما أكدش الاستلام" (not his fault) | "طلب كود" |
| `disputed` | "قيد المراجعة" | none |
| `confirmed` | not shown | none |

("امسح كود المحل" joins `awaiting_merchant` and `overdue_merchant` once the driver app has a scanner.)

Shop's list. `awaiting_merchant` and `overdue_merchant` are where the shop has work to do:

| state | row | buttons |
|---|---|---|
| `awaiting_handover` | "الكابتن لسه ما سلّمش" | none |
| `overdue_captain` | "الكابتن متأخر" | "مدّد ساعة" (optional, the shop's call) |
| `awaiting_merchant` | "استلمت الكاش؟" | "استلمت" (primary) · "طلب كود" |
| `overdue_merchant` | "مستني تأكيدك — الكابتن سلّم" | "استلمت" (primary) · "طلب كود" |
| `disputed` | "قيد المراجعة" | none |
| `confirmed` | not shown | none |

## 6. Staging stub, so both screens start before the migration merges

Apply on staging only: right signatures, no rows, replaced by the migration. A screen that renders an
empty list is working; one that crashes on a null `merchant_name` or null `order_ref` is not, and the
stub catches that before the merge does.

```sql
CREATE OR REPLACE FUNCTION public.captain_open_obligations()
 RETURNS TABLE (obligation_id uuid, order_id uuid, order_ref text, merchant_name text,
   amount numeric, currency text, kind text, owed_to text, status text, state text,
   due_at timestamptz, minutes_until_due integer, driver_confirmed_at timestamptz,
   merchant_confirmed_at timestamptz, extension_requested_at timestamptz)
 LANGUAGE sql STABLE AS $$ SELECT NULL::uuid, NULL::uuid, NULL::text, NULL::text,
   NULL::numeric, NULL::text, NULL::text, NULL::text, NULL::text, NULL::text,
   NULL::timestamptz, NULL::integer, NULL::timestamptz, NULL::timestamptz, NULL::timestamptz
   WHERE false $$;

CREATE OR REPLACE FUNCTION public.merchant_list_open_obligations(p_merchant_id uuid DEFAULT NULL)
 RETURNS TABLE (obligation_id uuid, order_id uuid, order_ref text, captain_name text,
   amount numeric, currency text, kind text, owed_to text, status text, state text,
   due_at timestamptz, minutes_until_due integer, driver_confirmed_at timestamptz,
   merchant_confirmed_at timestamptz, extension_requested_at timestamptz)
 LANGUAGE sql STABLE AS $$ SELECT NULL::uuid, NULL::uuid, NULL::text, NULL::text,
   NULL::numeric, NULL::text, NULL::text, NULL::text, NULL::text, NULL::text,
   NULL::timestamptz, NULL::integer, NULL::timestamptz, NULL::timestamptz, NULL::timestamptz
   WHERE false $$;
```

## 7. v3.2 amendments (2026-12-05, after 1174 part 3 was written)

Everything above still holds except where this section says otherwise. Where the two disagree, this
section wins, because it was written against the code.

**7a. No new ledger kinds. Section 3c's `admin_cash_settlement` and the reversal kind are dropped.**
The settlement already debits the shop's commission for that order: `_749_settle_obligation` calls
`_749_post_remittance_commissions`, which posts `_mwallet_post(merchant,'commission',-goods*rate,
order)`, unique per `(order_id, kind)`. A second kind for the same money is a second non-zero debit
that the unique key cannot stop, because a different kind is a different key. So:

- the debit is 749's `commission` row, posted by the primitive, once;
- the reversal is the existing `commission_reversal` kind, posted only by an admin ruling;
- the `receivable` outcome needs no kind: `_mwallet_post` never clamps, so a balance past the cap
  reads `locked` through `_merchant_lock_state`, which is what 3c already concluded.

**7b. Money follows the ruling, not the complaint.** A shop's dispute moves no money. It reopens the
obligation to `disputed` and puts a case in front of an admin. Reversing at complaint time would
refund a shop that disputed to buy time, and un-posting it is not expressible under `(order_id, kind)`.

**7c. `_obligation_state` as implemented (supersedes the sketch in section 1).** Seven values, no
eighth, computed from the stamps and never stored. `SECURITY INVOKER`, as section 1 requires.

| value | condition |
|---|---|
| `settled` | `driver_obligations.status = 'settled'` |
| `disputed` | `status = 'disputed'` |
| `awaiting_handover` | open, captain has not stamped the handover, `due_at >= now()` |
| `overdue_captain` | open, captain has not stamped the handover, `due_at < now()` |
| `awaiting_merchant` | open, captain stamped the handover, `due_at >= now()` |
| `overdue_merchant` | open, captain stamped the handover, `due_at < now()` |

Section 1's `confirmed` is not a value: after the merchant's tap the obligation is settled by the
primitive in the same call, so `settled` carries it. A `disputed` row is never shown to the captain
as a debt; he stays unblocked because 861's gate keys on his handover stamp, not on status.

**7d. The writes 1174 part 3 adds** (all `SECURITY DEFINER`, all `search_path` ending in `pg_temp`):

| RPC | caller | what it does |
|---|---|---|
| `_cash_settlement_queue_sweep()` | cron, and only cron | opens one case per `overdue_merchant` obligation past `due_at + 72 hours`; idempotent by a unique `obligation_id` |
| `admin_list_cash_settlement_queue(p_state)` | admin | the queue read, with `captain_blocked` and `captain_reason` per row from 861 |
| `admin_settle_for_shop(p_queue_id, p_reason)` | admin holding `FINANCIAL_SETTLEMENT_APPROVE` in the shop's region | settles only through `_749_settle_obligation`; closes the case; notifies the shop naming goods cash and commission separately |
| `merchant_dispute_admin_settlement(p_obligation_id, p_reason)` | that order's shop owner | seven days from `settled_at`, once; obligation to `disputed`; no money |
| `admin_resolve_cash_dispute(p_queue_id, p_uphold_settlement, p_notes)` | admin holding `ESCALATION_RESOLVE` in the shop's region, not the admin who settled it (owner excepted) | upholds (record only) or rules for the shop: one `commission_reversal`, the debt reopens with one 2-hour window, the false handover stamp is cleared |
| `my_block_reason()` | the captain | 861's thin read: `{ok, driver_id, blocked, block}` with the Arabic reason inside `block` |

**7e. Dependencies and order.** 1174 part 3 requires 749 (`_749_settle_obligation`, `_mwallet_post`)
and 861 (`driver_block_reason` for the queue's blocked column). It refuses to apply without 749. Its
test cannot run in CI before 749 merges, and neither test file has been executed: they were written
against the bodies read on master `8d27760` and PR 611 `bfc9298b`.

**7f. Authority, ordering and what a queue row carries (owner ruling, 9:25 PM).**
`is_admin()` alone is not authority to move a captain's debt. Both actions check
`has_permission(code, region)` with the shop's region from `_merchant_region`, and both also check
`_admin_write_scope(region)`: a scoped admin acts only inside his region, and an unassigned admin,
who has read scope everywhere, has no write scope at all. Codes: `FINANCIAL_SETTLEMENT_APPROVE` to
settle, `ESCALATION_RESOLVE` to rule. Both already exist in `_valid_permission`, so no new
vocabulary and no seed change. Separation of duty: the admin who settled a case may not rule on the
objection to it; the owner account is the only exception.

The read is wider than the actions on purpose. `admin_list_cash_settlement_queue` is open to any
active admin, filtered to the caller's region by `_region_in_scope`, with owner and unassigned
(country) admins seeing every case. A case in a region where nobody holds the permission is still
visible to someone who can act on it.

The list is ordered oldest first, and the 200-row limit keeps the oldest: the most overdue case is
the one that matters, so truncating the tail is the only safe truncation. Each row carries
`age_hours`, `settle_reason`, `commission_amount` (the amount the reversal would return, from the
ledger's `commission` row), `captain_blocked`, `captain_reason` (the code) and `captain_reason_ar`
(the Arabic sentence from 861), so the admin reads why the captain is blocked and sees both numbers
before pressing anything. `merchants.name` and `drivers.full_name` are real columns (baseline 110
and 90), not assumed.
