-- 1092: carries 788's recipient contact gate above the applied high-water mark.
--
-- WHY THIS FILE EXISTS. Production's high-water passed 788's number, and no route can apply a
-- file at or below the high-water: tool/apply_migration.py refuses it by design and the
-- registry cannot be rewritten to say otherwise. 788 was never applied there, so the
-- twelve-parameter create_order, the recipient columns and order_recipient_phones are all
-- absent. 941:85 asserts the twelve-argument create_order, and 942 needs the same, so both
-- refuse until this carrier runs. This carrier installs the same objects through a number the
-- applier will run, and leaves alone any database where a later file already owns them.
--
-- PROVENANCE. The text below is byte for byte the text of
-- supabase/migrations/788_delivery_recipient_contact.sql, header and all, under this one. 788
-- remains the original: if the two files ever disagree, this file is the one that is wrong - with
-- one exception, the guard named under THE SECOND DIVERGENCE below, where 788's own text is the
-- defect and this file is right. There is no body hash in this carrier because 788 patches bodies
-- by anchor rather than installing a pinned one, and each of its four DO blocks proves its own
-- result by re-reading the definition it just patched.
--
-- THE FIRST OF TWO DIVERGENCES FROM 788, deliberate. 788's dispatch patch (788:332 and
-- :344-350) puts users.contact_phone at the end of the coalesce that fills rides.recipient_phone
-- for an order with no stored and no profile recipient phone. This file does not. The captain
-- assigned to the ride reads rides.recipient_phone twice over: directly, through the "rides
-- participant read" policy (581:36-37, driver_id = the caller's driver row), and through the
-- deliveries view, whose customer_phone branch hands the assigned driver
-- COALESCE(r.recipient_phone, u.phone, '') (653:174-183). That is one column with three readers
-- (the merchant's order reads, the captain's direct participant read, and the deliveries view), so
-- confining the number to the merchant on this path is not merely unproven, it is impossible: a
-- sign-up number the customer never gave for that order would reach a driver who has no
-- relationship with them. The term is therefore removed, not masked.
--
-- THE SECOND DIVERGENCE, and the one exception to the provenance rule above. 788's guard at
-- 788:301 tests the raw body for 'recipient_name, recipient_phone', and on this body that needle
-- cannot match: the INSERT writes one column per line, so the comma-and-space form never occurs
-- and the refusal is a guard that can never fire. This file normalises the body's whitespace
-- first (:442) and tests the normalised copy (:443), so the check can fail when it should. Here
-- 788 is wrong and this file is right; a reader who reverts this to match 788 restores a guard
-- that never refuses.
--
-- ROLLBACK. supabase/rollback/1092_delivery_recipient_contact_restore_rollback.sql reverses
-- every function this file replaces and drops the policy and the two helpers. It does NOT
-- drop orders.recipient_name or order_recipient_phones: those hold real recipient details,
-- and 788's rollback made the same choice for the same reason.
--
-- What removing it costs, plainly: an order created before 788, with no stored recipient phone
-- and no profile phone, now dispatches with an empty recipient number and the captain cannot call
-- the customer. Orders created after 788 are unaffected - their number is stored in
-- order_recipient_phones at creation (:284-290) and is the first term of the coalesce, so the
-- gate's own fallback still reaches the ride for a new order. The creation-time fallback at :268
-- is untouched for the same reason: there the sign-up number becomes the order's own recipient
-- phone, which is what the customer's order carries to the captain by design.
--
-- THE BOUNDARY, stated so it is not mistaken for a leak. The rule is not that a captain never
-- sees a phone number. It is that a captain reaches the number that belongs to the order he is
-- carrying, so he can deliver it, and nothing else: a sign-up number becoming that order's
-- recipient phone is that case exactly, and without it the captain cannot call the customer and
-- the order does not arrive. What must never happen is a captain reading a shop's contact phone
-- given for another purpose, or reading any number on an order that is not his.
--
-- 788 also runs at its own number on a fresh chain, so block 4 below strips 788's term when it
-- finds it already applied and refuses to leave it: both apply paths end in the same body, and
-- the block asserts that end state rather than assuming it.

-- THE ONE DESTRUCTIVE STATEMENT IN THE SET, named rather than buried.
-- `ALTER TABLE public.orders DROP COLUMN IF EXISTS recipient_phone` at 788:85 removes a column
-- if it is there. It carries no data this repository knows how to lose. The column came from an
-- earlier draft of 788 itself, and 788:82-84 says so in those words: "An earlier draft of this
-- same migration put the number on orders. It never shipped anywhere, and it must not survive:
-- see the header." No migration in the tree adds orders.recipient_phone - checked across all 437
-- files at ae16a8458 - the baseline's orders table has neither recipient_phone nor
-- recipient_name, and the phone that carries live data is rides.recipient_phone, created in the
-- baseline at :146, left alone here and still under 653's unmask rule.
--
-- So the drop is a no-op on any database that ran shipped migrations only, and it exists to
-- remove the column on a database where somebody applied the draft by hand. That last case is
-- the one this repository cannot prove, and it is why this paragraph is here rather than in a
-- comment nobody reads: if the column does exist on production with values in it, those values
-- were written by a draft nobody recorded and the DROP deletes them. One read settles it before
-- the restore pass runs - does information_schema.columns carry a row for
-- (orders, recipient_phone). If it does, stop and move those values into
-- order_recipient_phones ahead of the drop instead of running this file as it stands.
--
-- MEASURED, not inferred. On production, 2026-12-07, information_schema reports no
-- (orders, recipient_phone) column at all - count zero, read by the production lane and
-- reported as a count only. The drop has nothing to delete there, and this paragraph is the
-- record of that measurement so the next reader does not have to re-derive it or take the
-- comment's word for it.
--
-- NO REGISTRY ROW FOR 788 IS WRITTEN. A gap is a record problem, not an ordering problem, and a
-- 788 row would say it ran in order when it did not. The gap stays a gap, and no file in this tree
-- records it: this paragraph is the record. (This header used to point at
-- docs/MIGRATION_NUMBERS.md, which does not exist in the tree.)
--
-- ORDER. Two different orders, and only the second one can strand this file.
--
-- This is the only file of the restore pass in this change. The pass was planned as three -
-- 1091, this one, and the 875 carrier - and the 875 carrier has since landed on master as
-- 878_admin_default_permissions_by_level_restore.sql, so it is not carried here and must not be
-- re-cut. That says nothing about the chain, which is where the trap is.
--
-- THE REAL CONSTRAINT, stated as the applier enforces it rather than as a preference: 1092 must
-- be applied in the same run as 941 and 942, or in a run after them. Never alone. Three facts
-- make that so.
--   * tool/apply_migration.py refuses any file at or below the registry high-water. 39-42
--     describes the refusal and plan() at 932-933 is the refusal itself (`migration.digits <=
--     hw`). The high-water is the highest version ever recorded, the maximum of the leading
--     digits (HIGH_WATER_SQL, 210-213), so the moment a 1092 row exists the high-water is 1092
--     and both 941 and 942 are at or below it. From then on no run applies either of them.
--   * Nothing in the applier lowers that number again. It has no rollback path and no statement
--     that deletes a registry row: the only statement that writes to the ledger is the INSERT at
--     881-890, and the guard the batch runs before the file re-checks the same high-water inside
--     the transaction (869-871). So a rolled-back 1092 keeps its row, keeps the high-water at
--     1092, and cannot itself be re-applied - the already-recorded refusal at 927-931.
--   * 1092 installs the twelve-argument create_order that 941 asserts before it patches
--     anything: 941:65-74 reads prosrc for exactly that signature and pins it at len 15741, md5
--     7f210adc14f659b4d2179427c7d0269d, measured on a database built by applying every migration
--     in order (941:42-57). 941 creates public.referral_free_deliveries (941:103), and 942:30-32
--     refuses to run until that table exists.
--
-- WHICH ORDERING IS AVAILABLE DEPENDS ON ONE FACT: whether 788 ran here, because 941 cannot run
-- without the twelve-argument function that 788 installs.
--   * 788 applied - a fresh chain, where 788 runs at its own number below 941. 941 and 942 are
--     applicable on their own: apply them first and this file afterwards, or put all three in one
--     run. The applier requires ascending order inside a run (915-916), so it puts 941 and 942
--     ahead of 1092 anyway, which is the order they need.
--   * 788 never applied - production, unless its registry says otherwise. 941 cannot run before
--     this file at all. Its A0 casts
--     public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text) to
--     regprocedure at 941:66, and that cast raises 42883 when the function is absent, before
--     941:68's own message can fire; 942 then has no table to index. So 1092 goes first here, and
--     the run that carries it cannot also carry 941 and 942. THAT CASE IS NOT SOLVED BY THIS
--     FILE: once 1092 is recorded, 941 and 942 need carriers of their own above 1092, the same
--     way 788 and 875 needed this one.
--
-- So: safe in a run that also carries 941 and 942 on a database where 788 already ran, and on a
-- database where 788 never ran it closes the door on both of them. Do not run it alone there.
--
-- Idempotent, and it says so itself: each of the four DO blocks returns early when the work it
-- would do is already visible - the twelve-argument function and no ten-argument one for the
-- create_order patch, its own marker comment for the dispatch and request patches - and the
-- final block is a postcheck on the end state. No top-level BEGIN/COMMIT (the applier wraps the
-- file).

-- 788: a delivery cannot be created without a recipient phone and a name.
--
-- Finding (simulation lab 2026-12-05, confirmed on prod): a fresh account is
-- created with full_name 'User' and no phone, nothing asks for one, and nothing
-- stops an order without one. A real order was placed by a phone-less user and
-- merchant_dispatch_order_driver built the ride with recipient_phone NULL and
-- recipient_name 'User'. On prod 24 of 37 users have no phone and 30 of 34
-- delivery rides carry a null recipient_phone, so a captain routinely reaches a
-- door with nobody to call.
--
-- Owner rule (main, 2026-12-05): a delivery order cannot be created without a
-- recipient phone and a name.
--
-- What this file does
--   1. orders.recipient_name: the name belongs to the DELIVERY, not to the
--      account. users.phone carries a UNIQUE index on the normalized number
--      (388), so a number shared by a family cannot be written onto two
--      accounts by design. A per-delivery name covers the ordinary village case
--      of ordering for a neighbour or a parent without breaking that binding.
--   2. The PHONE does not go on orders. A merchant owner can SELECT - and,
--      through orders_update_merchant_owner, UPDATE - every order row of their
--      shop (000_baseline policies, kept by 361/426), so a phone column there
--      would hand a customer's number to the shop with no consent check, which
--      is exactly what 640's _order_number_shared regime exists to prevent.
--      The number therefore lives in public.order_recipient_phones, a table
--      with RLS and no merchant policy: only the customer who placed the order
--      and the captain assigned to its ride can read a row, and the captain
--      only while the order is still live. Nothing but a SECURITY DEFINER
--      function writes it.
--   3. create_order takes p_recipient_name / p_recipient_phone. Resolution is
--      explicit: what the customer typed, else the profile phone, else the
--      contact phone collected at sign-up (472). The number is normalized with
--      _normalize_egypt_phone and must be an Egyptian MOBILE (010/011/012/015),
--      not a landline, otherwise
--      RECIPIENT_PHONE_REQUIRED. The name must be present and must not be the
--      'User' placeholder, otherwise RECIPIENT_NAME_REQUIRED. Both are raised as
--      plain codes (P0001) so the customer app maps them to Arabic.
--   4. The guard runs only for a DELIVERY (both delivery coordinates present)
--      and only at the last moment, immediately before the order row is
--      written: a pickup order needs no door to reach, and every earlier
--      rejection keeps its existing precedence (672's reach gate, EMPTY_CART,
--      stock, min order, coupons) so no published behaviour moves.
--   5. Dispatch puts the order's recipient on the ride. Since 632 the ride
--      insert lives in _cashier_order_dispatch_core(uuid), which both
--      merchant_dispatch_order_driver and cashier_dispatch_order call, so the
--      core is what this file patches; the wrappers keep their authorization
--      checks untouched. The profile is the fallback for orders created before
--      this migration, and the sign-up contact phone (472) is the fallback
--      behind that - the same chain the gate uses, so passing the gate always
--      puts a number on the ride.
--   6. request_delivery and request_courier_delivery (the direct-delivery
--      paths, where the rider is the recipient) refuse with the same code when
--      the caller has no usable contact. The helper they use,
--      delivery_contact_reason(uuid), is NOT executable by authenticated: it
--      answers for whatever account id it is given, so exposing it would let
--      any signed-in caller probe a known UUID for a phone-readiness signal.
--      The two RPCs are SECURITY DEFINER and call it as the owner.
--   7. The 10-arg create_order is dropped and a 12-arg one takes its place:
--      PostgREST must never see two overloads. Named-argument calls that send
--      only the old ten still resolve, because the new parameters are
--      defaulted, so published builds keep working.
--
-- Existing rows are untouched: no phone is invented and no historical ride is
-- rewritten. A phone-less account is asked for a number at its next checkout,
-- prefilled from the contact phone it already gave at sign-up.
--
-- Deliberate limit, stated plainly: rides.recipient_phone keeps 653's existing
-- unmask rule (rider, assigned captain, the delivery's merchant owner/active
-- staff, and a region-scoped admin). 788 does not widen it and does not tighten
-- it - a shop arranging a dispatch still sees the number on the ride it is
-- dispatching. Tightening 653 is a separate owner decision with its own tests.
--
-- Apply order: after 673 (the 10-arg create_order is its shape), 672 (its
-- platform reach fallback is preserved by the anchor patch below) and 632/613
-- (the dispatch core this file re-points). No top-level BEGIN/COMMIT: the
-- applier wraps the batch.
--
-- Rollback: supabase/rollback/788_delivery_recipient_contact_rollback.sql

-- ─── 1. the name lives on the order; the phone lives in its own table ────
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS recipient_name text;

-- An earlier draft of this same migration put the number on orders. It never
-- shipped anywhere, and it must not survive: see the header.
ALTER TABLE public.orders DROP COLUMN IF EXISTS recipient_phone;

CREATE TABLE IF NOT EXISTS public.order_recipient_phones (
  order_id uuid PRIMARY KEY REFERENCES public.orders(id) ON DELETE CASCADE,
  phone text NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

COMMENT ON TABLE public.order_recipient_phones IS
  '788: the phone a delivery is handed over at. Readable by the customer who '
  'placed the order and by the captain assigned to its live ride; no merchant '
  'or staff policy, because orders is merchant-readable and this is not.';

ALTER TABLE public.order_recipient_phones ENABLE ROW LEVEL SECURITY;

-- One predicate, so the policy and the test cannot drift apart. It runs as the
-- owner on purpose: inside an RLS policy a join to orders would itself be
-- filtered by orders RLS, and the captain holds no orders policy at all.
CREATE OR REPLACE FUNCTION public._order_recipient_phone_visible(p_order_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
  SELECT EXISTS (
           SELECT 1 FROM public.orders o
            WHERE o.id = p_order_id AND o.user_id = auth.uid()
         )
      OR EXISTS (
           SELECT 1
             FROM public.rides r
             JOIN public.drivers d ON d.id = r.driver_id
             JOIN public.orders o2 ON o2.id = r.order_id
            WHERE r.order_id = p_order_id
              AND d.user_id = auth.uid()
              AND public._order_is_live(o2.status)
         );
$fn$;
REVOKE ALL ON FUNCTION public._order_recipient_phone_visible(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._order_recipient_phone_visible(uuid) TO authenticated, service_role;

DROP POLICY IF EXISTS order_recipient_phones_party ON public.order_recipient_phones;
CREATE POLICY order_recipient_phones_party ON public.order_recipient_phones
  AS PERMISSIVE FOR SELECT TO authenticated
  USING (public._order_recipient_phone_visible(order_id));

REVOKE ALL ON public.order_recipient_phones FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.order_recipient_phones TO authenticated;
GRANT ALL ON public.order_recipient_phones TO service_role;

-- ─── 2. one place that answers "can this caller be reached at the door?" ──
CREATE OR REPLACE FUNCTION public.delivery_contact_reason(p_user_id uuid)
 RETURNS text
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_name text;
  v_phone text;
BEGIN
  IF p_user_id IS NULL THEN
    RETURN 'RECIPIENT_PHONE_REQUIRED';
  END IF;
  SELECT u.full_name,
         COALESCE(NULLIF(btrim(u.phone), ''), NULLIF(btrim(u.contact_phone), ''))
    INTO v_name, v_phone
    FROM public.users u
   WHERE u.id = p_user_id;
  IF NOT FOUND THEN
    RETURN 'RECIPIENT_PHONE_REQUIRED';
  END IF;
  -- 788 review: a landline is not a number a captain can reach. Egypt's
  -- mobile prefixes are 010, 011, 012 and 015; 013/014 and the landline
  -- prefixes (02, 03, ...) are refused.
  IF COALESCE(public._normalize_egypt_phone(v_phone), '') !~ '^\+201[0125][0-9]{8}$' THEN
    RETURN 'RECIPIENT_PHONE_REQUIRED';
  END IF;
  IF v_name IS NULL OR btrim(v_name) = '' OR lower(btrim(v_name)) = 'user' THEN
    RETURN 'RECIPIENT_NAME_REQUIRED';
  END IF;
  RETURN NULL;
END
$fn$;
-- Not for authenticated: the argument is an arbitrary account id, so a direct
-- grant would let any signed-in caller probe a known UUID. The two direct
-- delivery RPCs below are SECURITY DEFINER and reach it as the owner.
REVOKE ALL ON FUNCTION public.delivery_contact_reason(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.delivery_contact_reason(uuid) TO service_role;

-- ─── 3. create_order: the recipient is a parameter, and it is required ────
DO $apply$
DECLARE
  v_oid10 oid := to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)');
  v_oid12 oid := to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)');
  v_def   text;
  v_new   text;
  v_norm  text;
  v_hits  int;
  v_sig_old text := 'p_checkout_group_id uuid DEFAULT NULL::uuid)';
  v_sig_new text := 'p_checkout_group_id uuid DEFAULT NULL::uuid, p_recipient_name text DEFAULT NULL::text, p_recipient_phone text DEFAULT NULL::text)';
  v_decl_anchor text := E'  v_credit numeric := 0;\n';
  v_decl_add text := E'  v_recipient_name text;\n  v_recipient_phone text;\n';
  v_insert_anchor text := E'  insert into public.orders (\n';
  v_cols_old text := E'      stock_decremented, checkout_group_id\n    ) values (';
  v_cols_new text := E'      stock_decremented, checkout_group_id, recipient_name\n    ) values (';
  v_vals_old text := E'      v_stock_touched, p_checkout_group_id\n    )\n    returning id into v_order_id;';
  v_vals_new text := E'      v_stock_touched, p_checkout_group_id, v_recipient_name\n    )\n    returning id into v_order_id;';
  v_guard text;
  v_phone_write text;
BEGIN
  IF v_oid12 IS NOT NULL AND v_oid10 IS NULL THEN
    RAISE NOTICE '788: already applied';
    RETURN;
  END IF;
  IF v_oid10 IS NULL THEN
    RAISE EXCEPTION '788 A0: create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid) missing';
  END IF;

  -- Late by design: every earlier rejection (672 reach, EMPTY_CART, stock,
  -- min order, coupons, 673 group rules) keeps its precedence, so no published
  -- error code moves. Delivery only: a pickup order has no door to reach.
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

  v_def := pg_get_functiondef(v_oid10);
  IF position('788: a delivery needs a reachable recipient' in v_def) > 0 THEN
    RAISE EXCEPTION '788: the 10-arg create_order already carries the recipient guard';
  END IF;
  -- exact-count anchors: the body must be the shape this file patches
  v_hits := (length(v_def) - length(replace(v_def, v_sig_old, ''))) / length(v_sig_old);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '788 A0: create_order signature anchor appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_decl_anchor, ''))) / length(v_decl_anchor);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '788 A0: create_order declare anchor appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_insert_anchor, ''))) / length(v_insert_anchor);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '788 A0: create_order insert anchor appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_cols_old, ''))) / length(v_cols_old);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '788 A0: create_order insert-columns anchor appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_vals_old, ''))) / length(v_vals_old);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '788 A0: create_order insert-values anchor appears % times (expected 1) - body drifted', v_hits;
  END IF;

  v_new := replace(v_def, v_sig_old, v_sig_new);
  v_new := replace(v_new, v_decl_anchor, v_decl_anchor || v_decl_add);
  v_new := replace(v_new, v_insert_anchor, v_guard || v_insert_anchor);
  v_new := replace(v_new, v_cols_old, v_cols_new);
  v_new := replace(v_new, v_vals_old, v_vals_new || E'\n' || v_phone_write);
  IF v_new = v_def THEN
    RAISE EXCEPTION '788: create_order body was not changed';
  END IF;

  -- One function, one signature: the 10-arg goes away so PostgREST can never
  -- see two overloads. Grants do not survive a DROP, so they are re-set here.
  EXECUTE 'DROP FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)';
  EXECUTE v_new;
  REVOKE ALL ON FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text) FROM PUBLIC, anon;
  GRANT EXECUTE ON FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text) TO authenticated;

  -- ─── postchecks ────────────────────────────────────────────────────────
  IF to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '788: the 10-arg create_order survived the drop';
  END IF;
  IF to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)') IS NULL THEN
    RAISE EXCEPTION '788: the 12-arg create_order was not created';
  END IF;
  v_def := pg_get_functiondef('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)'::regprocedure);
  IF position('RECIPIENT_PHONE_REQUIRED' in v_def) = 0
     OR position('RECIPIENT_NAME_REQUIRED' in v_def) = 0 THEN
    RAISE EXCEPTION '788: create_order lost the recipient guard';
  END IF;
  -- Review: a landline is not a number a captain can reach. Egypt's mobile
  -- prefixes are 010/011/012/015, and the guard must refuse anything else.
  IF position('^\+201[0125][0-9]{8}$' in v_def) = 0 THEN
    RAISE EXCEPTION '788: the reachability check no longer requires an Egyptian mobile prefix';
  END IF;
  IF position('order_recipient_phones' in v_def) = 0 THEN
    RAISE EXCEPTION '788: create_order does not store the recipient phone in its own table';
  END IF;
  IF position('recipient_name' in v_def) = 0 THEN
    RAISE EXCEPTION '788: create_order does not store the recipient name on the order';
  END IF;
  -- An absence check cannot fire on a layout. This body writes its INSERT column
  -- list one column per line, so a needle carrying a comma and a space never
  -- matches the raw text and the refusal below would be a guard that never
  -- refuses - 788:301 on master has exactly that shape and cannot fire. So the
  -- body is normalised first, and the positive check above (the phone now lives
  -- in order_recipient_phones) is what proves the replacement actually happened.
  v_norm := regexp_replace(v_def, '[[:space:]]+', ' ', 'g');
  IF position('recipient_name, recipient_phone' in v_norm) > 0 THEN
    RAISE EXCEPTION '788: create_order still writes the phone onto the order row';
  END IF;
  -- the earlier rules must still be there
  IF position('672: platform-wide fallback' in v_def) = 0
     OR position('DELIVERY_OUT_OF_ZONE' in v_def) = 0 THEN
    RAISE EXCEPTION '788: create_order lost the 672 reach gate';
  END IF;
  IF position('checkout_group_id' in v_def) = 0
     OR position('INVALID_IDEMPOTENCY_KEY' in v_def) = 0 THEN
    RAISE EXCEPTION '788: create_order lost the 673 group / 566 key guards';
  END IF;
  IF NOT has_function_privilege('authenticated',
        'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '788: authenticated lost EXECUTE on create_order';
  END IF;
  IF has_function_privilege('anon',
        'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '788: create_order is executable by anon';
  END IF;
END
$apply$;

-- ─── 4. dispatch: the ride carries the order's recipient ─────────────────
--
-- Two states arrive here and both must leave the same body: 632's text, on a database where 788
-- never ran, and 788's own patched text, on a fresh chain where 788 ran at its own number below
-- this one. The second state is why this block does not simply return when it finds 788's marker:
-- 788's text carries the account-phone term the header removes, and returning early would leave
-- the fresh chain and production with different dispatch bodies.
DO $apply$
DECLARE
  v_oid oid := to_regprocedure('public._cashier_order_dispatch_core(uuid)');
  v_def text;
  v_new text;
  v_hits int;
  -- 632's pre-image: the plain select and the two column references.
  v_cust_old text := E'  SELECT full_name, phone INTO v_customer\n';
  v_old text := E'      v_customer.full_name,\n      v_customer.phone,\n';
  -- 788's own patch, which a fresh chain already carries.
  v_788_sel text := E'  -- 788: contact_phone is the sign-up fallback the recipient gate accepts too,\n  -- so a rider approved by the gate always leaves with a number.\n  SELECT full_name, phone, contact_phone INTO v_customer\n';
  v_788_rep text := E'      -- 788: the recipient on the order wins; the profile is the fallback\n'
                 || E'      -- for orders created before this migration.\n'
                 || E'      coalesce(nullif(btrim(v_order.recipient_name), \'\'), v_customer.full_name),\n'
                 || E'      coalesce((select p.phone from public.order_recipient_phones p\n'
                 || E'                  where p.order_id = v_order.id),\n'
                 || E'               nullif(btrim(v_customer.phone), \'\'),\n'
                 || E'               nullif(btrim(v_customer.contact_phone), \'\')),\n';
  -- what this file installs, on either path
  v_cust_new text := E'  -- 788: the recipient on the order wins; the profile is the fallback for orders\n  -- created before this migration. The account phone is deliberately absent from both: the\n  -- captain assigned to the ride reads rides.recipient_phone (581:36-37, 653:174-183), so a\n  -- sign-up number the customer never gave for this order must not be written into it.\n  SELECT full_name, phone INTO v_customer\n';
  v_rep text := E'      -- 788: the recipient on the order wins; the profile is the fallback\n'
             || E'      -- for orders created before this migration. No account-phone term: see\n'
             || E'      -- the header of 1092.\n'
             || E'      coalesce(nullif(btrim(v_order.recipient_name), \'\'), v_customer.full_name),\n'
             || E'      coalesce((select p.phone from public.order_recipient_phones p\n'
             || E'                  where p.order_id = v_order.id),\n'
             || E'               nullif(btrim(v_customer.phone), \'\')),\n';
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '788 A0: _cashier_order_dispatch_core(uuid) missing';
  END IF;
  v_def := pg_get_functiondef(v_oid);

  IF position('788: the recipient on the order wins' in v_def) > 0 THEN
    IF position('contact_phone' in v_def) = 0 THEN
      RAISE NOTICE '788: dispatch already patched and free of the account phone';
      RETURN;
    END IF;
    v_hits := (length(v_def) - length(replace(v_def, v_788_sel, ''))) / length(v_788_sel);
    IF v_hits <> 1 THEN
      RAISE EXCEPTION '788 A0: 788''s dispatch patch is present but its customer-select anchor appears % times (expected 1) - body drifted', v_hits;
    END IF;
    v_hits := (length(v_def) - length(replace(v_def, v_788_rep, ''))) / length(v_788_rep);
    IF v_hits <> 1 THEN
      RAISE EXCEPTION '788 A0: 788''s dispatch patch is present but its recipient block appears % times (expected 1) - body drifted', v_hits;
    END IF;
    v_new := replace(v_def, v_788_sel, v_cust_new);
    v_new := replace(v_new, v_788_rep, v_rep);
    IF v_new = v_def THEN
      RAISE EXCEPTION '788: dispatch body was not changed';
    END IF;
    EXECUTE v_new;
  ELSE
    v_hits := (length(v_def) - length(replace(v_def, v_cust_old, ''))) / length(v_cust_old);
    IF v_hits <> 1 THEN
      RAISE EXCEPTION '788 A0: dispatch customer-select anchor appears % times (expected 1) - body drifted', v_hits;
    END IF;
    v_hits := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
    IF v_hits <> 1 THEN
      RAISE EXCEPTION '788 A0: dispatch recipient anchor appears % times (expected 1) - body drifted', v_hits;
    END IF;
    v_new := replace(v_def, v_cust_old, v_cust_new);
    v_new := replace(v_new, v_old, v_rep);
    IF v_new = v_def THEN
      RAISE EXCEPTION '788: dispatch body was not changed';
    END IF;
    EXECUTE v_new;
  END IF;

  v_def := pg_get_functiondef(v_oid);
  IF position('788: the recipient on the order wins' in v_def) = 0 THEN
    RAISE EXCEPTION '788: dispatch lost the order recipient';
  END IF;
  IF position('order_id' in v_def) = 0 THEN
    RAISE EXCEPTION '788: dispatch lost its order link';
  END IF;
  -- the point of this file: the account phone is not in the ride write on either path
  IF position('contact_phone' in v_def) > 0 THEN
    RAISE EXCEPTION '788: dispatch still carries the account phone - the captain would read it';
  END IF;
  -- the wrappers keep their authorization; this file never touched them
  IF position('_cashier_order_dispatch_core' in pg_get_functiondef('public.merchant_dispatch_order_driver(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '788: merchant_dispatch_order_driver no longer calls the core';
  END IF;
END
$apply$;

-- ─── 5. the direct-delivery RPCs: the rider is the recipient ─────────────
DO $apply$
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
  v_old text := E'  IF v_uid IS NULL THEN\n    RETURN jsonb_build_object(\'ok\', false, \'reason\', \'UNAUTHENTICATED\');\n  END IF;\n';
  v_add text := E'  -- 788: these paths deliver to the rider, so the rider must be reachable.\n'
             || E'  IF public.delivery_contact_reason(v_uid) IS NOT NULL THEN\n'
             || E'    RETURN jsonb_build_object(\'ok\', false, \'reason\', public.delivery_contact_reason(v_uid));\n'
             || E'  END IF;\n';
BEGIN
  FOREACH v_sig IN ARRAY v_sigs LOOP
    v_oid := to_regprocedure(v_sig);
    IF v_oid IS NULL THEN
      RAISE EXCEPTION '788 A0: % missing', v_sig;
    END IF;
    v_def := pg_get_functiondef(v_oid);
    IF position('788: these paths deliver to the rider' in v_def) > 0 THEN
      RAISE NOTICE '788: % already patched', v_sig;
      CONTINUE;
    END IF;
    v_hits := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
    IF v_hits <> 1 THEN
      RAISE EXCEPTION '788 A0: % unauthenticated anchor appears % times (expected 1) - body drifted', v_sig, v_hits;
    END IF;
    v_new := replace(v_def, v_old, v_old || v_add);
    EXECUTE v_new;
    v_def := pg_get_functiondef(v_oid);
    IF position('788: these paths deliver to the rider' in v_def) = 0 THEN
      RAISE EXCEPTION '788: % lost the recipient guard', v_sig;
    END IF;
  END LOOP;
END
$apply$;

-- ─── 6. postchecks for the data surface ──────────────────────────────────
DO $apply$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_attribute
                  WHERE attrelid = 'public.orders'::regclass
                    AND attname = 'recipient_name' AND NOT attisdropped) THEN
    RAISE EXCEPTION '788: orders.recipient_name is missing';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_attribute
              WHERE attrelid = 'public.orders'::regclass
                AND attname = 'recipient_phone' AND NOT attisdropped) THEN
    RAISE EXCEPTION '788: orders.recipient_phone exists - the shop could read a customer number';
  END IF;
  IF to_regclass('public.order_recipient_phones') IS NULL THEN
    RAISE EXCEPTION '788: order_recipient_phones is missing';
  END IF;
  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.order_recipient_phones'::regclass) THEN
    RAISE EXCEPTION '788: order_recipient_phones has no row level security';
  END IF;
  IF (SELECT count(*) FROM pg_policy WHERE polrelid = 'public.order_recipient_phones'::regclass) <> 1 THEN
    RAISE EXCEPTION '788: order_recipient_phones carries an unexpected policy set';
  END IF;
  -- A count is not a check. One policy of USING (true) passes the count above and opens the table
  -- this file exists to confine, so the qual itself is asserted, the way 563 pins its pre-image
  -- (563:55-59). polcmd 'r' is SELECT.
  IF NOT EXISTS (
       SELECT 1 FROM pg_policy
        WHERE polrelid = 'public.order_recipient_phones'::regclass
          AND polcmd = 'r'
          AND position('_order_recipient_phone_visible' in pg_get_expr(polqual, polrelid)) > 0) THEN
    RAISE EXCEPTION '788: the one policy on order_recipient_phones is not the visibility predicate (found: %)',
      COALESCE((SELECT pg_get_expr(polqual, polrelid) FROM pg_policy
                 WHERE polrelid = 'public.order_recipient_phones'::regclass), 'nothing');
  END IF;
  IF has_table_privilege('anon', 'public.order_recipient_phones', 'SELECT') THEN
    RAISE EXCEPTION '788: anon can read order_recipient_phones';
  END IF;
  IF has_table_privilege('authenticated', 'public.order_recipient_phones', 'INSERT')
     OR has_table_privilege('authenticated', 'public.order_recipient_phones', 'UPDATE')
     OR has_table_privilege('authenticated', 'public.order_recipient_phones', 'DELETE') THEN
    RAISE EXCEPTION '788: a client can write order_recipient_phones';
  END IF;
  IF has_function_privilege('authenticated', 'public.delivery_contact_reason(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '788: authenticated can probe delivery_contact_reason for any account id';
  END IF;
END
$apply$;

NOTIFY pgrst, 'reload schema';
