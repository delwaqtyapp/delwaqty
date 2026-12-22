-- 1140: every refusal public.pos_create_sale can raise, and what clears it at the till.
--
-- R7's second half says a state that can still refuse a sale after it has been
-- recorded must have a visible, clearable path, and 1115 states the rule the
-- cashier branch answers to: a refusal has to be clearable at the till, so each
-- one names the action that clears it. Until now that rule lived in a comment and
-- in whoever happened to read it. The codes themselves are string literals inside
-- a function body: thirteen of them in pos_create_sale, nothing anywhere that
-- lists them, and nothing the app can consult to tell a cashier what to do about
-- one.
--
-- This table is that list. It is read-only to everyone but a migration, and a test
-- compares it against the function body in both directions: a code the body can
-- raise with no row here fails, and a row naming a code the body no longer raises
-- fails too. The comparison reads prosrc at test time rather than the migration
-- files, because this repo re-emits function bodies by splicing text and the files
-- hold the body as it was before the splice.
--
-- Two rows say NOT CLEARABLE, and that is not a placeholder. Nothing in this
-- schema reactivates a POS customer, and a suspended store owner's account is the
-- platform admin's to restore. A refusal with no way back is the defect R7 names in
-- its own text; it is worth a row that says so out loud rather than a row naming a
-- function that would not clear it.
--
-- Scope: pos_create_sale only. The sync entry (cashier_sync_push) raises its own
-- set, and it gets its own seed once that set has been measured from prosrc rather
-- than from the files: 1115 installs that body by splicing, so a list read from the
-- migrations would be a list of the body it replaced.

create table public.cashier_refusal_clearing (
  code            text not null,
  entry           text not null,
  clears_with     text not null,
  clears_with_rpc text,
  note            text,
  -- The key is (code, entry) rather than code alone: the sync entry arrives later
  -- with its own codes, and at least one of them may share a name with a sale
  -- entry code. Widening the key now costs nothing; widening it later is a
  -- migration that alters a primary key on a table the app already reads.
  primary key (code, entry),
  -- A row either names a function that clears the refusal or says plainly that
  -- nothing does. There is no third state, so there is no row that reads as
  -- clearable and is not.
  constraint cashier_refusal_clearing_names_a_path
    check (clears_with_rpc is not null or clears_with like 'NOT CLEARABLE%')
);

comment on table public.cashier_refusal_clearing is
  'One row per refusal code a cashier entry can raise: what clears it, and the RPC the app calls to clear it. Read-only; seeded and changed only by a migration.';
comment on column public.cashier_refusal_clearing.code is
  'The literal the function raises, e.g. CASH_TENDERED_SHORT. Messages are not codes and do not appear here.';
comment on column public.cashier_refusal_clearing.entry is
  'The function that raises it: pos_create_sale, and later cashier_sync_push.';
comment on column public.cashier_refusal_clearing.clears_with is
  'The action a person at the till takes, in words, or NOT CLEARABLE followed by why.';
comment on column public.cashier_refusal_clearing.clears_with_rpc is
  'The function the app calls to clear it. NULL only when clears_with says NOT CLEARABLE.';
comment on column public.cashier_refusal_clearing.note is
  'What a reader would otherwise have to open the function body to learn.';

alter table public.cashier_refusal_clearing enable row level security;

-- Read by any signed-in user, written by nobody: no INSERT, UPDATE or DELETE policy
-- exists, so even a future grant of the table privilege reaches no row. The seed
-- below and any later correction arrive through a migration under the service role.
create policy cashier_refusal_clearing_read on public.cashier_refusal_clearing
  for select to authenticated
  using (true);

revoke all on public.cashier_refusal_clearing from public;
revoke all on public.cashier_refusal_clearing from anon;
grant select on public.cashier_refusal_clearing to authenticated;

insert into public.cashier_refusal_clearing (code, entry, clears_with, clears_with_rpc, note) values
  ('INVALID_PAYMENT_METHOD', 'pos_create_sale',
   'Pick a payment method the till offers, then retry',
   'pos_create_sale',
   'Refused before any pricing or stock write, so the retry starts from nothing.'),
  ('MERCHANT_NOT_FOUND', 'pos_create_sale',
   'The device is bound to a store id that does not exist; the owner rebinds it to a real store',
   'cashier_device_link',
   'Not a till-level fix: the cashier cannot change the store the device is bound to.'),
  ('NOT_YOUR_STORE', 'pos_create_sale',
   'The device is bound to another store; the owner rebinds it to this one',
   'cashier_device_link',
   'Same repair as MERCHANT_NOT_FOUND, different cause: the store exists and is not this device''s.'),
  ('MERCHANT_SUSPENDED', 'pos_create_sale',
   'The platform admin sets the store back to active',
   'admin_set_merchant_status',
   'Store-level suspension, not the owner''s account: see MERCHANT_ACCOUNT_SUSPENDED for that.'),
  ('MERCHANT_ACCOUNT_SUSPENDED', 'pos_create_sale',
   'NOT CLEARABLE at the till: the store owner''s account is suspended and only the platform admin restores it',
   null,
   'admin_set_merchant_status changes the merchant row, not the owner''s account, so naming it here would be a false clearing path.'),
  ('CASHIER_LICENSE_REQUIRED', 'pos_create_sale',
   'The store buys or renews a cashier license',
   'cashier_license_issue',
   'Eligibility is _cashier_entitlement_ok (471/612): issued and active inside expiry plus grace, or lifetime.'),
  ('DEFERRED_NEEDS_CUSTOMER', 'pos_create_sale',
   'Name the customer on the credit sale, then retry',
   'pos_create_sale',
   'A credit sale is a debt against a named customer of this shop, so an unnamed one cannot be recorded.'),
  ('CUSTOMER_NOT_FOUND', 'pos_create_sale',
   'Create the customer at the till, then retry',
   'pos_create_customer',
   'Checked before the lock and before any write, so creating the customer first is enough.'),
  ('CUSTOMER_INACTIVE', 'pos_create_sale',
   'NOT CLEARABLE at the till: nothing in this schema reactivates a POS customer',
   null,
   'pos_customers.is_active is read by four functions and updated by none, so this state cannot be cleared through any RPC and cannot be set through one either.'),
  ('EMPTY_CART', 'pos_create_sale',
   'Add at least one line, then retry',
   'pos_create_sale',
   null),
  ('INVALID_QTY', 'pos_create_sale',
   'Fix the quantity on the line, then retry',
   'pos_create_sale',
   null),
  ('CASH_TENDERED_SHORT', 'pos_create_sale',
   'Take enough cash or change the payment method, then retry',
   'pos_create_sale',
   'The refused call leaves no sale, so the till can re-enter the tender from the same basket.'),
  ('COMMISSION_RATE_MISSING', 'pos_create_sale',
   'The owner sets the merchant commission rate',
   'owner_set_commission_rate',
   'Raised after the sale and payment rows are written, and it still leaves nothing: the raise aborts the statement and the block rolls back.');

-- Fail loud at apply time rather than at the first refused sale: every named
-- clearing function has to exist, and the seed has to be the size the header
-- claims. A typo in a function name here would otherwise surface as a cashier
-- reading a repair instruction that calls nothing.
do $guard$
declare
  v_missing text;
  v_count int;
begin
  select string_agg(distinct c.clears_with_rpc, ', ') into v_missing
    from public.cashier_refusal_clearing c
   where c.clears_with_rpc is not null
     and not exists (select 1 from pg_proc p where p.proname = c.clears_with_rpc);
  if v_missing is not null then
    raise exception '1140: cashier_refusal_clearing names a clearing function that does not exist: %', v_missing;
  end if;

  select count(*) into v_count
    from public.cashier_refusal_clearing where entry = 'pos_create_sale';
  if v_count <> 13 then
    raise exception '1140: expected 13 seeded codes for pos_create_sale, found %', v_count;
  end if;
end $guard$;
