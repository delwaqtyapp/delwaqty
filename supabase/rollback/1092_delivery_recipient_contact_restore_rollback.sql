-- Rollback for 1092: the recipient gate comes out of create_order, the dispatch core and the two
-- direct-delivery RPCs, and create_order returns to its 10-arg shape.
--
-- 1092 is the carrier that installs 788's objects through a number the applier will run. So this
-- rollback is 788's rollback, with one block rewritten: 1092's dispatch patch is not 788's (the
-- header removes the account-phone term), and the reversal has to match what was installed
-- rather than what 788 installs. Blocks 1, 3 and 4 are 788's, because on both apply paths the
-- body 1092 leaves is the body 788's rollback was written to reverse - including on a fresh chain
-- where 788 ran first and 1092 rewrote its dispatch text in place.
--
-- NOTHING STORED IS DESTROYED. The only DROP COLUMN in the migration is 788:85's
-- `orders.recipient_phone`, and no file in this tree ever creates that column; production was
-- measured without it on 2026-12-07 (information_schema, count zero, read by the production lane).
-- So the reversal removes functions and a policy, and it leaves public.orders.recipient_name and
-- public.order_recipient_phones in place: they hold real recipient details written while the gate
-- was live, and dropping them would destroy customer data to undo a constraint. A re-applied 1092
-- finds both already there (IF NOT EXISTS) and starts enforcing again.
--
-- WHAT THIS GIVES BACK, stated rather than buried. After this rollback a delivery can again be
-- created with no recipient phone and a 'User' name, and dispatch goes back to reading the account
-- profile only: a pending order that names another recipient is dispatched to the ACCOUNT HOLDER's
-- name and phone, or to no phone at all. Check open orders before running it.
--
-- Run as the migration owner (postgres). No top-level BEGIN/COMMIT.

-- ─── 0. which chain this is, and whether the reversal is allowed at all ─
--
-- 1092 installs 788's objects, so on a fresh chain where 788 ran first the only thing 1092
-- actually changed is the dispatch rewrite. Reversing all four blocks there would take 788's
-- gate out with it, which is not what "undo 1092" means. The ledger says which chain this is.
DO $rollback$
DECLARE
  v_788 boolean;
  v_body text;
BEGIN
  IF to_regclass('supabase_migrations.schema_migrations') IS NULL THEN
    RAISE EXCEPTION '1092 rollback: this database has no migration registry table, so this file cannot tell which chain it is on. Refusing rather than guessing';
  END IF;
  SELECT EXISTS (SELECT 1 FROM supabase_migrations.schema_migrations WHERE version = '788') INTO v_788;
  IF v_788 THEN
    PERFORM set_config('delwaqty.rb1092_mode', 'divergence_only', false);
    RAISE NOTICE '1092 rollback: a 788 row is recorded here, so 788 installed the recipient gate and 1092 only rewrote dispatch. Reversing that rewrite only; create_order, the policy and the two helpers are 788''s and stay.';
  ELSE
    PERFORM set_config('delwaqty.rb1092_mode', 'full', false);
    RAISE NOTICE '1092 rollback: no 788 row, so 1092 installed the recipient gate on this chain. Reversing all four blocks.';
  END IF;

  -- 941 writes its referral waiver into the twelve-argument create_order body and tests for the
  -- same marker this reads. Restoring the ten-argument body would delete that patch, and no file
  -- in this tree puts it back: 941 is at or below the high-water the moment 1092 is recorded.
  IF to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)') IS NOT NULL THEN
    v_body := pg_get_functiondef('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)'::regprocedure);
    IF position('941' in v_body) > 0 THEN
      RAISE EXCEPTION '1092 rollback: the twelve-argument create_order carries 941''s referral patch. Restoring the ten-argument body would destroy the referral waiver 941 wrote into it, and no later file restores it. Carry 941 and 942 down first.';
    END IF;
  END IF;
END
$rollback$;

-- ─── 1. the two direct-delivery RPCs ─────────────────────────────────────
DO $rollback$
DECLARE
  v_sigs text[] := ARRAY[
    'public.request_delivery(numeric,numeric,text,numeric,numeric,text,text,numeric,text,text,text,boolean,text)',
    'public.request_courier_delivery(numeric,numeric,text,numeric,numeric,text,text,text,text)'
  ];
  v_sig text;
  v_oid oid;
  v_def text;
  v_new text;
  v_hits int;
  v_add text := E'  -- 788: these paths deliver to the rider, so the rider must be reachable.\n'
             || E'  IF public.delivery_contact_reason(v_uid) IS NOT NULL THEN\n'
             || E'    RETURN jsonb_build_object(\'ok\', false, \'reason\', public.delivery_contact_reason(v_uid));\n'
             || E'  END IF;\n';
BEGIN
  IF current_setting('delwaqty.rb1092_mode', true) = 'divergence_only' THEN
    RAISE NOTICE '1092 rollback: the RPC guard on this chain is 788''s, left in place';
    RETURN;
  END IF;
  FOREACH v_sig IN ARRAY v_sigs LOOP
    v_oid := to_regprocedure(v_sig);
    IF v_oid IS NULL THEN
      RAISE NOTICE '788 rollback: % missing, skipped', v_sig;
      CONTINUE;
    END IF;
    v_def := pg_get_functiondef(v_oid);
    IF position('788: these paths deliver to the rider' in v_def) = 0 THEN
      RAISE NOTICE '788 rollback: % carries no 788 guard, left alone', v_sig;
      CONTINUE;
    END IF;
    v_hits := (length(v_def) - length(replace(v_def, v_add, ''))) / length(v_add);
    IF v_hits <> 1 THEN
      RAISE EXCEPTION '788 rollback: % guard appears % times (expected 1) - body drifted', v_sig, v_hits;
    END IF;
    v_new := replace(v_def, v_add, '');
    EXECUTE v_new;
    IF position('788: these paths deliver to the rider' in pg_get_functiondef(v_oid)) > 0 THEN
      RAISE EXCEPTION '788 rollback: % kept the guard', v_sig;
    END IF;
  END LOOP;
END
$rollback$;

-- ─── 2. dispatch back to the profile-only recipient ──────────────────────
DO $rollback$
DECLARE
  v_oid oid := to_regprocedure('public._cashier_order_dispatch_core(uuid)');
  v_def text;
  v_new text;
  v_hits int;
  -- what 1092 installs
  v_cust_new text := E'  -- 788: the recipient on the order wins; the profile is the fallback for orders\n  -- created before this migration. The account phone is deliberately absent from both: the\n  -- captain assigned to the ride reads rides.recipient_phone (581:36-37, 653:174-183), so a\n  -- sign-up number the customer never gave for this order must not be written into it.\n  SELECT full_name, phone INTO v_customer\n';
  v_rep text := E'      -- 788: the recipient on the order wins; the profile is the fallback\n'
             || E'      -- for orders created before this migration. No account-phone term: see\n'
             || E'      -- the header of 1092.\n'
             || E'      coalesce(nullif(btrim(v_order.recipient_name), \'\'), v_customer.full_name),\n'
             || E'      coalesce((select p.phone from public.order_recipient_phones p\n'
             || E'                  where p.order_id = v_order.id),\n'
             || E'               nullif(btrim(v_customer.phone), \'\')),\n';
  -- 632's pre-image, which is where this ends
  v_788_sel text := E'  -- 788: contact_phone is the sign-up fallback the recipient gate accepts too,\n  -- so a rider approved by the gate always leaves with a number.\n  SELECT full_name, phone, contact_phone INTO v_customer\n';
  v_cust_old text := E'  SELECT full_name, phone INTO v_customer\n';
  v_old text := E'      v_customer.full_name,\n      v_customer.phone,\n';
BEGIN
  IF v_oid IS NULL THEN
    RAISE NOTICE '1092 rollback: _cashier_order_dispatch_core missing, skipped';
    RETURN;
  END IF;
  v_def := pg_get_functiondef(v_oid);
  IF position('788: the recipient on the order wins' in v_def) = 0 THEN
    RAISE NOTICE '1092 rollback: dispatch carries no recipient patch, left alone';
    RETURN;
  END IF;

  -- On the chain where 788 ran, the body to restore is 788's, not 632's pre-image: 1092 rewrote
  -- 788's text, and putting 632's back would remove a gate 788 installed and 1092 never owned.
  IF current_setting('delwaqty.rb1092_mode', true) = 'divergence_only' THEN
    IF position('contact_phone' in v_def) > 0 THEN
      RAISE NOTICE '1092 rollback: dispatch already carries 788''s text, left alone';
      RETURN;
    END IF;
    v_hits := (length(v_def) - length(replace(v_def, v_cust_new, ''))) / length(v_cust_new);
    IF v_hits <> 1 THEN
      RAISE EXCEPTION '1092 rollback: dispatch customer-select anchor appears % times (expected 1) - body drifted', v_hits;
    END IF;
    v_hits := (length(v_def) - length(replace(v_def, v_rep, ''))) / length(v_rep);
    IF v_hits <> 1 THEN
      RAISE EXCEPTION '1092 rollback: dispatch recipient block appears % times (expected 1) - body drifted', v_hits;
    END IF;
    v_new := replace(v_def, v_cust_new, v_788_sel);
    v_new := replace(v_new, v_rep, v_788_rep);
    IF v_new = v_def THEN
      RAISE EXCEPTION '1092 rollback: dispatch body was not changed';
    END IF;
    EXECUTE v_new;
    IF position('contact_phone' in pg_get_functiondef(v_oid)) = 0 THEN
      RAISE EXCEPTION '1092 rollback: 788''s account-phone term did not come back';
    END IF;
    RETURN;
  END IF;
  -- A body carrying the account phone is 788's own patch, which 1092 rewrites on the way in.
  -- Reversing it from here would be guessing at a body 1092 never installed.
  IF position('contact_phone' in v_def) > 0 THEN
    RAISE EXCEPTION '1092 rollback: dispatch carries the account phone - this is 788''s text, not 1092''s; refusing';
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_cust_new, ''))) / length(v_cust_new);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1092 rollback: dispatch customer-select anchor appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_rep, ''))) / length(v_rep);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1092 rollback: dispatch recipient block appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_new := replace(v_def, v_cust_new, v_cust_old);
  v_new := replace(v_new, v_rep, v_old);
  IF v_new = v_def THEN
    RAISE EXCEPTION '1092 rollback: dispatch body was not changed';
  END IF;
  EXECUTE v_new;
  v_def := pg_get_functiondef(v_oid);
  IF position('order_recipient_phones' in v_def) > 0 THEN
    RAISE EXCEPTION '1092 rollback: dispatch still reads the order recipient';
  END IF;
  IF position('v_customer.phone' in v_def) = 0 THEN
    RAISE EXCEPTION '1092 rollback: dispatch lost the profile phone';
  END IF;
END
$rollback$;

-- ─── 3. create_order back to the 10-arg, guardless body ──────────────────
DO $rollback$
DECLARE
  v_oid12 oid := to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)');
  v_oid10 oid := to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)');
  v_def text;
  v_new text;
  v_hits int;
  v_sig_new text := 'p_checkout_group_id uuid DEFAULT NULL::uuid, p_recipient_name text DEFAULT NULL::text, p_recipient_phone text DEFAULT NULL::text)';
  v_sig_old text := 'p_checkout_group_id uuid DEFAULT NULL::uuid)';
  v_decl_add text := E'  v_recipient_name text;\n  v_recipient_phone text;\n';
  v_cols_new text := E'      stock_decremented, checkout_group_id, recipient_name\n    ) values (';
  v_cols_old text := E'      stock_decremented, checkout_group_id\n    ) values (';
  v_vals_new text := E'      v_stock_touched, p_checkout_group_id, v_recipient_name\n    )\n    returning id into v_order_id;';
  v_vals_old text := E'      v_stock_touched, p_checkout_group_id\n    )\n    returning id into v_order_id;';
  v_guard text;
  v_phone_write text;
BEGIN
  IF current_setting('delwaqty.rb1092_mode', true) = 'divergence_only' THEN
    RAISE NOTICE '1092 rollback: the twelve-argument create_order is 788''s on this chain, left in place';
    RETURN;
  END IF;
  IF v_oid12 IS NULL THEN
    RAISE NOTICE '1092 rollback: the 12-arg create_order is missing, nothing to restore';
    RETURN;
  END IF;
  IF v_oid10 IS NOT NULL THEN
    RAISE EXCEPTION '788 rollback: both create_order overloads exist - refusing to guess';
  END IF;

  v_guard := $g$  -- 788: a delivery needs a reachable recipient. The typed value wins, then the
  -- profile phone, then the contact phone collected at sign-up (472).
  if p_delivery_latitude is not null and p_delivery_longitude is not null then
    select coalesce(nullif(btrim(p_recipient_name), ''), nullif(btrim(u.full_name), '')),
           coalesce(nullif(btrim(p_recipient_phone), ''), nullif(btrim(u.phone), ''), nullif(btrim(u.contact_phone), ''))
      into v_recipient_name, v_recipient_phone
      from public.users u
     where u.id = v_uid;
    v_recipient_phone := public._normalize_egypt_phone(v_recipient_phone);
    if coalesce(v_recipient_phone, '') !~ '^\+201[0125][0-9]{8}$' then
      raise exception 'RECIPIENT_PHONE_REQUIRED';
    end if;
    if v_recipient_name is null
       or btrim(v_recipient_name) = ''
       or lower(btrim(v_recipient_name)) = 'user' then
      raise exception 'RECIPIENT_NAME_REQUIRED';
    end if;
  end if;
$g$;

  v_phone_write := $g$  -- 788: the number is stored where the shop cannot read it (see the header).
  if v_recipient_phone is not null then
    insert into public.order_recipient_phones(order_id, phone)
    values (v_order_id, v_recipient_phone)
    on conflict (order_id) do update set phone = excluded.phone;
  end if;
$g$;

  v_def := pg_get_functiondef(v_oid12);
  IF position('788: a delivery needs a reachable recipient' in v_def) = 0 THEN
    RAISE EXCEPTION '788 rollback: the 12-arg create_order carries no 788 guard - body drifted';
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_guard, ''))) / length(v_guard);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '788 rollback: the create_order guard appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_phone_write, ''))) / length(v_phone_write);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '788 rollback: the create_order phone write appears % times (expected 1) - body drifted', v_hits;
  END IF;

  v_new := replace(v_def, E'\n' || v_phone_write, '');
  v_new := replace(v_new, v_guard, '');
  v_new := replace(v_new, v_sig_new, v_sig_old);
  v_new := replace(v_new, v_decl_add, '');
  v_new := replace(v_new, v_cols_new, v_cols_old);
  v_new := replace(v_new, v_vals_new, v_vals_old);

  EXECUTE 'DROP FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)';
  EXECUTE v_new;
  REVOKE ALL ON FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid) FROM PUBLIC, anon;
  GRANT EXECUTE ON FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid) TO authenticated;

  IF to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)') IS NOT NULL THEN
    RAISE EXCEPTION '788 rollback: the 12-arg create_order survived the drop';
  END IF;
  IF position('RECIPIENT_PHONE_REQUIRED' in pg_get_functiondef('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '788 rollback: create_order kept the recipient guard';
  END IF;
END
$rollback$;

-- ─── 4. the private table's policy and helpers ───────────────────────────
DO $rollback$
BEGIN
  IF current_setting('delwaqty.rb1092_mode', true) = 'divergence_only' THEN
    RAISE NOTICE '1092 rollback: the policy and the two helpers are 788''s on this chain, left in place';
    RETURN;
  END IF;
  DROP POLICY IF EXISTS order_recipient_phones_party ON public.order_recipient_phones;
  DROP FUNCTION IF EXISTS public._order_recipient_phone_visible(uuid);
  DROP FUNCTION IF EXISTS public.delivery_contact_reason(uuid);
END
$rollback$;

-- ─── 5. the one-way door, named where it is opened ───────────────────────
-- The applier has no rollback path: the only statement that writes its ledger is an INSERT, and
-- plan() refuses any file at or below the high-water. So this rollback removes the change and
-- leaves the 1092 row, which means 1092 cannot be re-applied by the applier afterwards. That is
-- read here, not assumed, and the instruction is printed only when the row is actually there.
DO $rollback$
DECLARE
  v_row boolean;
  v_hw bigint;
BEGIN
  IF to_regclass('supabase_migrations.schema_migrations') IS NULL THEN
    RAISE NOTICE '1092 rollback: this database has no migration registry table, so this file did not read it and says nothing about what it holds';
    RETURN;
  END IF;
  SELECT EXISTS (SELECT 1 FROM supabase_migrations.schema_migrations WHERE version = '1092') INTO v_row;
  SELECT coalesce(max((regexp_match(version, '^([0-9]+)'))[1]::bigint), 0)
    INTO v_hw FROM supabase_migrations.schema_migrations WHERE version ~ '^[0-9]';
  IF v_row THEN
    RAISE NOTICE 'ACTION REQUIRED, once this rollback has COMMITTED: the 1092 row is still in supabase_migrations.schema_migrations and the high-water is %, so the applier WILL NOT re-apply 1092. To put the recipient gate back through the applier, delete that row first: DELETE FROM supabase_migrations.schema_migrations WHERE version = ''1092''; and expect DELETE 1 - a DELETE 0 now means the row went between this read and your delete, which someone should ask about. Confirm this rollback committed first: if the connection died at COMMIT, removing the row now leaves the objects gone and the next deployment selects 1092 again.', v_hw;
  ELSE
    RAISE NOTICE '1092 rollback: there is no 1092 row in supabase_migrations.schema_migrations and the high-water is %, so this file did not need to warn about re-applying it', v_hw;
  END IF;
END
$rollback$;

NOTIFY pgrst, 'reload schema';
