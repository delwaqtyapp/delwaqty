-- 1349: the cashier refusal table, carried from 1190 (which carries 1140).
--
-- WHY THIS FILE EXISTS. 1190 is on master and has never run on production: production's registry
-- high-water is 1290 and 1190 has no row, so the applier will never select it again. The file it
-- carries is 1140's work under 1190's number - the tree has no 1140 at all - which is why the body
-- below still says 1140 and why its own markers and notices keep that name: they name the migration
-- that measured them, and renaming them would make this a rewrite rather than a carry.
--
-- WHAT IS ABSENT ON PRODUCTION, measured by the keeper on the object and not on the filename:
-- neither public.cashier_refusal_clearing nor its policy exists. Nothing above the high-water
-- assumes it does, so nothing fails and the absence is silent - the same shape as the rest of the
-- eight.
--
-- THE ONE EDIT TO THE BODY, and it is idempotence, not behaviour:
--   * create table            -> create table if not exists
--   * create policy           -> drop policy if exists, then create policy
--   * the seed insert         -> on conflict (code, entry) do nothing
-- Everything else is 1190's text. On a database where 1190 applied, the three statements above are
-- no-ops and the guard and the postcheck read the state they expect; on production they do the
-- work. The seed is a list of facts about the code, not a measurement of the database, so
-- re-asserting it is safe in both worlds.
--
-- What it does NOT do: it does not make the table stricter than 1140 made it. The row count, the
-- vocabulary and the NOT CLEARABLE rows are 1140's, unchanged.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint). Rollback:
-- supabase/rollback/1349_cashier_refusal_clearing_rollback.sql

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

create table if not exists public.cashier_refusal_clearing (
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
drop policy if exists cashier_refusal_clearing_read on public.cashier_refusal_clearing;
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
   'Raised after the sale and payment rows are written, and it still leaves nothing: the raise aborts the statement and the block rolls back.')
on conflict (code, entry) do nothing;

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

-- ─────────── postcheck: the installed state, read after the whole chain ───
-- The same rule as 1344: this reads what is installed at the end of the chain, never what this
-- file believed it wrote at its own application time.
do $post1349$
declare
  v_rows int;
  v_bad  text;
  v_src  text;
begin
  if to_regclass('public.cashier_refusal_clearing') is null then
    raise exception '1349 postcheck: public.cashier_refusal_clearing does not exist';
  end if;

  select count(*) into v_rows from public.cashier_refusal_clearing where entry = 'pos_create_sale';
  if v_rows <> 13 then
    raise exception '1349 postcheck: expected 13 rows for pos_create_sale, found %', v_rows;
  end if;

  if not exists (select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
                  where n.nspname = 'public' and c.relname = 'cashier_refusal_clearing' and c.relrowsecurity) then
    raise exception '1349 postcheck: row level security is not enabled on the table, so the grants below it mean nothing';
  end if;

  if not exists (select 1 from pg_policies
                  where schemaname = 'public' and tablename = 'cashier_refusal_clearing'
                    and policyname = 'cashier_refusal_clearing_read') then
    raise exception '1349 postcheck: the read policy is missing, so the app cannot read the list it is meant to show';
  end if;

  -- The reverse direction of the seed: a clearing function that does not exist would send a
  -- cashier to an RPC that raises 42883 instead of clearing the refusal.
  select string_agg(distinct c.clears_with_rpc, ', ') into v_bad
    from public.cashier_refusal_clearing c
   where c.clears_with_rpc is not null
     and not exists (select 1 from pg_proc p where p.proname = c.clears_with_rpc);
  if v_bad is not null then
    raise exception '1349 postcheck: the seed names clearing function(s) that do not exist: %', v_bad;
  end if;

  -- And the codes have to be the codes the live body can raise. This is one direction only - every
  -- row's code appears in prosrc - because the other direction needs the body's literals extracted,
  -- which is the test's job (supabase/tests/1190_cashier_refusal_clearing_test.sql) and not a
  -- regex in a migration.
  select prosrc into v_src from pg_proc where oid = to_regprocedure('public.pos_create_sale(jsonb)');
  if v_src is null then
    raise exception '1349 postcheck: pos_create_sale(jsonb) is missing, so the table describes a function that is not installed';
  end if;
  select string_agg(c.code, ', ') into v_bad
    from public.cashier_refusal_clearing c
   where c.entry = 'pos_create_sale' and position(c.code in v_src) = 0;
  if v_bad is not null then
    raise exception '1349 postcheck: row(s) name a code pos_create_sale cannot raise: %', v_bad;
  end if;

  raise notice '1349: the cashier refusal list is installed, 13 codes, read-only, and every named clearing function exists';
end $post1349$;
