-- 987_merchant_finance_region.sql
-- forward
--
-- WHAT THIS DOES
--   A shop's money is governed by a region, and that region must not be a field
--   the merchant can move. Two things are separated:
--
--     merchants.finance_region_id   the verified finance region. Admin-only: the
--                                   sensitive-fields guard refuses a client write,
--                                   so a merchant editing their pin cannot move it.
--     merchants.latitude/longitude  the delivery pin. The merchant may correct it;
--                                   it does not decide who governs their money.
--
--   THE BACKFILL IS THE VERIFICATION MOMENT. This migration computes
--   finance_region_id once, from the coordinates the platform already holds
--   (_point_region_id, then _region_governorate_id), for every shop that has
--   them. From then on only an admin moves it (admin_set_merchant_finance_region).
--   That sentence is the whole justification for the column: the value is derived
--   from data the platform holds, at a moment it controls, and after that it is
--   not merchant-editable.
--
--   When the pin later moves outside the finance region, the disagreement is
--   surfaced in merchant_region_discrepancies for an admin to resolve. It is
--   never re-scoped automatically.
--
-- PART C: no shop is ACTIVE without coordinates.
--   A shop in a pending or setup state is legitimate and must be creatable - the
--   creation paths (resolve_my_merchant, decide_work_request,
--   _provision_business_target) rely on that. The rule is about the live state,
--   not about existence.
--   WHY a shop is created 'pending' rather than live, and what that costs a
--   provider-side preview, is argued in 975_admin_activate_merchant.sql's header.
--   Three branches when a shop becomes active - that is, when an INSERT makes it
--   live, or an UPDATE moves it from any other status to 'active':
--     1. the pin resolves to a region            -> finance_region_id = it
--     2. the pin resolves to nothing             -> finance_region_id = the
--        COUNTRY region, and the shop appears in the discrepancy view marked
--        country-level, for an admin to tighten
--     3. there is no country region to fall back to -> refuse, because that
--        means the regions table is broken and no money question on this shop
--        has an answer
--   Branch 2 exists because a launch village usually has no polygon: refusing
--   would block every merchant in a new area until an admin hand-set a region.
--
--   A payout gate that meets a NULL finance region (a historical row, or an admin
--   clearing it) falls back to _ops_scope_region, i.e. country level, so money is
--   never invisible. THAT FALLBACK IS A DELIBERATE TEMPORARY ANSWER, NOT THE
--   DESIGN: the design is that a live shop has a finance region, and the
--   discrepancy view is how the exceptions get closed.
--
-- WHAT ELSE MOVES, SAID OUT LOUD
--   WHICH REGION IS STORED: THE GOVERNORATE. _point_region_id answers the polygon
--   the pin falls in, which on production is an EG-ADM3 'area' or 'village', and
--   the column stores that polygon's GOVERNORATE ancestor
--   (_region_governorate_id, 749). Three reasons, in order of weight: money
--   authority is already scoped by governorate, because admin_region_assignments
--   are; the commission resolver already treats the governorate as the money unit
--   through the same helper, so storing an area would give the schema two answers
--   to one question; and a governorate can always be walked down later, while an
--   area cannot be walked up without a join nobody remembers to write. The
--   alternative - teaching _admin_scope_allows to walk ancestors - was rejected
--   because it changes what scope='self' means across the whole admin surface to
--   serve one column. RUN BOOK: a 'self'-scoped admin assignment below a shop's
--   governorate does not cover that shop.
--
-- WHAT ELSE MOVES, SAID OUT LOUD
--   _merchant_region now delegates to _merchant_finance_region. Every existing
--   caller therefore follows the shop's verified region instead of the owner's
--   users.region_id - including the commission-rate and grace-hour lookups in
--   749, not only the payout surfaces. On production this changes little:
--   users.region_id is written by nothing in this repository, so those lookups
--   answer NULL today and will answer the shop's region instead.
--
-- SCOPE
--   The four payout surfaces that asked _member_region_id(owner_user_id) are
--   rewritten: review, mark paid, reverse, list. The two 749 region gates already
--   call _merchant_region and need no edit, because _merchant_region now answers
--   from the finance region.
--
-- DATA CHANGE (its own line, because it is not a schema change)
--   Two data changes, both logged and both idempotent:
--   a. every shop with coordinates gets finance_region_id computed from them;
--   b. any active shop without coordinates is demoted to 'pending' before the
--      trigger forbids that state. Today that is one row on prod:
--      4c497133-129c-4047-bf65-2b334f552009, a shop named "owner", the platform
--      owner's own test shop (owner_user_id 8a23b719-...), active since
--      2026-11-27 with no latitude, longitude or address. Nobody's business goes
--      offline.
--
-- STATUS: NEVER EXECUTED.
--   This file has not been run against any database. Its first real execution
--   is what found the Part 0 bug (a bare LOCK TABLE cannot run outside a
--   transaction block, so the file could not be applied at all). Until a run is
--   green, read every claim in this header as unverified text.
--
-- THE PINS, AND THE TWO WAYS THIS KIND OF CHECK LIES
--   1. A pin that compares the wrong thing passes for the wrong reason. The
--      first version of this preflight looked its targets up as
--      to_regprocedure('public.f(uuid)') with the argument list glued on, so
--      every lookup answered NULL and it would have aborted on bodies that were
--      perfectly fine.
--   2. A pin check that fails for the wrong reason trains the next person to
--      bypass it. A preflight that cries wolf once is a preflight somebody
--      deletes, and then the drift it was written to catch goes through
--      unnoticed. Both failure modes are worse than no check, because they look
--      like diligence.
--   HASH CONVENTION: every md5 below is md5(prosrc) INCLUDING the newline
--   immediately after the opening dollar tag, which is what Postgres stores.
--   Excluding that newline shifts every hash and makes the pins fail against
--   bodies that are byte-identical in the database.
--
-- REVIEW FINDINGS CLOSED IN THIS FILE (review of f024295a, 2026-12-06)
--   1. THE PIN IS NOT AUTHORITY. The go-live trigger computed finance_region_id
--      from the pin on every UPDATE, so a merchant correcting their own latitude
--      or longitude on an unassigned active shop promoted themselves into a
--      finance region - no admin, no approval - and finance_region_set_by came
--      out NULL, which this header says means "the platform computed it". It now
--      computes on INSERT, and on an UPDATE that makes the row live. NOT on an
--      actor test: the merchant's pin write is update_my_storefront (479:14),
--      SECURITY DEFINER, so inside it the actor is the function owner and an
--      actor test cannot see the merchant - the same problem 479:28-30 already
--      solved by re-implementing the guard rule inside that RPC. The transition
--      rule needs no actor and no trust in the caller.
--   3. THE SETTER CHECKS THE SHOP, NOT ONLY THE DESTINATION. It refused a
--      destination outside the caller's scope and said nothing about the shop's
--      current region, so a scoped admin could take a shop from another region
--      by moving it into their own, and could claim an unassigned shop outright.
--      Both are refused now, and every successful set or claim writes an
--      audit_log row.
--   6. THE COLUMN IS GUARD-PROTECTED FOR EVERY ROLE. The sensitive-fields guard
--      exempts admins, so an admin holding an edit permission could write
--      finance_region_id directly and never reach the setter, which made the
--      setter's refusals decoration. The three finance fields are now refused for
--      every client-role writer, admin or not; the setter (SECURITY DEFINER) is the
--      only writer, and the go-live trigger's assignment is invisible to the guard
--      because it fires first and compares what the caller sent.
--   7. CREATION IS NORMALISED, AND A PENDING SHOP GOES LIVE WHEN IT HAS A
--      LOCATION. Three live paths insert an active shop with no pin - merchant
--      signup (472:340), category-aware provisioning (438:170) and work-request
--      approval (525:352) - and work_requests has no coordinates at all, so
--      refusing those inserts would fail signup itself. A created active row with
--      no pin is stored 'pending'; a deliberate UPDATE to active with no pin still
--      raises; and a pending shop is promoted to active when it gets both
--      coordinates and its owner's account is verified, which is the condition both
--      approval paths already set. Promotion is from 'pending' only, so 'suspended'
--      and 'rejected' are never undone, and a client-role write does not promote,
--      which keeps the guard's rule that status is managed by the RPCs.
--      WHICH MEANING 'pending' HAS, since promotion depends on it: only two places
--      set merchants.status = 'pending' - cashier_create_shop (796) on INSERT, and
--      this migration's own demotion - and the column defaults to it. Takedown is
--      'suspended' (the admin path in 000_baseline:2221, and 232, and 431), and
--      there is a separate 'rejected'. So 'pending' only ever means "not ready to
--      be live", and promotion by a pin write cannot revive a shop an admin parked.
--      Promotion is also narrowed to a PIN WRITE: without that, Part 2's own
--      backfill, which updates rows that already have coordinates, would quietly
--      activate every pending shop that already had a pin, and so would a rename.
--   OPEN IN THIS PR, TRACKED, NOT CLOSED HERE: 5 (the discrepancy RPC is not
--   scoped by coverage: it returns owner ids, exact coordinates and both regions
--   for every discrepant or unassigned shop to any active admin, including one
--   outside coverage).
--   2. AN APPROVAL IS NOT STRANDED BY A REASSIGNMENT. The request carries
--      merchant_payout_requests.finance_region_id, written at review, and
--      mark-paid and reverse authorize against it rather than against the shop's
--      current region. New approvals still use the current region. Where the two
--      disagree, both ids are on the request and in the audit row, so the
--      disagreement is a line somebody reads instead of a refusal nobody
--      explains. The column records who was authorized; it does not cover the
--      external transfer, and the bank statement remains the reconciliation for
--      that. A request reviewed before this migration has no snapshot, and for
--      those the current region is used, exactly as before.
--   4. AN UNASSIGNED SHOP'S REQUESTS ARE NOT HIDDEN. The list dropped them for a
--      non-owner operator; it shows them to any admin holding the approve
--      permission and marks the row region_unassigned, because a hidden money
--      request is worse than one that needs a region before it can be paid.
--   6. AN UNPLACED SHOP'S REFUSAL IS NAMED. A payout surface that finds no region
--      for the shop refuses with MERCHANT_NO_FINANCE_REGION and a message saying
--      the shop needs a pin, distinct from REGION_FORBIDDEN, so an operator can
--      tell a data defect from a permission. The review gate does not fall back to
--      the owner's member region: that would authorize a payout against a person's
--      placement rather than against the shop's own.
--
-- NUMBER
--   987, renumbered from 968. 968 sat below 969, which master already carries,
--   and below the numbers the open branches ahead of it claim. The production
--   applier refuses a version at or below the registry's high-water, so a number
--   below the set that lands first is stranded rather than queued - the same gap
--   856 is in on production. 987 is claimed by nothing: no ref in this repository
--   has ever added a 987 migration, rollback or test, and 986 is taken by the
--   925 renumber on obligation_cash_base.


-- ---------- Preflight: the live bodies must be the bodies this rewrites ------
-- A signature match is not a body match. Each pin below is md5(prosrc) as
-- measured on production on 2026-12-06, so this aborts if any function this
-- migration replaces has drifted from the text it was lifted from.
DO $$
DECLARE
  v_name text; v_want text; v_got text; v_bad text[] := '{}';
BEGIN
  FOREACH v_name IN ARRAY ARRAY['admin_review_payout(uuid,boolean,text)','admin_mark_payout_paid(uuid,text)','admin_reverse_payout(uuid,text)','admin_list_payout_requests(text,integer)','merchants_guard_sensitive_fields()'] LOOP
    SELECT md5(p.prosrc) INTO v_got FROM pg_proc p
     WHERE p.oid = to_regprocedure('public.' || v_name);
    IF v_got IS NULL THEN
      v_bad := v_bad || (v_name || ' (absent)');
    END IF;
  END LOOP;
  IF array_length(v_bad, 1) > 0 THEN
    RAISE EXCEPTION '987_preflight_absent: %', array_to_string(v_bad, ', ');
  END IF;

  FOR v_name, v_want IN
    SELECT * FROM (VALUES
      ('admin_review_payout(uuid,boolean,text)', '8d0fa0b81a57df8fe0fcd2687984a4be'),
      ('admin_mark_payout_paid(uuid,text)', '85a8e450904fb811acb381c50c1f2837'),
      ('admin_reverse_payout(uuid,text)', '755eed4a57ab6cef03db293ec20a7a73'),
      ('admin_list_payout_requests(text,integer)', '4697611a4c7ac93965ea190bf92f3a18'),
      ('merchants_guard_sensitive_fields()', '85bbab4a67a48288825d66b7f38f7e9a')
    ) AS t(n, h)
  LOOP
    SELECT md5(p.prosrc) INTO v_got FROM pg_proc p
     WHERE p.oid = to_regprocedure('public.' || v_name);
    IF v_got IS DISTINCT FROM v_want THEN
      RAISE EXCEPTION '987_preflight_drift: % has prosrc md5 % but this migration was written against %', v_name, coalesce(v_got,'(absent)'), v_want;
    END IF;
  END LOOP;

  IF to_regprocedure('public._point_region_id(double precision,double precision)') IS NULL THEN
    RAISE EXCEPTION '987_preflight_absent: public._point_region_id(double precision,double precision)';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema='public' AND table_name='merchants' AND column_name='latitude') THEN
    RAISE EXCEPTION '987_preflight_absent: public.merchants.latitude';
  END IF;
END $$;


-- ---------- Part 0: the write window, and why it is not locked ----------
--
-- This file used to open here with
--   LOCK TABLE public.merchants IN SHARE ROW EXCLUSIVE MODE;
-- so that the scan in Parts 2 and 3 could not race an insert or update landing
-- between it and the trigger in Part 6. THE LOCK IS GONE, AND THE HARNESS IS
-- WHAT EXPOSED IT: fed to psql without a wrapping transaction - which is how
-- `supabase db start` applies a migration - a bare LOCK TABLE fails with
-- "LOCK TABLE can only be used in transaction blocks" (SQLSTATE 25P01), so the
-- file never ran at all. A lock in a file that cannot be applied protects
-- nothing.
--
-- Wrapping it in BEGIN;/COMMIT; is not available either.
-- tool/migration_txn_lint.sh forbids top-level transaction control in any
-- migration numbered 470 or higher, because the production applier
-- (apply_one.py) wraps each file in one transaction together with its registry
-- insert: a file that COMMITs on its own commits whatever it ran even when it
-- is probed inside a rolled-back wrapper. So the applier already gives this
-- file one transaction, in which the lock was redundant, and the CLI gives it
-- none, in which the lock was fatal. Dropping it is the only shape that works
-- under both.
--
-- What the unlocked window costs, stated rather than waved at: Part 2's
-- backfill and Part 3's demotion are each a single UPDATE, so each is atomic by
-- itself, and the trigger in Part 6 refuses any row that would break the rule
-- afterwards. The residual gap is a shop inserted between Part 3 and Part 6
-- that is active without coordinates; the app cannot create one (the trigger is
-- what forbids the state) and production holds 7 merchants, none of them
-- trading. On a live marketplace the lock would still be the wrong tool: the
-- trigger is the mechanism that has to hold, and Part 6 is that trigger.


-- ---------- Part 1: the columns ------------------------------------------
ALTER TABLE public.merchants
  ADD COLUMN IF NOT EXISTS finance_region_id     uuid REFERENCES public.regions(id),
  ADD COLUMN IF NOT EXISTS finance_region_set_at timestamptz,
  ADD COLUMN IF NOT EXISTS finance_region_set_by uuid REFERENCES public.users(id);

COMMENT ON COLUMN public.merchants.finance_region_id IS
  'The region that governs this shop''s money: the GOVERNORATE of the polygon the pin falls in, set when the shop goes live (or by admin_set_merchant_finance_region), and never writable by a merchant: the sensitive-fields guard refuses a client change.';

-- The request carries the region that authorized its review. Written at review,
-- and used by mark-paid and reverse instead of the shop's current region, so a
-- cutover or a reassignment cannot strand an approval that already exists. It is
-- a record of who was authorized, not a lock on the transfer: the bank statement
-- is the reconciliation for the money itself.
ALTER TABLE public.merchant_payout_requests
  ADD COLUMN IF NOT EXISTS finance_region_id uuid REFERENCES public.regions(id);

COMMENT ON COLUMN public.merchant_payout_requests.finance_region_id IS
  'The merchant finance region that authorized this request''s review. mark-paid and reverse authorize against it, so a later region change cannot strand an approval. NULL on requests reviewed before 987.';

-- ---------- Part 2: backfill (the verification moment) -------------------
-- Every shop with coordinates gets its finance region computed once, from data
-- the platform holds: the governorate of the polygon its pin falls in. Only shops
-- that have none are touched, so a re-run is a no-op and an admin-set region is
-- never overwritten.
DO $$
DECLARE v_n int;
BEGIN
  UPDATE public.merchants m
     SET finance_region_id     = public._region_governorate_id(
                                   public._point_region_id(m.latitude, m.longitude)),
         finance_region_set_at = now(),
         finance_region_set_by = NULL
   WHERE m.finance_region_id IS NULL
     AND m.latitude IS NOT NULL AND m.longitude IS NOT NULL
     AND public._region_governorate_id(
           public._point_region_id(m.latitude, m.longitude)) IS NOT NULL;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RAISE NOTICE '987: backfilled finance_region_id on % shop(s) from their coordinates', v_n;
END $$;

-- ---------- Part 3: make the data satisfy the rule -----------------------
-- A migration that needs a hand-run UPDATE first is a migration that gets
-- skipped. Guarded, idempotent, and it names what it moved.
DO $$
DECLARE v_ids uuid[]; v_count integer;
BEGIN
  WITH moved AS (
    UPDATE public.merchants
       SET status = 'pending'
     WHERE status = 'active'
       AND (latitude IS NULL OR longitude IS NULL)
    RETURNING id
  )
  SELECT coalesce(array_agg(id), '{}'::uuid[]), count(*) INTO v_ids, v_count FROM moved;
  IF v_count = 0 THEN
    RAISE NOTICE '987: no active merchant lacked coordinates; nothing demoted (a second run is a no-op).';
  ELSE
    RAISE NOTICE '987: demoted % active merchant(s) with no coordinates to pending: %', v_count, array_to_string(v_ids, ', ');
  END IF;
END $$;

-- ---------- Part 4: the resolver -----------------------------------------
CREATE OR REPLACE FUNCTION public._merchant_finance_region(p_merchant_id uuid)
RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT m.finance_region_id FROM public.merchants m WHERE m.id = p_merchant_id;
$function$;
REVOKE ALL ON FUNCTION public._merchant_finance_region(uuid) FROM PUBLIC, anon, authenticated;

-- ---------- Part 5: one value, not two ----------------------------------
-- The owner-based resolver now answers with the shop's verified finance region.
-- Its callers (the 749 settlement/withdrawal gates, the commission-rate and
-- grace-hour lookups) follow without being edited.


CREATE OR REPLACE FUNCTION public._merchant_region(p_merchant uuid)
RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT public._merchant_finance_region(p_merchant);
$function$;
REVOKE ALL ON FUNCTION public._merchant_region(uuid) FROM PUBLIC, anon, authenticated;


-- ---------- Part 5b: the guard refuses a client move ---------------------

-- Lifted verbatim from 673 with one branch added: the finance-region fields
-- are refused for a client write, exactly as status and owner_user_id are.

CREATE OR REPLACE FUNCTION public.merchants_guard_sensitive_fields()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
begin
  if current_user in ('authenticated', 'anon') and not public.is_admin() then
    -- 470/id-created_at: identity and creation time are immutable for clients
    if NEW.id is distinct from OLD.id then
      raise exception 'id is immutable';
    end if;
    if NEW.created_at is distinct from OLD.created_at then
      raise exception 'created_at is immutable';
    end if;
    if NEW.owner_user_id is distinct from OLD.owner_user_id then
      raise exception 'owner_user_id is immutable';
    end if;
    if NEW.status is distinct from OLD.status then
      raise exception 'status is managed by the admin RPCs';
    end if;
    if NEW.rating is distinct from OLD.rating then
      raise exception 'rating is managed by the rating engine';
    end if;
    if NEW.total_reviews is distinct from OLD.total_reviews then
      raise exception 'total_reviews is managed by the rating engine';
    end if;
    if NEW.total_orders is distinct from OLD.total_orders then
      raise exception 'total_orders is managed by the order engine';
    end if;
    if NEW.delivery_fee is distinct from OLD.delivery_fee then
      raise exception 'delivery_fee is managed by the admin RPCs';
    end if;
    if NEW.min_order is distinct from OLD.min_order then
      raise exception 'min_order is managed by the admin RPCs';
    end if;
    if NEW.is_featured is distinct from OLD.is_featured then
      raise exception 'is_featured is managed by the admin RPCs';
    end if;
    if NEW.settlement_model is distinct from OLD.settlement_model then
      raise exception 'settlement_model is managed by the merchant_set_settlement_model RPC';
    end if;
    if NEW.delivery_time_min is distinct from OLD.delivery_time_min then
      raise exception 'delivery_time_min is managed by the admin RPCs';
    end if;
    if NEW.email is distinct from OLD.email then
      raise exception 'email is managed by the admin RPCs';
    end if;
    if NEW.type is distinct from OLD.type then
      raise exception 'type is managed by the admin RPCs';
    end if;
    -- 673: fulfillment_type decides which stores may share a cart.
    if NEW.fulfillment_type is distinct from OLD.fulfillment_type then
      raise exception 'fulfillment_type is managed by the admin RPCs';
    end if;

  end if;

  -- 987 review finding: the block above exempts admins, and the RLS policy on
  -- merchants lets an admin update the row, so a holder of an edit permission could
  -- write these three directly and never reach admin_set_merchant_finance_region -
  -- which would make that setter's refusals decoration. These three are therefore
  -- refused for EVERY client-role writer, admin or not: the setter is the only
  -- writer, and it runs SECURITY DEFINER as its owner. The go-live trigger's own
  -- assignment is not caught here, because this trigger fires first (name order:
  -- trg_merchant_guard_sensitive before trg_merchants_require_coordinates) and
  -- compares the values the caller sent, not the ones computed after it.
  if current_user in ('authenticated', 'anon') then
    if NEW.finance_region_id is distinct from OLD.finance_region_id then
      raise exception 'finance_region_id is set by admin_set_merchant_finance_region: a merchant may correct where they deliver from, not who governs their money';
    end if;
    if NEW.finance_region_set_at is distinct from OLD.finance_region_set_at then
      raise exception 'finance_region_set_at is set by admin_set_merchant_finance_region';
    end if;
    if NEW.finance_region_set_by is distinct from OLD.finance_region_set_by then
      raise exception 'finance_region_set_by is set by admin_set_merchant_finance_region';
    end if;
  end if;
  return NEW;
end;
$function$;


-- ---------- Part 6b: the four payout surfaces ask the shop ----------------

-- admin_review_payout: public._member_region_id(v_merchant.owner_user_id)  ->  public._merchant_finance_region(v_merchant.id)   (1 occurrence)

CREATE OR REPLACE FUNCTION public.admin_review_payout(p_request_id uuid, p_approve boolean, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_req public.merchant_payout_requests%ROWTYPE;
  v_merchant_id uuid;
  v_merchant public.merchants%ROWTYPE;
  v_balance numeric;
  v_region uuid; -- 610 M2
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- 557: approving or rejecting a payout moves merchant money, so it needs
  -- the financial-settlement approve permission (has_permission lets the
  -- owner through; any other admin needs an explicit grant).
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- A NULL decision must not silently act as a rejection.
  IF p_approve IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_DECISION');
  END IF;
  -- 601: a rejection without a reason leaves the audit row unexplained.
  -- (The admin UI already requires a reason on reject; this makes the
  -- server enforce it for direct RPC callers too, like admin_review_refund.)
  IF NOT p_approve AND (p_reason IS NULL OR btrim(p_reason) = '') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTE_REQUIRED');
  END IF;

  -- Resolve the merchant without a lock, then lock in the shared order:
  -- merchants row FIRST, request row second.
  SELECT r.merchant_id INTO v_merchant_id
    FROM public.merchant_payout_requests r WHERE r.id = p_request_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  SELECT * INTO v_merchant FROM public.merchants WHERE id = v_merchant_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;

  SELECT * INTO v_req FROM public.merchant_payout_requests
   WHERE id = p_request_id FOR UPDATE;
  -- Re-checked under both locks: a privileged delete between the unlocked
  -- lookup and the lock, or a review that landed in between, lands here.
  IF NOT FOUND OR v_req.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  -- A privileged retarget between lookup and lock must not debit the
  -- merchant we locked for a request that now belongs to another.
  IF v_req.merchant_id IS DISTINCT FROM v_merchant_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'MERCHANT_RETARGETED');
  END IF;
  -- 601 (M1): a merchant owner (or the requester) must never approve their
  -- own payout, even when they also hold FINANCIAL_SETTLEMENT_APPROVE.
  -- Refunds, top-ups and commission top-ups already block exactly this.
  IF v_merchant.owner_user_id = auth.uid() OR v_req.requested_by = auth.uid() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SELF_REVIEW_NOT_ALLOWED');
  END IF;

  -- 610 M2: region scope. Owner bypasses; everyone else must be in scope
  -- for the merchant's region, and an unresolvable region fails closed.
  v_region := public._merchant_finance_region(v_merchant.id);
  IF NOT public._is_owner_uid(auth.uid()) THEN
    IF v_region IS NULL THEN
      -- Its own code, not REGION_FORBIDDEN: an operator must be able to tell "you
      -- are out of scope" from "this shop has no region because it has no pin".
      -- A fallback to the owner's member region was rejected: it would authorize a
      -- payout against a person's placement rather than the shop's own.
      RETURN jsonb_build_object('ok', false, 'code', 'MERCHANT_NO_FINANCE_REGION',
        'message', 'MERCHANT_NO_FINANCE_REGION: shop ' || coalesce(v_merchant.name, '(unnamed)')
                   || ' (' || v_merchant.id::text || ') has no finance region because it has no pin.'
                   || ' Set its coordinates before its payouts can be reviewed.');
    END IF;
    IF NOT public._region_in_scope(auth.uid(), v_region) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_FORBIDDEN');
    END IF;
  END IF;

  IF p_approve THEN
    -- Re-evaluate available funds at approve time, under the merchant lock.
    -- Balance = credits - debits; pending requests hold no ledger rows, so
    -- this reflects only committed entries.
    SELECT COALESCE(sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END), 0)
      INTO v_balance
      FROM public.merchant_ledger WHERE merchant_id = v_req.merchant_id;
    IF v_req.amount > v_balance THEN
      RETURN jsonb_build_object('ok', false, 'code', 'INSUFFICIENT_BALANCE',
                                'balance', v_balance);
    END IF;
  END IF;

  UPDATE public.merchant_payout_requests
     SET status = CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END,
         reviewed_by = auth.uid(), reviewed_at = now(), rejection_reason = p_reason,
         -- The region that authorized this decision, recorded so the later steps
         -- can still act on it after a reassignment. NULL only when the reviewer
         -- was the owner and the shop had no region at all at review time, which
         -- is the one case with nothing to record.
         finance_region_id = v_region
   WHERE id = p_request_id;
  IF p_approve THEN
    INSERT INTO public.merchant_ledger
      (merchant_id, entry_type, amount, currency, description, created_by)
    VALUES
      (v_req.merchant_id, 'debit', v_req.amount, v_req.currency,
       'Payout request ' || p_request_id::text, auth.uid());
  END IF;
  PERFORM public.log_admin_action(
    CASE WHEN p_approve THEN 'PAYOUT_APPROVED' ELSE 'PAYOUT_REJECTED' END,
    'merchant_payout_request', p_request_id::text, NULL,
    jsonb_build_object('amount', v_req.amount, 'reason', p_reason), p_reason,
    COALESCE(v_region::text, 'NONE'));
  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- admin_mark_payout_paid: public._member_region_id(v_merchant.owner_user_id)  ->  public._merchant_finance_region(v_merchant.id)   (1 occurrence), and the region gate now authorizes against the request's recorded region

CREATE OR REPLACE FUNCTION public.admin_mark_payout_paid(p_request_id uuid, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_req public.merchant_payout_requests%ROWTYPE;
  v_merchant_id uuid;
  v_merchant public.merchants%ROWTYPE;
  v_region_now  uuid;
  v_region_auth uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  -- Lock order (417): merchants row FIRST, request row second.
  SELECT r.merchant_id INTO v_merchant_id
    FROM public.merchant_payout_requests r WHERE r.id = p_request_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  SELECT * INTO v_merchant FROM public.merchants WHERE id = v_merchant_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  SELECT * INTO v_req FROM public.merchant_payout_requests
   WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND OR v_req.status <> 'approved' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  IF v_req.merchant_id IS DISTINCT FROM v_merchant_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'MERCHANT_RETARGETED');
  END IF;
  -- 610 M2, and finding 2: the gate authorizes against the region that approved
  -- this request (the snapshot written at review), not the shop's current one. A
  -- cutover or a reassignment between approval and payment must not refuse the
  -- admin who approved it, and must not hand the request to a region that never
  -- saw it. The owner passes either way. Where the two disagree both ids go into
  -- the audit row, so the disagreement is visible rather than silent.
  v_region_now  := public._merchant_finance_region(v_merchant.id);
  v_region_auth := COALESCE(v_req.finance_region_id, v_region_now);
  IF NOT public._is_owner_uid(auth.uid()) THEN
    IF v_region_auth IS NULL THEN
      -- Neither the request's recorded region nor the shop's current one exists:
      -- the shop is unplaced. Named so it cannot be read as a permission refusal.
      RETURN jsonb_build_object('ok', false, 'code', 'MERCHANT_NO_FINANCE_REGION',
        'message', 'MERCHANT_NO_FINANCE_REGION: shop ' || coalesce(v_merchant.name, '(unnamed)')
                   || ' (' || v_merchant.id::text || ') has no finance region because it has no pin,'
                   || ' and this request records none. Set its coordinates before this payout can be paid or reversed.');
    END IF;
    IF NOT public._region_in_scope(auth.uid(), v_region_auth) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_FORBIDDEN');
    END IF;
  END IF;

  -- The ledger debit was already inserted at approve time (557); marking
  -- paid only records that the bank transfer left the platform.
  UPDATE public.merchant_payout_requests
     SET status = 'paid', reviewed_at = now(), paid_by = auth.uid(), paid_at = now()
   WHERE id = p_request_id;
  PERFORM public.log_admin_action(
    'PAYOUT_MARKED_PAID', 'merchant_payout_request', p_request_id::text, NULL,
    jsonb_build_object('amount', v_req.amount, 'merchant_id', v_req.merchant_id, 'note', p_note,
      'region_authorized', v_region_auth, 'region_now', v_region_now,
      'region_reassigned', v_req.finance_region_id IS NOT NULL
                           AND v_req.finance_region_id IS DISTINCT FROM v_region_now),
    p_note, COALESCE(v_region_auth::text, 'NONE'));
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_merchant.owner_user_id, 'Payout paid',
    'Your payout was paid.', 'payout',
    jsonb_build_object('payout_request_id', p_request_id, 'amount', v_req.amount, 'status', 'paid'), true);
  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- admin_reverse_payout: public._member_region_id(v_merchant.owner_user_id)  ->  public._merchant_finance_region(v_merchant.id)   (1 occurrence), and the region gate now authorizes against the request's recorded region

CREATE OR REPLACE FUNCTION public.admin_reverse_payout(p_request_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_req public.merchant_payout_requests%ROWTYPE;
  v_merchant_id uuid;
  v_merchant public.merchants%ROWTYPE;
  v_region_now  uuid;
  v_region_auth uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- A reversal without a reason is unauditable money movement.
  IF p_reason IS NULL OR btrim(p_reason) = '' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTE_REQUIRED');
  END IF;

  -- Lock order (417): merchants row FIRST, request row second.
  SELECT r.merchant_id INTO v_merchant_id
    FROM public.merchant_payout_requests r WHERE r.id = p_request_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  SELECT * INTO v_merchant FROM public.merchants WHERE id = v_merchant_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  SELECT * INTO v_req FROM public.merchant_payout_requests
   WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND OR v_req.status NOT IN ('approved', 'paid') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  IF v_req.merchant_id IS DISTINCT FROM v_merchant_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'MERCHANT_RETARGETED');
  END IF;
  -- 610 M2, and finding 2: a reversal moves money back, so it authorizes against
  -- the same recorded region the approval did - a request approved by a region
  -- that has since lost the shop stays reversible by that region and by the
  -- owner, and both ids are in the audit row.
  v_region_now  := public._merchant_finance_region(v_merchant.id);
  v_region_auth := COALESCE(v_req.finance_region_id, v_region_now);
  IF NOT public._is_owner_uid(auth.uid()) THEN
    IF v_region_auth IS NULL THEN
      -- Neither the request's recorded region nor the shop's current one exists:
      -- the shop is unplaced. Named so it cannot be read as a permission refusal.
      RETURN jsonb_build_object('ok', false, 'code', 'MERCHANT_NO_FINANCE_REGION',
        'message', 'MERCHANT_NO_FINANCE_REGION: shop ' || coalesce(v_merchant.name, '(unnamed)')
                   || ' (' || v_merchant.id::text || ') has no finance region because it has no pin,'
                   || ' and this request records none. Set its coordinates before this payout can be paid or reversed.');
    END IF;
    IF NOT public._region_in_scope(auth.uid(), v_region_auth) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_FORBIDDEN');
    END IF;
  END IF;

  -- 601 (M3): the approve-time debit is undone here. The compensating row
  -- is entry_type 'credit', NOT 'reversal': every balance consumer in the
  -- repo computes credits - debits with CASE WHEN entry_type = 'credit'
  -- THEN amount ELSE -amount END, so a 'reversal' row would debit the
  -- merchant a second time. 'reversal' stays unused until its sign
  -- convention is defined in one place and every consumer updated.
  INSERT INTO public.merchant_ledger
    (merchant_id, entry_type, amount, currency, description, created_by)
  VALUES
    (v_req.merchant_id, 'credit', v_req.amount, v_req.currency,
     'Payout reversal ' || p_request_id::text || ': ' || btrim(p_reason), auth.uid());
  UPDATE public.merchant_payout_requests
     SET status = 'reversed', reviewed_at = now(), reviewed_by = auth.uid(),
         rejection_reason = 'REVERSAL: ' || btrim(p_reason)
   WHERE id = p_request_id;
  PERFORM public.log_admin_action(
    'PAYOUT_REVERSED', 'merchant_payout_request', p_request_id::text, NULL,
    jsonb_build_object('amount', v_req.amount, 'merchant_id', v_req.merchant_id,
      'previous_status', v_req.status,
      'region_authorized', v_region_auth, 'region_now', v_region_now),
    p_reason, COALESCE(v_region_auth::text, 'NONE'));
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_merchant.owner_user_id, 'Payout reversed',
    btrim(p_reason), 'payout',
    jsonb_build_object('payout_request_id', p_request_id, 'amount', v_req.amount, 'status', 'reversed'), true);
  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- admin_list_payout_requests: public._member_region_id(m.owner_user_id)  ->  public._merchant_finance_region(m.id)   (2 occurrences)

CREATE OR REPLACE FUNCTION public.admin_list_payout_requests(
  p_status text DEFAULT 'pending', p_limit integer DEFAULT 50)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER STABLE SET search_path TO 'public', 'pg_temp' AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- 557: same permission as admin_review_payout, so the list and the action agree.
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_status IS NOT NULL AND p_status NOT IN ('all','pending','approved','rejected','paid','reversed') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS');
  END IF;
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'requests', coalesce((
    SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at) FROM (
      SELECT r.id, r.merchant_id, m.name AS merchant_name, r.amount, r.currency, r.status,
             r.created_at, r.reviewed_at, r.rejection_reason,
             -- The region that authorized the review, and the shop's region now.
             -- They differ after a reassignment; both are shown so the reader can
             -- see it rather than infer it from a missing row.
             r.finance_region_id AS finance_region_id,
             public._merchant_finance_region(m.id) AS merchant_finance_region_id,
             (coalesce(r.finance_region_id, public._merchant_finance_region(m.id)) IS NULL)
               AS region_unassigned,
             (SELECT COALESCE(sum(CASE WHEN l.entry_type = 'credit' THEN l.amount ELSE -l.amount END), 0)
                FROM public.merchant_ledger l WHERE l.merchant_id = r.merchant_id) AS merchant_balance
        FROM public.merchant_payout_requests r
        JOIN public.merchants m ON m.id = r.merchant_id
       WHERE (p_status IS NULL OR p_status = 'all' OR r.status = p_status)
         -- 610 M2, and finding 4: the list shows the requests the caller can act
         -- on. The owner sees everything. Anyone else sees a request when the
         -- region that governs it is in their scope, and sees an UNASSIGNED shop's
         -- requests too, marked region_unassigned - hiding a money request is worse
         -- than showing one that needs a region before it can be paid. The region
         -- that governs a request is its recorded one when it has it, so an
         -- approved request stays with the region that approved it.
         AND (public._is_owner_uid(auth.uid())
              OR coalesce(r.finance_region_id, public._merchant_finance_region(m.id)) IS NULL
              OR public._region_in_scope(auth.uid(),
                   coalesce(r.finance_region_id, public._merchant_finance_region(m.id))))
       ORDER BY r.created_at
       LIMIT least(greatest(coalesce(p_limit, 50), 1), 200)) x), '[]'::jsonb));
END $$;


-- ---------- Part 6: a shop cannot be live without coordinates ------------
-- Fires for every writer, including postgres and service_role: the invariant is
-- about the row, not about who wrote it. A trigger rather than a CHECK because a
-- CHECK would have to be added NOT VALID and validated by a second migration,
-- leaving a permanent "not valid" flag on the table in the meantime.
CREATE OR REPLACE FUNCTION public.merchants_require_coordinates_to_go_live()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public'
AS $function$
DECLARE
  v_pin_region uuid;
  v_country    uuid;
BEGIN
  -- Range first: a bad pin must be a named data error, never a coordinate that
  -- silently resolves to no region and hides a payout from a country admin.
  IF NEW.latitude IS NOT NULL AND (NEW.latitude < -90 OR NEW.latitude > 90) THEN
    RAISE EXCEPTION 'merchant_coordinates_invalid: merchant % latitude % is outside -90..90', NEW.id, NEW.latitude
      USING ERRCODE = 'check_violation';
  END IF;
  IF NEW.longitude IS NOT NULL AND (NEW.longitude < -180 OR NEW.longitude > 180) THEN
    RAISE EXCEPTION 'merchant_coordinates_invalid: merchant % longitude % is outside -180..180', NEW.id, NEW.longitude
      USING ERRCODE = 'check_violation';
  END IF;

  -- CREATION MUST KEEP WORKING. Three live paths insert a shop as 'active' with no
  -- pin, and none of them has a pin to give: handle_new_user (472:340, merchant
  -- signup), _provision_business_target (438:170) and decide_work_request
  -- (525:352). work_requests carries no latitude or longitude at all. Refusing
  -- those inserts would fail merchant signup outright, so a created active row with
  -- no pin is STORED as 'pending': it is not live without a location, and saying so
  -- is more honest than either a silent lie or a broken signup.
  IF TG_OP = 'INSERT' AND NEW.status = 'active'
     AND (NEW.latitude IS NULL OR NEW.longitude IS NULL) THEN
    NEW.status := 'pending';
  END IF;

  -- AND IT GOES LIVE WHEN IT HAS A LOCATION. Promotion only from 'pending', so
  -- 'suspended' and 'rejected' - which are decisions - are never undone here, and
  -- only when the owner's account is verified, which is the condition both approval
  -- paths already set (signup when documents are not required, decide_work_request
  -- on approval). Client-role writers are excluded so that the guard's rule "status
  -- is managed by the admin RPCs" still holds for a direct PostgREST write; the
  -- merchant's own path, update_my_storefront (479:14), is SECURITY DEFINER and
  -- reaches this as its owner.
  IF TG_OP = 'UPDATE' AND NEW.status = 'pending' AND OLD.status = 'pending'
     -- On a PIN WRITE, not on any edit: without this, Part 2's own backfill - which
     -- updates rows with coordinates and no region - would quietly activate every
     -- pending shop that already had a pin, and so would a rename.
     AND (NEW.latitude IS DISTINCT FROM OLD.latitude
          OR NEW.longitude IS DISTINCT FROM OLD.longitude)
     AND NEW.latitude IS NOT NULL AND NEW.longitude IS NOT NULL
     AND current_user NOT IN ('authenticated', 'anon')
     AND EXISTS (SELECT 1 FROM public.users u
                  WHERE u.id = NEW.owner_user_id
                    AND u.verification_status = 'approved') THEN
    NEW.status := 'active';
  END IF;

  IF NEW.status = 'active' THEN
    IF NEW.latitude IS NULL OR NEW.longitude IS NULL THEN
      RAISE EXCEPTION
        'merchant_requires_coordinates: merchant % cannot be active without both latitude and longitude (a shop''s region is derived from its coordinates)', NEW.id
        USING ERRCODE = 'check_violation';
    END IF;

    -- The finance region is fixed once, at the moment the shop goes live, from
    -- the coordinates the platform holds. After that only an admin moves it.
    --
    -- WHEN THIS RUNS, AND WHY IT IS NOT A TEST OF WHO WROTE IT. The pin is
    -- merchant-editable, and the merchant's write path is update_my_storefront
    -- (479:14), which is SECURITY DEFINER: inside it current_user is the function
    -- owner, never 'authenticated'. So an actor test cannot see the merchant in
    -- the write at all - the same problem 479:28-30 ran into, and solved by
    -- re-implementing the sensitive-fields rule inside that RPC. This trigger
    -- needs no actor and no trust in the caller: the rule the header already
    -- states is that the region is fixed at the moment the shop goes live. So it
    -- is computed on INSERT, and on an UPDATE only when the row becomes live. A
    -- merchant editing their pin is not a status transition - the guard refuses a
    -- client status change outright - so their edit cannot move their money
    -- authority, while an activation by any path still gets its region. An
    -- existing row that is unassigned stays unassigned until
    -- admin_set_merchant_finance_region moves it, or a non-client actor backfills
    -- it.
    IF NEW.finance_region_id IS NULL
       AND (TG_OP = 'INSERT'
            OR (OLD.status IS DISTINCT FROM 'active' AND NEW.status = 'active')) THEN
      -- The stored value is the GOVERNORATE, not the polygon's own region. Money
      -- authority is scoped by governorate (admin_region_assignments are), the
      -- commission resolver already normalises to the governorate
      -- (_region_governorate_id, 749), and storing an area would give this schema
      -- two answers to "which region governs this shop". Consequence, for the
      -- run book: a 'self'-scoped admin assignment below the shop's governorate
      -- does not cover that shop.
      v_pin_region := public._region_governorate_id(
                        public._point_region_id(NEW.latitude, NEW.longitude));
      IF v_pin_region IS NOT NULL THEN
        NEW.finance_region_id     := v_pin_region;
      ELSE
        -- Branch 2: no polygon covers the pin. Country level, visibly, rather
        -- than refusing to activate a shop in a village that has no polygon.
        SELECT r.id INTO v_country FROM public.regions r
         WHERE r.parent_region_id IS NULL ORDER BY r.created_at LIMIT 1;
        IF v_country IS NULL THEN
          RAISE EXCEPTION
            'merchant_no_country_region: merchant % at (%,%) resolves to no region and there is no country region to fall back to; the regions table is broken', NEW.id, NEW.latitude, NEW.longitude
            USING ERRCODE = 'check_violation';
        END IF;
        NEW.finance_region_id := v_country;
      END IF;
      NEW.finance_region_set_at := now();
      NEW.finance_region_set_by := NULL;   -- the platform computed it, not a person
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_merchants_require_coordinates ON public.merchants;
CREATE TRIGGER trg_merchants_require_coordinates
  BEFORE INSERT OR UPDATE ON public.merchants
  FOR EACH ROW
  EXECUTE FUNCTION public.merchants_require_coordinates_to_go_live();


-- ---------- Part 7: the disagreement, made visible ----------------------
-- An admin tool, not a diagnostic: it names the owner, both regions, and which
-- one is newer, so the person reading it knows whether to trust the pin.
CREATE OR REPLACE VIEW public.merchant_region_discrepancies AS
SELECT m.id                       AS merchant_id,
       m.name,
       m.status,
       m.owner_user_id,
       m.latitude,
       m.longitude,
       -- Both levels, because they answer different questions: the polygon is
       -- where the shop actually is, the governorate is what governs its money
       -- and what is compared against finance_region_id.
       public._point_region_id(m.latitude, m.longitude) AS pin_polygon_region_id,
       public._region_governorate_id(
         public._point_region_id(m.latitude, m.longitude)) AS region_from_pin_id,
       m.finance_region_id,
       rp.name_ar                 AS region_from_pin_name,
       rf.name_ar                 AS finance_region_name,
       m.finance_region_set_at,
       m.updated_at,
       CASE WHEN m.finance_region_id IS NULL THEN 'no_finance_region'
            WHEN m.latitude IS NULL OR m.longitude IS NULL THEN 'no_pin'
            WHEN public._point_region_id(m.latitude, m.longitude) IS NULL THEN 'pin_outside_known_regions'
            WHEN m.finance_region_id = (
                   SELECT r.id FROM public.regions r WHERE r.parent_region_id IS NULL
                   ORDER BY r.created_at LIMIT 1) THEN 'country_level_only'
            ELSE 'pin_moved' END  AS kind,
       (m.updated_at > coalesce(m.finance_region_set_at, '-infinity'::timestamptz)) AS pin_newer_than_finance_region
  FROM public.merchants m
  LEFT JOIN public.regions rp ON rp.id = public._region_governorate_id(
                                   public._point_region_id(m.latitude, m.longitude))
  LEFT JOIN public.regions rf ON rf.id = m.finance_region_id
 WHERE m.finance_region_id IS NULL
    OR m.latitude IS NULL OR m.longitude IS NULL
    OR public._region_governorate_id(
         public._point_region_id(m.latitude, m.longitude)) IS DISTINCT FROM m.finance_region_id;

REVOKE ALL ON public.merchant_region_discrepancies FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.admin_merchant_region_discrepancies()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'insufficient_privilege'; END IF;
  RETURN coalesce((SELECT jsonb_agg(to_jsonb(d) ORDER BY d.merchant_id)
                     FROM public.merchant_region_discrepancies d), '[]'::jsonb);
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_merchant_region_discrepancies() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_merchant_region_discrepancies() TO authenticated;

-- Setting the finance region is an admin action, scoped to the admin's own
-- coverage, and it records who did it.
CREATE OR REPLACE FUNCTION public.admin_set_merchant_finance_region(
  p_merchant_id uuid, p_region_id uuid, p_reason text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_old uuid; v_old_gov uuid; v_new uuid;
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'insufficient_privilege'; END IF;
  IF p_region_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'region_required');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.regions WHERE id = p_region_id) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'region_not_found');
  END IF;
  -- What gets stored is the governorate, so that is what is validated and
  -- scope-checked: accepting an area and then storing its governorate would let a
  -- caller pass a scope check for a region that is not the one written.
  v_new := public._region_governorate_id(p_region_id);
  IF v_new IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'region_has_no_governorate',
                              'region_id', p_region_id);
  END IF;
  IF NOT public._admin_scope_allows(v_new) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'outside_region_scope');
  END IF;
  SELECT m.finance_region_id INTO v_old FROM public.merchants m
   WHERE m.id = p_merchant_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'merchant_not_found');
  END IF;
  -- Coverage of the DESTINATION is not enough. Without this, a scoped admin could
  -- set a shop that lives in another region to a region inside their own scope and
  -- take the shop, and its payouts, with them; and could claim an unassigned shop
  -- outright. Both are the merchant's own escalation (Part 6, finding 1) performed
  -- by an operator instead of a merchant. Moving a shop out of a scope is a
  -- hand-off: the admin who currently covers it, or the owner, performs it.
  -- Claiming an unassigned shop is owner-only, because "claim" is exactly what
  -- that escalation looks like from the outside.
  v_old_gov := public._region_governorate_id(v_old);
  IF v_old IS NOT NULL AND NOT public._admin_scope_allows(v_old_gov) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'outside_current_region_scope',
                              'current_region_id', v_old);
  END IF;
  IF v_old IS NULL AND NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'unassigned_claim_owner_only');
  END IF;
  UPDATE public.merchants m
     SET finance_region_id     = v_new,
         finance_region_set_at = now(),
         finance_region_set_by = auth.uid()
   WHERE m.id = p_merchant_id;
  -- Every move of a shop's money authority is audited, and a claim is named as a
  -- claim so the next reader can tell the two apart without a join. The region the
  -- caller asked for is recorded alongside the governorate that was stored, so a
  -- finer-grained request is visible rather than silently widened.
  PERFORM public.log_admin_action(
    CASE WHEN v_old IS NULL THEN 'MERCHANT_FINANCE_REGION_CLAIMED'
         ELSE 'MERCHANT_FINANCE_REGION_SET' END,
    'merchant', p_merchant_id::text,
    jsonb_build_object('finance_region_id', v_old),
    jsonb_build_object('finance_region_id', v_new, 'region_requested', p_region_id,
                       'reason', p_reason),
    p_reason, v_new::text);
  RETURN jsonb_build_object('ok', true, 'merchant_id', p_merchant_id,
                            'old_region_id', v_old, 'new_region_id', v_new,
                            'region_requested', p_region_id,
                            'reason', p_reason);
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_set_merchant_finance_region(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_merchant_finance_region(uuid, uuid, text) TO authenticated;


-- ---------- Postcheck (read-only, run by hand) --------------------------
-- 1. Every active shop has a finance region:
--      SELECT count(*) FROM public.merchants WHERE status='active' AND finance_region_id IS NULL;  -- expect 0
-- 2. What an admin should look at:
--      SELECT kind, count(*) FROM public.merchant_region_discrepancies GROUP BY kind;
-- 3. The named case, before/after (run verify_968_a196d4ff.sql):
--      before: ...0126 from the owner's preference, fe37483a from the coordinates
--      after:  fe37483a from _merchant_region, _merchant_finance_region and the payout list
-- 4. The guard refuses a client write, and only that:
--      SET LOCAL ROLE authenticated; UPDATE public.merchants SET finance_region_id = NULL WHERE id = ...;  -- must raise
-- 5. The pin is not authority: an active shop with a NULL finance_region_id,
--    edited as `authenticated` by its owner, still has a NULL finance_region_id.
--      SELECT finance_region_id FROM public.merchants WHERE id = ...;  -- expect NULL
-- 6. Every set or claim is audited:
--      SELECT action, before, after FROM public.audit_log
--       WHERE resource = 'merchant' AND resource_id = ... ORDER BY created_at DESC;

