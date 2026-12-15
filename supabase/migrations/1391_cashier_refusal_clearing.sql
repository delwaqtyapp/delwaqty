-- 1391: the cashier refusal table, re-cut of 1349 (PR #1787) on master cd19c6d5.
--
-- WHY A RE-CUT, AND WHAT CHANGED UNDER THE CARRIER. 1349 carried 1190 (which carries 1140)
-- above the production high-water. Two things moved since it was written. First, the
-- high-water itself: production's registry now stands at 1386, and 1349 sits below it, so
-- the applier will never select it; this file carries the same work above the line. Second,
-- the body the seed describes grew: 1355 spliced two pharmacy refusals into pos_create_sale
-- (PHARMACY_LICENSE_REQUIRED, PHARMACY_LICENSE_REVOKED) and seeded their rows in the same
-- file, so the chain's table holds fifteen pos_create_sale rows, not thirteen. 1349's inner
-- guard still expected thirteen and would refuse the chain it now runs on. This re-cut seeds
-- all fifteen - the two pharmacy rows in 1355's own words, with 1355's own ON CONFLICT DO
-- UPDATE, so a database that already carries them is unchanged and one that drifted is
-- healed to the reviewed text - and its postcheck reads the body in both directions: every
-- seeded code appears in the live pos_create_sale, and every RAISE EXCEPTION literal in that
-- body has a row. The second direction is the one whose absence let the seed go stale
-- silently; 1355 names the mechanism itself ("1190 reads the raised literals out of this
-- body"), and this file performs that read at apply time instead of leaving it to a test.
--
-- WHAT IS ABSENT ON PRODUCTION, as the keeper measured it on the object: neither
-- public.cashier_refusal_clearing nor its policy. 1355 is applied there and its INSERT into
-- this table names the two pharmacy rows, so the table's production state is re-read by this
-- file's own postcheck at apply time rather than assumed here: absent, it is created and
-- seeded whole; present with thirteen rows, the two pharmacy rows land; present with
-- fifteen, nothing moves. The seed is a list of facts about the code, not a measurement of
-- the database, so re-asserting it is safe in every world.
--
-- THE EDITS TO 1349, beyond the number: the pharmacy seed block; the inner guard and the
-- postcheck count 13 -> 15; the body-to-seed direction in the postcheck; this header.
-- Everything else - the table, the policy, the thirteen 1140 rows and their NOT CLEARABLE
-- pair - is 1349's text, because it is still true.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint). Rollback:
-- supabase/rollback/1391_cashier_refusal_clearing_rollback.sql
-- Depends on 1000 (the pos_create_sale body whose literals the postcheck reads) and 1355
-- (the two pharmacy codes in that body and their seed rows).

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
-- 1391: authenticated is revoked whole before the one grant, so the table is born
-- without the REFERENCES/TRIGGER default-ACL residue 1287 swept and the surface
-- re-sweep numbered after this file re-sweeps;
-- 1190 revoked only public and anon and left the residue to 1287.
revoke all on public.cashier_refusal_clearing from authenticated;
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

-- 1355: pos_create_sale can raise two pharmacy codes it could not before 1355; the rows
-- land here in 1355's words, with 1355's conflict behaviour, so the table describes the
-- body the chain actually runs. On the chain 1355 already wrote them and DO UPDATE rewrites
-- identical text; on production they are the two rows 1355's own INSERT expected to find.
INSERT INTO public.cashier_refusal_clearing (code, entry, clears_with, clears_with_rpc, note) VALUES
  ('PHARMACY_LICENSE_REQUIRED', 'pos_create_sale',
   'Remove the medicine lines from the sale, then retry; medicine sells again only after an approved pharmacy license proof is on record for the shop',
   'pos_create_sale',
   'Refused before pricing or stock writes, so the retry starts from nothing. The proof is decided by the owner or a PHARMACY_LICENSE_APPROVE holder, never at the till.'),
  ('PHARMACY_LICENSE_REVOKED', 'pos_create_sale',
   'Remove the medicine lines from the sale, then retry; the license approval was revoked or expired and must be restored before medicine sells again',
   'pos_create_sale',
   'The same door as PHARMACY_LICENSE_REQUIRED; the code differs so the till can say the approval was lost, not merely missing.')
ON CONFLICT (code, entry) DO UPDATE
  SET clears_with = EXCLUDED.clears_with,
      clears_with_rpc = EXCLUDED.clears_with_rpc,
      note = EXCLUDED.note;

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
  if v_count <> 15 then
    raise exception '1391: expected 15 seeded codes for pos_create_sale (13 from 1140, 2 pharmacy rows from 1355), found %', v_count;
  end if;
end $guard$;

-- ─────────── postcheck: the installed state, read after the whole chain ───
-- The same rule as 1344: this reads what is installed at the end of the chain, never what this
-- file believed it wrote at its own application time.
do $post1391$
declare
  v_rows int;
  v_bad  text;
  v_src  text;
begin
  if to_regclass('public.cashier_refusal_clearing') is null then
    raise exception '1391 postcheck: public.cashier_refusal_clearing does not exist';
  end if;

  select count(*) into v_rows from public.cashier_refusal_clearing where entry = 'pos_create_sale';
  if v_rows <> 15 then
    raise exception '1391 postcheck: expected 15 rows for pos_create_sale, found %', v_rows;
  end if;

  if not exists (select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
                  where n.nspname = 'public' and c.relname = 'cashier_refusal_clearing' and c.relrowsecurity) then
    raise exception '1391 postcheck: row level security is not enabled on the table, so the grants below it mean nothing';
  end if;

  if not exists (select 1 from pg_policies
                  where schemaname = 'public' and tablename = 'cashier_refusal_clearing'
                    and policyname = 'cashier_refusal_clearing_read') then
    raise exception '1391 postcheck: the read policy is missing, so the app cannot read the list it is meant to show';
  end if;

  -- The reverse direction of the seed: a clearing function that does not exist would send a
  -- cashier to an RPC that raises 42883 instead of clearing the refusal.
  select string_agg(distinct c.clears_with_rpc, ', ') into v_bad
    from public.cashier_refusal_clearing c
   where c.clears_with_rpc is not null
     and not exists (select 1 from pg_proc p where p.proname = c.clears_with_rpc);
  if v_bad is not null then
    raise exception '1391 postcheck: the seed names clearing function(s) that do not exist: %', v_bad;
  end if;

  -- And the codes have to be the codes the live body can raise, in both directions. 1349
  -- read one direction and left the other to a test; the seed then went stale in exactly
  -- the unread direction when 1355 added two codes. Both reads happen here now.
  select prosrc into v_src from pg_proc where oid = to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text,uuid)');
  if v_src is null then
    raise exception '1391 postcheck: pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text,uuid) is missing, so the table describes a function that is not installed';
  end if;
  select string_agg(c.code, ', ') into v_bad
    from public.cashier_refusal_clearing c
   where c.entry = 'pos_create_sale' and position(c.code in v_src) = 0;
  if v_bad is not null then
    raise exception '1391 postcheck: row(s) name a code pos_create_sale cannot raise: %', v_bad;
  end if;

  -- The other direction, the one whose absence let this seed go stale: every refusal
  -- literal the live body raises has a row. The literals are read out of prosrc the way
  -- 1355 says 1190 reads them - plain RAISE EXCEPTION 'CODE' forms only, which is why
  -- 1355 kept its two codes as plain literals instead of a CASE form.
  select string_agg(distinct m[1], ', ') into v_bad
    from regexp_matches(v_src, 'RAISE EXCEPTION ''([A-Z][A-Z0-9_]*)''', 'g') m
   where m[1] not in (select code from public.cashier_refusal_clearing
                       where entry = 'pos_create_sale');
  if v_bad is not null then
    raise exception '1391 postcheck: pos_create_sale raises code(s) with no clearing row: %', v_bad;
  end if;

  raise notice '1391: the cashier refusal list is installed, 15 codes, read-only, every named clearing function exists, and the body raises no code without a row';
end $post1391$;
