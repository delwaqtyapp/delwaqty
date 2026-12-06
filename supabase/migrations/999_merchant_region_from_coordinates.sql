-- 999_merchant_region_from_coordinates.sql
-- forward
--
-- WHAT THIS DOES
--   A merchant's region is decided by the merchant's own coordinates
--   (public._merchant_region_id -> public._point_region_id). Two other
--   resolvers were deciding it instead:
--     * public._merchant_region(uuid)            -> the owner's users.region_id
--     * public._member_region_id(owner_user_id)  -> the owner's region preference
--   Both are answers about a person, applied to a question about a shop. They
--   are replaced at the payout surfaces with _merchant_region_id(merchant id).
--
--   Part A  the two 749 region gates used by the withdrawal/settlement scope checks
--   Part B  the four payout surfaces: review, mark paid, reverse, list
--   Part C  a shop cannot be active without coordinates, so the NULL case stops
--           existing instead of being defined sixty times
--
-- DATA CHANGE (its own line, because it is not a schema change)
--   This migration demotes any active shop that has no coordinates to 'pending'
--   before it installs the trigger that forbids that state. Today that is one
--   row: 4c497133-129c-4047-bf65-2b334f552009, a shop named "owner", active
--   since 2026-11-27 with no latitude, longitude or address. The statement is
--   guarded, idempotent, and reversible in one statement; it logs the count and
--   the ids it moved.
--   That shop belongs to the platform owner's own account (owner_user_id
--   8a23b719-a923-4a18-bd6e-04972097fb4b, role 'owner'), so no customer's
--   business goes offline: platform_kpi_summary.active_merchants reads 7 before
--   and 6 after for an unscoped viewer, which is the intended consequence.
--
-- NAMED CASE (a196d4ff)
--   Before: ...0126 from the owner's region preference, fe37483a from the
--           shop's coordinates.
--   After:  fe37483a on every surface.
--   Run verify_968_a196d4ff.sql before and after; it prints all three answers.
--
-- SCOPE NOTE
--   main named three call sites (admin_list_payout_requests, the 749 withdrawal
--   gates, admin_review_payout). This covers five, adding admin_mark_payout_paid
--   and admin_reverse_payout, because a region gate that covers approval but not
--   reversal is not a gate. Nothing else in 749 changes: the commission-rate and
--   grace-hour lookups still call _merchant_region, which still reads the owner.
--
-- NUMBER
--   999. Renumbered from 961 on main's instruction at 13:35, then from 968 to 999
--   on 2026-12-07: 968 was claimed by three branches at once (this one, 975's
--   finance region, and the cashier stock-writer series), and a migration number
--   has to be unique across everything in flight. The 961 history is kept because
--   it is why the file is not numbered 962: 955, 957, 958, 960, 961, 962, 963, 964
--   and 965 were claimed; 959 = audit-gates-837-838's 941, 966 = the deliveries
--   revoke renumber, 967 = audit-gates-837-838's 942.


-- ---------- Preflight: the objects this migration rewrites must be here -----
-- Cheap existence checks only. A body pin would be better, but the four payout
-- functions were last redefined in 610 and the two gates in 749, and pinning
-- their prosrc would make this migration abort on any later comment-only edit
-- to the same function. The bodies are lifted verbatim from those files, so a
-- drift shows up as a CREATE OR REPLACE that is a no-op, not as a bad rewrite.
DO $$
DECLARE
  v_missing text[] := '{}';
  v_name text;
BEGIN
  FOREACH v_name IN ARRAY ARRAY[
    '_merchant_region_id(uuid)', '_member_region_id(uuid)',
    '_749_merchant_withdrawal_region(uuid)', '_749_settlement_request_region(uuid)',
    'admin_review_payout(uuid,boolean,text)', 'admin_mark_payout_paid(uuid,text)',
    'admin_reverse_payout(uuid,text)', 'admin_list_payout_requests(text,integer)'
  ] LOOP
    IF to_regprocedure('public.' || v_name) IS NULL THEN
      v_missing := v_missing || v_name;
    END IF;
  END LOOP;
  IF array_length(v_missing, 1) > 0 THEN
    RAISE EXCEPTION '999_preflight_missing: %', array_to_string(v_missing, ', ');
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'merchants'
       AND column_name IN ('latitude', 'longitude')
     GROUP BY table_schema, table_name HAVING count(*) = 2
  ) THEN
    RAISE EXCEPTION '999_preflight_missing: public.merchants.latitude/longitude';
  END IF;
END;
$$;


-- ---------- Part A: the 749 region gates ask the shop ---------------

-- _749_merchant_withdrawal_region: public._merchant_region(w.merchant_id)  ->  public._merchant_region_id(w.merchant_id)
CREATE OR REPLACE FUNCTION public._749_merchant_withdrawal_region(p_withdrawal_id uuid)
 RETURNS uuid LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v uuid;
BEGIN
  SELECT public._merchant_region_id(w.merchant_id)
    INTO v FROM public.merchant_insurance_withdrawals w WHERE w.id = p_withdrawal_id;
  -- 749 review fix (third pass): an unresolvable account region is NOT a
  -- refusal. Prod has no region on any captain or merchant (users.region_id is
  -- written by nothing in the repo), so refusing here would switch settlement
  -- off for every live account. Unknown region becomes COUNTRY-LEVEL business,
  -- exactly as _ops_scope_region (361) does for the 803 gates: the root region,
  -- which only the owner and country-level admins cover, so a grant scoped to
  -- one governorate still cannot touch an account we know nothing about.
  RETURN public._ops_scope_region(v);
END;
$function$;

-- _749_settlement_request_region: public._merchant_region(sr.requester_id)  ->  public._merchant_region_id(sr.requester_id)
CREATE OR REPLACE FUNCTION public._749_settlement_request_region(p_request_id uuid)
 RETURNS uuid LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v uuid;
BEGIN
  SELECT CASE WHEN sr.requester_type = 'driver' THEN public._driver_region(sr.requester_id)
              ELSE public._merchant_region_id(sr.requester_id) END
    INTO v FROM public.settlement_requests sr WHERE sr.id = p_request_id;
  -- 749 review fix (third pass): an unresolvable account region is NOT a
  -- refusal. Prod has no region on any captain or merchant (users.region_id is
  -- written by nothing in the repo), so refusing here would switch settlement
  -- off for every live account. Unknown region becomes COUNTRY-LEVEL business,
  -- exactly as _ops_scope_region (361) does for the 803 gates: the root region,
  -- which only the owner and country-level admins cover, so a grant scoped to
  -- one governorate still cannot touch an account we know nothing about.
  RETURN public._ops_scope_region(v);
END;
$function$;


-- ---------- Part B: the payout surfaces ask the shop ---------------

-- admin_review_payout: public._member_region_id(v_merchant.owner_user_id)  ->  public._merchant_region_id(v_merchant.id)   (1 occurrence)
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
  -- 610 M2: region scope. Owner bypasses; everyone else must be in scope
  -- for the merchant's region, and an unresolvable region fails closed.
  v_region := public._merchant_region_id(v_merchant.id);
  IF NOT public._is_owner_uid(auth.uid()) THEN
    IF v_region IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_UNKNOWN');
    END IF;
    IF NOT public._region_in_scope(auth.uid(), v_region) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_FORBIDDEN');
    END IF;
  END IF;
  -- 601 (M1): a merchant owner (or the requester) must never approve their
  -- own payout, even when they also hold FINANCIAL_SETTLEMENT_APPROVE.
  -- Refunds, top-ups and commission top-ups already block exactly this.
  IF v_merchant.owner_user_id = auth.uid() OR v_req.requested_by = auth.uid() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SELF_REVIEW_NOT_ALLOWED');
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
         reviewed_by = auth.uid(), reviewed_at = now(), rejection_reason = p_reason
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

-- admin_mark_payout_paid: public._member_region_id(v_merchant.owner_user_id)  ->  public._merchant_region_id(v_merchant.id)   (1 occurrence)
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
  v_region uuid; -- 610 M2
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
  -- 610 M2: same region gate as the review (marking paid is the same money).
  v_region := public._merchant_region_id(v_merchant.id);
  IF NOT public._is_owner_uid(auth.uid()) THEN
    IF v_region IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_UNKNOWN');
    END IF;
    IF NOT public._region_in_scope(auth.uid(), v_region) THEN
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
    jsonb_build_object('amount', v_req.amount, 'merchant_id', v_req.merchant_id, 'note', p_note),
    p_note, COALESCE(v_region::text, 'NONE'));
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_merchant.owner_user_id, 'Payout paid',
    'Your payout was paid.', 'payout',
    jsonb_build_object('payout_request_id', p_request_id, 'amount', v_req.amount, 'status', 'paid'), true);
  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- admin_reverse_payout: public._member_region_id(v_merchant.owner_user_id)  ->  public._merchant_region_id(v_merchant.id)   (1 occurrence)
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
  v_region uuid; -- 610 M2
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
  -- 610 M2: same region gate as the review (a reversal moves money back).
  v_region := public._merchant_region_id(v_merchant.id);
  IF NOT public._is_owner_uid(auth.uid()) THEN
    IF v_region IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_UNKNOWN');
    END IF;
    IF NOT public._region_in_scope(auth.uid(), v_region) THEN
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
      'previous_status', v_req.status),
    p_reason, COALESCE(v_region::text, 'NONE'));
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_merchant.owner_user_id, 'Payout reversed',
    btrim(p_reason), 'payout',
    jsonb_build_object('payout_request_id', p_request_id, 'amount', v_req.amount, 'status', 'reversed'), true);
  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- admin_list_payout_requests: public._member_region_id(m.owner_user_id)  ->  public._merchant_region_id(m.id)   (2 occurrences)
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
             (SELECT COALESCE(sum(CASE WHEN l.entry_type = 'credit' THEN l.amount ELSE -l.amount END), 0)
                FROM public.merchant_ledger l WHERE l.merchant_id = r.merchant_id) AS merchant_balance
        FROM public.merchant_payout_requests r
        JOIN public.merchants m ON m.id = r.merchant_id
       WHERE (p_status IS NULL OR p_status = 'all' OR r.status = p_status)
         -- 610 M2: the list shows only requests the caller can review.
         -- The owner sees everything; anyone else sees only merchants in
         -- their region scope (an unresolvable merchant region is hidden
         -- from non-owners, matching the REGION_UNKNOWN review gate).
         AND (public._is_owner_uid(auth.uid())
              OR (public._merchant_region_id(m.id) IS NOT NULL
                  AND public._region_in_scope(auth.uid(), public._merchant_region_id(m.id))))
       ORDER BY r.created_at
       LIMIT least(greatest(coalesce(p_limit, 50), 1), 200)) x), '[]'::jsonb));
END $$;


-- ---------- Part C, step 1: make the data satisfy the rule ----------
-- A migration that needs a hand-run UPDATE first is a migration that gets
-- skipped. The rule is made true by the migration itself, in the same
-- transaction as the trigger that will keep it true, so the repository is the
-- only thing anyone has to run.
--
-- Guarded exactly as a hand-written statement would be, and idempotent: a second
-- run matches zero rows and says so. It names what it moved in the log, so the
-- run book records a real data change and not just a schema change.
--
-- Today this moves one row: 4c497133-129c-4047-bf65-2b334f552009, a shop named
-- "owner", active since 2026-11-27 with no latitude, no longitude and no address.
DO $$
DECLARE
  v_ids   uuid[];
  v_count integer;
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
    RAISE NOTICE '999: no active merchant lacked coordinates; nothing demoted (second run is a no-op).';
  ELSE
    RAISE NOTICE '999: demoted % active merchant(s) with no coordinates to pending: %', v_count, array_to_string(v_ids, ', ');
  END IF;
END;
$$;

-- ---------- Part C: a shop cannot be live without coordinates ---------------
-- The platform's answer for a shop's region is the shop's own coordinates
-- (_merchant_region_id -> _point_region_id). A live shop with no coordinates
-- therefore has no region, and every scope check downstream has to invent an
-- answer. Rather than teach sixty call sites what NULL means, the value is made
-- unreachable: a shop cannot enter or remain in status 'active' without both
-- coordinates. This is the only place a shop goes live, so it is the only place
-- the rule needs to exist.
--
-- It fires for every writer, including postgres and service_role: the invariant
-- is about the row, not about who is writing it.
CREATE OR REPLACE FUNCTION public.merchants_require_coordinates_to_go_live()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public'
AS $function$
BEGIN
  IF NEW.status = 'active'
     AND (NEW.latitude IS NULL OR NEW.longitude IS NULL) THEN
    RAISE EXCEPTION
      'merchant_requires_coordinates: merchant % cannot be active without both latitude and longitude (a shop''s region is derived from its coordinates)', NEW.id
      USING ERRCODE = 'check_violation';
  END IF;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_merchants_require_coordinates ON public.merchants;
CREATE TRIGGER trg_merchants_require_coordinates
  BEFORE INSERT OR UPDATE ON public.merchants
  FOR EACH ROW
  EXECUTE FUNCTION public.merchants_require_coordinates_to_go_live();


-- ---------- Postcheck (run by hand; printed, not asserted) ------------------
-- 1. The region the platform now reports for the named merchant:
--      SELECT public._merchant_region_id('a196d4ff-...'::uuid);   -- expect fe37483a-...
-- 2. The two resolvers must agree on every shop that has coordinates:
--      SELECT count(*) FROM public.merchants m
--       WHERE m.latitude IS NOT NULL AND m.longitude IS NOT NULL
--         AND public._merchant_region(m.id) IS DISTINCT FROM public._merchant_region_id(m.id);
-- 3. Live shops that Part C will now refuse to touch:
--      SELECT id, name, status FROM public.merchants
--       WHERE status = 'active' AND (latitude IS NULL OR longitude IS NULL);
--    Expected: zero. Any row here cannot be updated at all until it is given
--    coordinates or demoted, so this list is a finding, not a footnote.
-- 4. The guard refuses, and refuses only that:
--      UPDATE public.merchants SET status = 'active' WHERE latitude IS NULL;  -- must raise
--      UPDATE public.merchants SET name = name WHERE status = 'pending';      -- must not raise

